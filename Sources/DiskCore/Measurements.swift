import Foundation

// Throughput and storage use decimal units. The kernel reports swap in VM pages.
public let MB = 1_000_000.0
public let GB = MB * 1_000

public struct DiskCounters: Sendable {
    public let read: UInt64
    public let write: UInt64
    public let operations: UInt64

    public init(read: UInt64, write: UInt64, operations: UInt64) {
        self.read = read
        self.write = write
        self.operations = operations
    }
}

public enum Pressure: String, Codable, Sendable {
    case normal = "正常", warning = "偏高", critical = "很高", unknown = "未知"
}

public struct MemoryStats: Sendable {
    public var used: UInt64?
    public var outBytes: UInt64?
    public var pressure: Pressure

    public init(used: UInt64? = nil, outBytes: UInt64? = nil, pressure: Pressure = .unknown) {
        self.used = used
        self.outBytes = outBytes
        self.pressure = pressure
    }
}

public struct Capacity: Sendable, Equatable {
    public let total: Double
    public let available: Double

    public var fraction: Double { min(1, max(0, 1 - available / total)) }

    public init?(total: Double, available: Double) {
        guard total > 0, available >= 0, available <= total else { return nil }
        self.total = total
        self.available = available
    }
}

public struct Reading: Sendable {
    public let time: TimeInterval
    public let disks: [UInt64: DiskCounters]
    public let memory: MemoryStats

    public init(time: TimeInterval, disks: [UInt64: DiskCounters], memory: MemoryStats) {
        self.time = time
        self.disks = disks
        self.memory = memory
    }
}

public struct Rates: Codable, Sendable, Equatable {
    public var read: Double
    public var write: Double
    public var operations: Double

    public init(read: Double, write: Double, operations: Double = 0) {
        self.read = read
        self.write = write
        self.operations = operations
    }
}

public struct Sample: Codable, Sendable {
    public let time: TimeInterval
    public let duration: TimeInterval
    public let disk: Rates?
    public let swapOut: Double?
    public let swapUsed: Double?
    public let pressure: Pressure

    public init(time: TimeInterval, duration: TimeInterval, disk: Rates?, swapOut: Double? = nil,
                swapUsed: Double? = nil, pressure: Pressure = .unknown) {
        self.time = time
        self.duration = duration
        self.disk = disk
        self.swapOut = swapOut
        self.swapUsed = swapUsed
        self.pressure = pressure
    }
}

public struct RateMeter {
    private var previous: Reading?

    public init() {}

    // Match devices individually. A hot-plugged drive can have days of accumulated I/O.
    public mutating func measure(_ current: Reading) -> Sample? {
        defer { previous = current }
        guard let previous else { return nil }
        let duration = current.time - previous.time
        guard duration >= 0.1, duration <= 12 else { return nil }

        var disk: Rates?
        for (id, value) in current.disks {
            guard let before = previous.disks[id],
                  value.read >= before.read, value.write >= before.write,
                  value.operations >= before.operations else { continue }
            var result = disk ?? Rates(read: 0, write: 0)
            result.read += Double(value.read - before.read) / duration
            result.write += Double(value.write - before.write) / duration
            result.operations += Double(value.operations - before.operations) / duration
            disk = result
        }
        var out: Double?
        if let start = previous.memory.outBytes, let end = current.memory.outBytes, end >= start {
            out = Double(end - start) / duration
        }
        return Sample(time: current.time, duration: duration, disk: disk, swapOut: out,
                      swapUsed: current.memory.used.map { Double($0) }, pressure: current.memory.pressure)
    }
}
