import Darwin
import Foundation

public enum Ranking: String, Codable, CaseIterable, Sendable {
    case write = "写入", read = "读取", memory = "内存", growth = "内存增长", activity = "读写"
}

public struct ProcessHit: Identifiable, Codable, Sendable, Equatable {
    public let id: pid_t
    public let name: String
    public let ranking: Ranking
    public let value: Double

    /// Earlier releases may have attached an impossible I/O rate to an
    /// otherwise valid incident. Memory readings aren't I/O rates.
    public var hasValidAmount: Bool {
        guard value.isFinite, value >= 0 else { return false }
        switch ranking {
        case .read, .write: return value <= ProcessIO.maximumRate
        case .activity: return value <= 2 * ProcessIO.maximumRate
        case .memory, .growth: return true
        }
    }

    public init(id: pid_t, name: String, ranking: Ranking, value: Double) {
        self.id = id
        self.name = name
        self.ranking = ranking
        self.value = value
    }
}

/// Check each direction independently, before averaging or splitting a scan.
/// A negative correction can appear as a UInt64 just below 2^64. One TiB/s
/// per process per direction leaves ample headroom for real bursts. Only
/// the change is checked, never the lifetime counter or a report total.
enum ProcessIO {
    static let maximumRate = Double(1 << 40)

    static func checked(_ bytes: Double, over seconds: Double) -> Double {
        guard bytes.isFinite, bytes >= 0, bytes <= maximumRate * seconds else { return 0 }
        return bytes
    }
}

struct ProcessValues {
    let start: UInt64
    let read: UInt64
    let write: UInt64
    let memory: UInt64

    /// Both live rankings and cumulative history use the same integer deltas.
    /// Subtract before converting to Double so a large baseline stays precise.
    func delta(since previous: Self?, windowStart: UInt64) -> (read: Double, write: Double) {
        if let previous, start == previous.start {
            return (read >= previous.read ? Double(read - previous.read) : 0,
                    write >= previous.write ? Double(write - previous.write) : 0)
        }
        // Only a process born within this window can safely start at zero.
        guard start > windowStart else { return (0, 0) }
        return (Double(read), Double(write))
    }

    func value(_ ranking: Ranking, since previous: ProcessValues?, elapsed: Double,
               windowStart: UInt64 = .max) -> Double {
        if ranking == .memory { return Double(memory) }
        guard elapsed.isFinite, elapsed > 0 else { return 0 }
        if ranking == .growth {
            guard let previous, start == previous.start else { return 0 }
            return max(0, Double(memory) - Double(previous.memory))
        }
        let bytes = delta(since: previous, windowStart: windowStart)
        let r = ProcessIO.checked(bytes.read, over: elapsed)
        let w = ProcessIO.checked(bytes.write, over: elapsed)
        return (ranking == .read ? r : ranking == .write ? w : r + w) / elapsed
    }
}

struct ProcessSnapshot {
    let time: TimeInterval
    let absoluteTime: UInt64
    var entries: [pid_t: ProcessValues]

    func changes(since previous: Self, name: (ProcessIdentity) -> String) -> ProcessInterval? {
        let elapsed = time - previous.time
        guard elapsed > 0, elapsed <= 30, absoluteTime > previous.absoluteTime,
              !entries.isEmpty, !previous.entries.isEmpty else { return nil }
        var result = [ProcessUsage]()
        for (pid, item) in entries {
            let bytes = item.delta(since: previous.entries[pid], windowStart: previous.absoluteTime)
            guard bytes.read != 0 || bytes.write != 0 else { continue }
            let identity = ProcessIdentity(pid: pid, start: item.start)
            result.append(ProcessUsage(id: identity, name: name(identity),
                                       read: bytes.read, write: bytes.write))
        }
        return ProcessInterval(duration: elapsed, changes: result)
    }

    static func capture(time: TimeInterval) -> Self {
        let absoluteTime = mach_absolute_time()
        let capacity = max(128, Int(proc_listallpids(nil, 0)) + 128)
        var pids = [pid_t](repeating: 0, count: capacity)
        let count = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        var entries = Dictionary<pid_t, ProcessValues>(minimumCapacity: max(0, Int(count)))
        for pid in pids.prefix(max(0, Int(count))) where pid > 0 {
            var info = rusage_info_v2()
            let result = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
                }
            }
            guard result == 0 else { continue } // macOS restricts some system processes
            entries[pid] = ProcessValues(start: info.ri_proc_start_abstime,
                                         read: info.ri_diskio_bytesread, write: info.ri_diskio_byteswritten,
                                         memory: info.ri_phys_footprint)
        }
        return Self(time: time, absoluteTime: absoluteTime, entries: entries)
    }
}

public struct ProcessTracker {
    private var snapshots: [ProcessSnapshot] = []
    private var names = [pid_t: (start: UInt64, name: String)]()
    public var lastTime: TimeInterval? { snapshots.last?.time }
    public init() {}

    @discardableResult
    public mutating func update(at time: TimeInterval) -> ProcessInterval? {
        // Keep fine detail for live rankings and sparse checkpoints for alert context.
        if snapshots.count >= 2, let last = lastTime, time - last < 0.5 { return nil }
        let current = ProcessSnapshot.capture(time: time)
        let previous = snapshots.last
        append(current)
        guard let previous else { return nil }
        if names.count > max(512, current.entries.count * 2) {
            names = names.filter { current.entries[$0.key]?.start == $0.value.start }
        }
        return current.changes(since: previous) { identity in
            if let known = names[identity.pid], known.start == identity.start { return known.name }
            let title = Self.name(of: identity.pid)
            names[identity.pid] = (identity.start, title)
            return title
        }
    }

    mutating func append(_ entry: ProcessSnapshot) {
        snapshots.append(entry)
        let time = entry.time
        var lastKept = -Double.infinity
        snapshots.removeAll { snapshot in
            let age = time - snapshot.time
            if age > 315 { return true }
            if age > 24 && snapshot.time - lastKept < 12 { return true }
            lastKept = snapshot.time
            return false
        }
    }

    public func span(over seconds: Double) -> Double {
        guard let now = lastTime, let previous = checkpoint(seconds: seconds) else { return 0 }
        return now - previous.time
    }

    private func checkpoint(seconds: Double) -> ProcessSnapshot? {
        guard let now = lastTime else { return nil }
        let target = now - seconds
        return snapshots.dropLast().min { abs($0.time - target) < abs($1.time - target) }
    }

    public func top(_ ranking: Ranking, over seconds: Double = 6, count: Int = 3) -> [ProcessHit] {
        guard count > 0, let recent = snapshots.last else { return [] }
        let old = checkpoint(seconds: seconds)
        let elapsed = recent.time - (old?.time ?? recent.time)
        var top = [(pid: pid_t, value: Double)]()
        for (pid, data) in recent.entries {
            var baseline = old?.entries[pid]
            var windowStart = old?.absoluteTime ?? .max
            if ranking == .growth, baseline?.start != data.start {
                // A recently launched app can still grow within the five-minute
                // window. Only compare observed footprints with the same identity.
                guard let first = snapshots.dropLast().first(where: {
                    $0.time >= recent.time - seconds && $0.entries[pid]?.start == data.start
                }) else { continue }
                baseline = first.entries[pid]
                windowStart = first.absoluteTime
            }
            let score = data.value(ranking, since: baseline, elapsed: elapsed, windowStart: windowStart)
            guard score > 0, ranking != .growth || score >= MB,
                  top.count < count || score > (top.last?.value ?? 0) else { continue }
            let index = top.firstIndex { score > $0.value } ?? top.endIndex
            top.insert((pid, score), at: index)
            if top.count > count { top.removeLast() }
        }
        return top.map { ProcessHit(id: $0.pid, name: Self.name(of: $0.pid), ranking: ranking, value: $0.value) }
    }

    public func evidence(for finding: Finding, context: Rates?) -> ProcessHit? {
        let ranking: Ranking = switch finding.metric {
        case .read: .read
        case .write: .write
        case .operations: .activity
        case .swap: .growth
        }
        let hit = top(ranking, over: finding.seconds, count: 1).first
        return hit?.isRelevant(to: context) == true ? hit : nil
    }

    private static func name(of pid: pid_t) -> String {
        var buffer = [UInt8](repeating: 0, count: 256)
        let length = buffer.withUnsafeMutableBytes { proc_name(pid, $0.baseAddress, UInt32($0.count)) }
        return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : "进程 \(pid)"
    }
}

extension ProcessHit {
    // Ignore a barely active process if most traffic is invisible to this user.
    // VM growth is a separate observation, not a measure of swap bytes.
    func isRelevant(to rates: Rates?) -> Bool {
        guard hasValidAmount else { return false }
        switch ranking {
        case .growth: return value >= 32 * MB
        case .memory: return false
        case .read: return rates.map { $0.read > 0 && value >= $0.read * 0.05 } ?? false
        case .write: return rates.map { $0.write > 0 && value >= $0.write * 0.05 } ?? false
        case .activity:
            guard let rates, rates.read + rates.write > 0 else { return false }
            return value >= (rates.read + rates.write) * 0.05
        }
    }
}
