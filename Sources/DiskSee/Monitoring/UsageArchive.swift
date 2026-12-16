import DiskCore
import Foundation

/// Each file covers new observations since the last checkpoint. Saving ten
/// minutes of new data avoids rewriting the previous 24 hours on each tick.
final class UsageArchive: Sendable {
    struct Block: Codable, Sendable {
        let samples: [Sample]
        let minutes: [ProcessMinute]

        var end: Double { max(samples.last?.time ?? 0, minutes.last?.end ?? 0) }
        var empty: Bool { samples.isEmpty && minutes.isEmpty }
    }

    struct Restored: Sendable {
        var series = SampleHistory(retention: ProcessHistory.retention)
        var processes = ProcessHistory()
        var hadError = false
    }

    private let directory: URL
    private let queue = DispatchQueue(label: "DiskSee.UsageArchive", qos: .utility)
    private let suffix = "disksee"

    static var application: UsageArchive? {
        guard let id = Bundle.main.bundleIdentifier, !id.hasSuffix(".preview"),
              let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        return UsageArchive(directory: root.appendingPathComponent(id).appendingPathComponent("Activity-v1"))
    }

    init(directory: URL) {
        self.directory = directory
    }

    private func files(at time: Double) throws -> [URL] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: directory.path) else { return [] }
        var retained = [URL]()
        for file in try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            where file.pathExtension == suffix {
            guard let stamp = Int64(file.deletingPathExtension().lastPathComponent) else { continue }
            let end = Double(stamp) / 1000
            if end <= time - ProcessHistory.retention || end > time + 1 {
                try fm.removeItem(at: file)
            } else {
                retained.append(file)
            }
        }
        return retained.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    func load(at time: Double) async -> Restored {
        await withCheckedContinuation { continuation in
            queue.async {
                var result = Restored()
                do {
                    let decoder = JSONDecoder()
                    for file in try self.files(at: time) {
                        do {
                            let data = try NSData(contentsOf: file).decompressed(using: .lzfse)
                            let block = try decoder.decode(Block.self, from: data as Data)
                            for sample in block.samples where sample.time <= time &&
                                sample.time > time - ProcessHistory.retention &&
                                sample.time > (result.series.samples.last?.time ?? -.infinity) {
                                result.series.append(sample)
                            }
                            result.processes.restore(block.minutes, at: time)
                        } catch {
                            // A damaged block shouldn't hide all of the valid history.
                            result.hadError = true
                        }
                    }
                } catch { result.hadError = true }
                continuation.resume(returning: result)
            }
        }
    }

    func save(_ block: Block, completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        guard !block.empty else { return }
        queue.async {
            do {
                try FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true,
                                                       attributes: [.posixPermissions: 0o700])
                let data = try (JSONEncoder().encode(block) as NSData).compressed(using: .lzfse)
                let file = self.directory.appendingPathComponent(String(Int64((block.end * 1000).rounded())))
                    .appendingPathExtension(self.suffix)
                try (data as Data).write(to: file, options: .atomic)
                _ = try self.files(at: block.end)
                DispatchQueue.main.async { completion(true) }
            } catch {
                DispatchQueue.main.async { completion(false) }
            }
        }
    }

    func clear(completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        queue.async {
            let fm = FileManager.default
            do {
                if fm.fileExists(atPath: self.directory.path) {
                    for file in try fm.contentsOfDirectory(at: self.directory, includingPropertiesForKeys: nil)
                        where file.pathExtension == self.suffix {
                        try fm.removeItem(at: file)
                    }
                }
                DispatchQueue.main.async { completion(true) }
            } catch {
                DispatchQueue.main.async { completion(false) }
            }
        }
    }

    /// Only wait for pending I/O when the app is terminating.
    func finish() { queue.sync {} }
}

struct ArchiveCursor {
    var disk = -Double.infinity
    var processes = -Double.infinity
    var checkpoint: Double?
    var generation = 0
}

extension Monitor {
    var reportRanges: [RangeChoice] {
        let choices = preferences.shortcuts
        return choices.contains(.day) ? choices : choices + [.day]
    }

    func updateReport() {
        reportTask?.cancel()
        guard visible, page == .processTotals else {
            report = nil
            reportTask = nil
            return
        }
        let now = update.wallTime ?? series.samples.last?.time ?? Date().timeIntervalSince1970
        let end = processHistory.end ?? now
        let bounds = processPeriod.bounds(at: now - end < 15 ? end : now)
        // Only the cumulative page needs the full 24-hour aggregation.
        let snapshot = processHistory
        reportTask = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let result = await Task.detached(priority: .userInitiated) {
                snapshot.report(seconds: bounds.seconds, endingAt: bounds.end)
            }.value
            guard !Task.isCancelled else { return }
            self?.report = result
        }
    }

    func restoreActivity() async {
        guard let archive, preferences.saveHistory != false else { return }
        let generation = saved.generation
        let data = await archive.load(at: Date().timeIntervalSince1970)
        guard generation == saved.generation else { return }
        series = data.series
        processHistory = data.processes
        if data.hadError { storageMessage = "部分本地记录未能读取，已保留可用的数据。" }
        saved.disk = series.samples.last?.time ?? -.infinity
        saved.processes = processHistory.end ?? -.infinity
        if visible, page == .processTotals { updateReport() }
    }

    func checkpoint(at time: Double, force: Bool = false) {
        guard let archive, preferences.saveHistory != false else { return }
        if time < max(saved.disk, saved.processes) - 1 {
            saved = ArchiveCursor(generation: saved.generation + 1)
        }
        if saved.checkpoint == nil { saved.checkpoint = time }
        guard force || time - (saved.checkpoint ?? time) >= 600 else { return }
        processHistory.seal()
        let block = UsageArchive.Block(samples: series.records(since: saved.disk),
                                       minutes: processHistory.records(since: saved.processes))
        guard !block.empty else { return }
        let previous = saved
        saved.checkpoint = time
        saved.disk = block.samples.last?.time ?? saved.disk
        saved.processes = block.minutes.last?.end ?? saved.processes
        archive.save(block) { [weak self] ok in
            guard let self, self.saved.generation == previous.generation, !ok else { return }
            self.saved.disk = min(self.saved.disk, previous.disk)
            self.saved.processes = min(self.saved.processes, previous.processes)
            self.storageMessage = "本地保存失败，统计暂存于内存中。"
        }
    }

    func changeStorage() {
        saved = ArchiveCursor(generation: saved.generation + 1)
        storageMessage = nil
        if preferences.saveHistory == false {
            deleteArchive()
        } else {
            checkpoint(at: Date().timeIntervalSince1970, force: true)
        }
    }

    func clearActivity() {
        saved = ArchiveCursor(generation: saved.generation + 1)
        series.reset()
        processHistory = ProcessHistory()
        chart = ActivityWindow()
        markers = []
        report = nil
        // Keep the live sampler, session counters and alert cooldowns intact.
        activityStart = Date().timeIntervalSince1970
        refreshMenu()
        updateReport()
        storageMessage = nil
        deleteArchive()
    }

    private func deleteArchive() {
        archive?.clear { [weak self] ok in
            if !ok { self?.storageMessage = "未能清除磁盘上的记录，请检查文件权限。" }
        }
    }
}
