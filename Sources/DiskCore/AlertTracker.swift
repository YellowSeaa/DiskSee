import Foundation

/// Traffic observed *after* an alert fires. The triggering sample already
/// belongs to the pre-alert trace, so adding it here would count it twice.
public struct AlertProgress: Codable, Equatable, Sendable {
    public let id: UUID
    public let metric: Metric
    public private(set) var seconds = 0.0
    public private(set) var amount = 0.0
    public private(set) var peak = 0.0

    public init(id: UUID, metric: Metric) {
        self.id = id
        self.metric = metric
    }

    public mutating func record(_ sample: Sample) {
        let value: Double? = switch metric {
        case .read: sample.disk?.read
        case .write: sample.disk?.write
        case .operations: sample.disk?.operations
        case .swap: sample.swapOut
        }
        guard let value, sample.duration > 0 else { return }
        seconds += sample.duration
        amount += value * sample.duration
        peak = max(peak, value)
    }
}

public struct AlertTracker: Sendable {
    public private(set) var ongoing: [Metric: AlertProgress] = [:]

    public init() {}

    public mutating func start(id: UUID, metric: Metric) {
        ongoing[metric] = AlertProgress(id: id, metric: metric)
    }

    /// A missing sample means the timing baseline has been reset (e.g. after sleep).
    public mutating func advance(_ sample: Sample?, active: [Finding]) -> [AlertProgress] {
        guard !ongoing.isEmpty else { return [] }
        var finished = [AlertProgress]()
        for metric in Metric.allCases where ongoing[metric] != nil {
            if let sample, active.contains(where: { $0.metric == metric }) {
                ongoing[metric]?.record(sample)
            } else if let record = ongoing.removeValue(forKey: metric), record.seconds > 0 {
                finished.append(record)
            }
        }
        return finished
    }

    public mutating func discard(_ metric: Metric?) {
        if let metric { ongoing[metric] = nil }
        else { ongoing.removeAll() }
    }
}
