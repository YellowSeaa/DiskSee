import Foundation

/// A PID can be reused while the old instance is still in the 24-hour history.
public struct ProcessIdentity: Hashable, Codable, Sendable {
    public let pid: Int32
    public let start: UInt64

    public init(pid: Int32, start: UInt64) {
        self.pid = pid
        self.start = start
    }
}

/// The same process can appear in 1,440 minutes. Share its immutable identity
/// and name, retaining just a reference and two byte counts in each row.
public struct ProcessUsage: Identifiable, Equatable, Codable, Sendable {
    private final class Source: Codable, Equatable, Sendable {
        let id: ProcessIdentity
        let name: String

        init(id: ProcessIdentity, name: String) {
            self.id = id
            self.name = name
        }

        static func == (lhs: Source, rhs: Source) -> Bool {
            lhs === rhs || (lhs.id == rhs.id && lhs.name == rhs.name)
        }
    }

    private let source: Source
    public var id: ProcessIdentity { source.id }
    public var name: String { source.name }
    public var read: Double
    public var write: Double

    public init(id: ProcessIdentity, name: String, read: Double, write: Double) {
        source = Source(id: id, name: name)
        self.read = read
        self.write = write
    }

    public var total: Double { read + write }
}

/// Byte deltas from two consecutive successful scans, including processes
/// outside the live top three. An empty scan with coverage means idle.
public struct ProcessInterval: Sendable {
    public let duration: Double
    public let changes: [ProcessUsage]

    public init(duration: Double, changes: [ProcessUsage]) {
        self.duration = duration
        self.changes = changes
    }
}

public struct ProcessReport: Sendable {
    public let rows: [ProcessUsage]
    public let observed: Double
    public let end: Double

    public init(rows: [ProcessUsage] = [], observed: Double = 0, end: Double = 0) {
        self.rows = rows
        self.observed = observed
        self.end = end
    }
}

private extension Dictionary where Key == ProcessIdentity, Value == ProcessUsage {
    mutating func add(_ row: ProcessUsage, fraction: Double, reusing previous: ProcessUsage? = nil) {
        if let i = index(forKey: row.id) {
            values[i].read += row.read * fraction
            values[i].write += row.write * fraction
        } else {
            var entry = row
            if let previous, previous.name == row.name { entry = previous }
            entry.read = row.read * fraction
            entry.write = row.write * fraction
            self[row.id] = entry
        }
    }
}

/// The current minute and previous identities use hash tables. Older minutes
/// are stored in compact arrays. Retain original intervals for short live queries.
public struct ProcessMinute: Codable, Sendable {
    public let start: Double
    public let end: Double
    public let observed: Double
    public let rows: [ProcessUsage]

    fileprivate func contribute(from lower: Double, through upper: Double,
                                 to totals: inout [ProcessIdentity: ProcessUsage]) -> Double {
        let overlap = min(upper, end) - max(lower, start)
        guard overlap > 0, end > start else { return 0 }
        let fraction = overlap / (end - start)
        for row in rows { totals.add(row, fraction: fraction) }
        return observed * fraction
    }
}

public struct ProcessHistory: Sendable {
    public static let retention: Double = 24 * 3600
    private var minutes = ArraySlice<ProcessMinute>()
    private var recent = ArraySlice<ProcessMinute>()
    private var pending = [ProcessIdentity: ProcessUsage]()
    private var lastMinute = [ProcessIdentity: ProcessUsage]()
    private var start = 0.0
    private var observed = 0.0
    public private(set) var end: Double?

    public init() {}

    private var current: ProcessMinute? {
        guard let end, observed > 0 else { return nil }
        return ProcessMinute(start: start, end: end, observed: observed, rows: Array(pending.values))
    }

    public mutating func seal() {
        guard let current else { return }
        minutes.append(current)
        swap(&pending, &lastMinute)
        pending.removeAll(keepingCapacity: true)
        observed = 0
    }

    public mutating func append(_ interval: ProcessInterval, endingAt time: Double) {
        guard time.isFinite, interval.duration > 0, interval.duration <= 30 else { return }
        let left = time - interval.duration
        if let end {
            guard time > end, left >= end - 0.001 else { return }
            if left > end + 0.001 { seal() }
        }
        // An observation may straddle a minute boundary. Preserve the byte
        // count and apportion it by actual elapsed time on both sides.
        let first = max(left, end ?? left)
        let duration = time - first
        recent.append(ProcessMinute(start: first, end: time, observed: duration, rows: interval.changes))
        var cursor = first
        while cursor < time {
            if observed == 0 { start = cursor }
            let boundary = (floor(cursor / 60) + 1) * 60
            let next = min(time, boundary)
            guard next > cursor else { return }
            let seconds = next - cursor
            let fraction = seconds / duration
            for row in interval.changes {
                pending.add(row, fraction: fraction, reusing: lastMinute[row.id])
            }
            observed += seconds
            end = next
            if next == boundary { seal() }
            cursor = next
        }
        prune(at: time)
    }

    public mutating func prune(at time: Double) {
        let cutoff = time - Self.retention
        if let end, end <= cutoff || end > time + 1 { self = Self(); return }
        while let first = recent.first, first.end <= time - 300 { recent.removeFirst() }
        if recent.startIndex >= 32 { recent = Array(recent)[...] }
        while let first = minutes.first, first.end <= cutoff { minutes.removeFirst() }
        if minutes.startIndex >= 32 { minutes = Array(minutes)[...] }
    }

    public func report(seconds: Double, endingAt time: Double) -> ProcessReport {
        guard seconds > 0, time.isFinite else { return ProcessReport() }
        let lower = time - min(seconds, Self.retention)
        var totals = [ProcessIdentity: ProcessUsage]()
        var covered = 0.0
        let fine = recent.first.map { $0.start <= lower } ?? false
        if !fine, let current { covered += current.contribute(from: lower, through: time, to: &totals) }
        for minute in (fine ? recent : minutes).reversed() {
            if minute.end <= lower { break }
            covered += minute.contribute(from: lower, through: time, to: &totals)
        }
        return ProcessReport(rows: Array(totals.values), observed: covered, end: time)
    }

    public func records(since time: Double) -> [ProcessMinute] {
        var recent = [ProcessMinute]()
        if let current, current.end > time { recent.append(current) }
        for minute in minutes.reversed() {
            if minute.end <= time { break }
            recent.append(minute)
        }
        return recent.reversed()
    }

    public mutating func restore(_ saved: [ProcessMinute], at time: Double) {
        for minute in saved where minute.end <= time && minute.end > time - Self.retention &&
            minute.end > minute.start && minute.start >= (end ?? -.infinity) - 0.001 {
            start = minute.start
            end = minute.end
            observed = minute.observed
            for row in minute.rows {
                pending.add(row, fraction: 1, reusing: lastMinute[row.id])
            }
            seal()
        }
    }
}
