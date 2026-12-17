import Foundation
import DiskCore
import Testing
@testable import DiskSee

private func usageTick(_ time: Double, pid: Int32 = 123, read: Double = MB) -> Update {
    let item = ProcessUsage(id: .init(pid: pid, start: 100), name: "Worker", read: read, write: 3 * MB)
    return Update(sample: Sample(time: time, duration: 2, disk: Rates(read: MB, write: 2 * MB)),
                  wallTime: time, processInterval: .init(duration: 2, changes: [item]))
}

@MainActor
private func withMonitor(_ body: @MainActor (Monitor, UserDefaults, UsageArchive, URL) async throws -> Void) async throws {
    let suite = "app.diskseesee.DiskSee.tests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    let archive = UsageArchive(directory: folder)
    defer {
        archive.finish()
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }
    try await body(Monitor(defaults: defaults, archive: archive), defaults, archive, folder)
}

@Test @MainActor func customShortcutsPersistAndStillOfferADay() async throws {
    try await withMonitor { monitor, defaults, _, _ in
        #expect(monitor.preferences.shortcuts == [.minute, .fiveMinutes, .hour])
        monitor.range = .fiveMinutes
        let range = try #require(RangeChoice(rawValue: 37 * 60))
        monitor.preferences.setShortcuts([.minute, range, .day])
        #expect(monitor.range == range)
        #expect(monitor.reportRanges == [.minute, range, .day])
        let restored = Monitor(defaults: defaults)
        #expect(restored.range == range)
        #expect(restored.preferences.shortcuts == monitor.preferences.shortcuts)
        restored.preferences.setShortcuts([.minute, .minute, .day])
        #expect(restored.range == range)
        restored.preferences.setShortcuts(RangeChoice.defaults)
        #expect(restored.range == .fiveMinutes)
        #expect(restored.reportRanges.last == .day)
        #expect(RangeChoice.shortcuts([60, 60, 3600]) == RangeChoice.defaults)
        #expect(RangeChoice.shortcuts([0, 240, 999999]) == RangeChoice.defaults)
        #expect(RangeChoice(rawValue: 0) == nil)
        #expect(RangeChoice(rawValue: 59) == nil)
        #expect(RangeChoice(rawValue: 61) == nil)
        #expect(RangeChoice(rawValue: 86460) == nil)
        #expect(range.label == "37 分钟")
        #expect(RangeChoice.day.label == "24 小时")
    }
}

@Test @MainActor func archiveWritesOnlyAtCheckpointAndRestoresWithoutChangingSession() async throws {
    try await withMonitor { monitor, defaults, archive, folder in
        let now = floor(Date().timeIntervalSince1970)
        for i in 0..<300 { monitor.apply(usageTick(now - 602 + Double(i * 2))) }
        archive.finish()
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        monitor.apply(usageTick(now - 2))
        archive.finish()
        let oneBlock = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(oneBlock.count == 1)
        monitor.apply(usageTick(now))
        monitor.finishTracking()
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(files.count == 2)
        let restored = Monitor(defaults: defaults, archive: archive)
        await restored.restoreActivity()
        #expect(restored.storageMessage == nil)
        #expect(restored.series.samples.count == 302)
        #expect(restored.totalRead == 0 && restored.totalWrite == 0)
        let report = restored.processHistory.report(seconds: 86400, endingAt: now)
        #expect(report.rows.first?.read == 302 * MB)
        #expect(report.observed == 604)
        restored.apply(usageTick(now + 65))
        let resumed = restored.processHistory.report(seconds: 86400, endingAt: now + 65)
        #expect(resumed.rows.first?.read == 303 * MB)
        #expect(resumed.observed == 606)
        restored.visible = true
        restored.preferences.setShortcuts([.minute, .hour, .day])
        restored.range = .day
        #expect(restored.chart.observed == 606)
        #expect(restored.chart.read.filter(\.startsSegment).count == 2)
        #expect(restored.chart.totals?.read == 606 * MB)
    }
}

@Test @MainActor func privacyControlsKeepAlertsAndSessionSeparate() async throws {
    try await withMonitor { monitor, _, archive, folder in
        let now = floor(Date().timeIntervalSince1970)
        monitor.incidents = [Incident(finding: Finding(.write, .sustained, 80 * MB), pressure: .normal)]
        monitor.apply(usageTick(now))
        monitor.finishTracking()
        let unrelated = folder.appendingPathComponent("unrelated.txt")
        try Data().write(to: unrelated)
        monitor.preferences.saveHistory = false
        archive.finish()
        #expect(monitor.series.samples.count == 1)
        #expect(monitor.processHistory.end == now)
        let remaining = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(remaining == ["unrelated.txt"])
        monitor.apply(usageTick(now + 2))
        monitor.finishTracking()
        let unsaved = await archive.load(at: now + 2)
        #expect(unsaved.series.samples.isEmpty)
        monitor.preferences.saveHistory = true
        archive.finish()
        let saved = await archive.load(at: now + 2)
        #expect(saved.series.samples.count == 2)
        monitor.clearActivity()
        archive.finish()
        let cleared = await archive.load(at: now + 2)
        #expect(cleared.series.samples.isEmpty)
        #expect(cleared.processes.end == nil)
        #expect(monitor.processHistory.end == nil)
        #expect(monitor.series.samples.isEmpty)
        #expect(monitor.totalRead == 4 * MB)
        #expect(monitor.incidents.count == 1)
    }
}

@Test @MainActor func corruptOrExpiredBlocksDoNotHideRecentData() async throws {
    try await withMonitor { monitor, _, archive, folder in
        let now = floor(Date().timeIntervalSince1970)
        monitor.apply(usageTick(now - 88000))
        monitor.checkpoint(at: now - 88000, force: true)
        monitor.apply(usageTick(now))
        monitor.finishTracking()
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(files.count == 1)
        let broken = folder.appendingPathComponent("\(Int64(now - 60) * 1000).disksee")
        try Data("damaged".utf8).write(to: broken)
        let data = await archive.load(at: now)
        #expect(data.hadError)
        #expect(data.series.samples.count == 1)
        #expect(data.processes.report(seconds: 86400, endingAt: now).rows.first?.read == MB)
        let expired = await archive.load(at: now + 86401)
        #expect(expired.series.samples.isEmpty)
        #expect(expired.processes.end == nil)
        #expect(!expired.hadError)
    }
}

@Test @MainActor func reportIsBuiltOnDemandAndUsesSelectedTimes() async throws {
    try await withMonitor { monitor, _, _, _ in
        let now = 1_800_000_000.0
        monitor.apply(usageTick(now - 700))
        monitor.apply(usageTick(now, pid: 345))
        #expect(monitor.report == nil)
        monitor.visible = true
        monitor.page = .processTotals
        await monitor.reportTask?.value
        #expect(monitor.report?.rows.count == 2)
        monitor.processPeriod = .recent(.minute)
        await monitor.reportTask?.value
        #expect(monitor.report?.rows.map(\.id.pid) == [345])
        monitor.processPeriod = .custom(start: Date(timeIntervalSince1970: now - 800),
                                        end: Date(timeIntervalSince1970: now - 600))
        await monitor.reportTask?.value
        #expect(monitor.report?.rows.map(\.id.pid) == [123])
        monitor.visible = false
        #expect(monitor.report == nil)
        #expect(monitor.reportTask == nil)
    }
}

@Test func sortedListsCanGroupAndSearchByNameAndPID() {
    let items = [
        ProcessUsage(id: .init(pid: 123, start: 1), name: "Browser", read: 30, write: 5),
        ProcessUsage(id: .init(pid: 456, start: 2), name: "Browser", read: 1, write: 30),
        ProcessUsage(id: .init(pid: 789, start: 3), name: "Other", read: 12, write: 29)
    ]
    let byRead = UsageList(items, search: "", grouped: false, sort: .read)
    #expect(byRead.rows.map(\.item.id.pid) == [123, 789, 456])
    let byWrite = UsageList(items, search: "", grouped: false, sort: .write)
    #expect(byWrite.rows.map(\.item.id.pid) == [456, 789, 123])
    let byTotal = UsageList(items, search: "", grouped: false, sort: .total)
    #expect(byTotal.rows.map(\.item.id.pid) == [789, 123, 456])
    let grouped = UsageList(items, search: "broW", grouped: true, sort: .total)
    #expect(grouped.rows.count == 1)
    #expect(grouped.rows.first?.count == 2)
    #expect(grouped.read == 31 && grouped.write == 35)
    let filtered = UsageList(items, search: " 456 ", grouped: true, sort: .total)
    #expect(filtered.rows.count == 1)
    #expect(filtered.rows.first?.count == 1)
    #expect(filtered.write == 30)
}

@Test @MainActor func clearingDoesNotReintroduceThePriorScan() async throws {
    try await withMonitor { monitor, _, _, _ in
        let time = Date().timeIntervalSince1970
        monitor.apply(usageTick(time - 1))
        monitor.clearActivity()
        monitor.apply(usageTick(time + 1))
        #expect(monitor.processHistory.end == nil)
        #expect((monitor.series.samples.last?.duration ?? 2) <= 1)
        monitor.apply(usageTick(time + 3))
        let report = monitor.processHistory.report(seconds: 60, endingAt: time + 3)
        #expect(report.rows.first?.read == MB)
        #expect(report.observed == 2)
        #expect(monitor.totalRead == 6 * MB)
    }
}

@Test @MainActor func legacyWrappedWriteDoesNotDistortGroupedRowsOrTotals() async throws {
    try await withMonitor { _, _, archive, folder in
        // Original v1.3.0 shape without an exclusion flag. Keep the on-disk
        // fixture unchanged, even when the user opens the app repeatedly.
        let legacy = """
        {"samples":[],"minutes":[{"start":1799999940,"end":1800000000,"observed":60,"rows":[
          {"source":{"id":{"pid":42,"start":1},"name":"Worker"},"read":3000,"write":18446744073709518848},
          {"source":{"id":{"pid":43,"start":2},"name":"Worker"},"read":4000,"write":1500},
          {"source":{"id":{"pid":44,"start":3},"name":"Other"},"read":1,"write":5000}
        ]}]}
        """
        let data = try (Data(legacy.utf8) as NSData).compressed(using: .lzfse) as Data
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("1800000000000.disksee")
        try data.write(to: file)
        for _ in 0..<2 {
            let loaded = await archive.load(at: 1_800_000_000)
            #expect(!loaded.hadError)
            let report = loaded.processes.report(seconds: 86400, endingAt: 1_800_000_000)
            #expect(report.excludedInvalidIO)
            let list = UsageList(report.rows, search: "", grouped: true, sort: .write)
            #expect(list.rows.first?.item.name == "Other")
            #expect(list.rows.last?.item.read == 7000)
            #expect(list.rows.last?.item.write == 1500)
            #expect(list.read == 7001)
            #expect(list.write == 6500)
            #expect(list.peak == 7000)
        }
        let original = try Data(contentsOf: file)
        #expect(original == data)
    }
}
