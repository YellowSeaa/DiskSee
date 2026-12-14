import Foundation

public enum Sensitivity: String, CaseIterable, Codable, Sendable {
    case sensitive = "灵敏", balanced = "标准", relaxed = "宽松"

    public var scale: Double {
        switch self {
        case .sensitive: 0.5
        case .balanced: 1
        case .relaxed: 2
        }
    }
}

public enum Metric: String, CaseIterable, Codable, Sendable {
    case read = "读取", write = "写入", operations = "频繁访问", swap = "Swap"
}

public struct Rules: Codable, Sendable, Equatable {
    public var sensitivity: Sensitivity = .balanced
    public var enabled = Set(Metric.allCases)
    public init() {}

    public func sustained(_ metric: Metric) -> Double {
        let base: Double = switch metric {
        case .read: 150 * MB
        case .write: 60 * MB
        case .operations: 3_000
        case .swap: 8 * MB
        }
        return base * sensitivity.scale
    }

    public func amount(_ metric: Metric) -> Double {
        switch metric {
        case .read: 12 * GB * sensitivity.scale
        case .write: 4 * GB * sensitivity.scale
        case .swap: 512 * MB * sensitivity.scale
        case .operations: .infinity
        }
    }

    public func relativeFloor(_ metric: Metric) -> Double {
        switch metric {
        case .read: 30 * MB * sensitivity.scale
        case .write: 12 * MB * sensitivity.scale
        case .operations, .swap: .infinity
        }
    }
}

public struct Finding: Codable, Sendable, Equatable {
    public enum Reason: String, Codable, Sendable {
        case sustained, aboveBaseline, amount, growth
    }
    public let metric: Metric
    public let reason: Reason
    public let value: Double
    public let baseline: Double?

    public var seconds: Double { reason == .amount || reason == .growth ? 300 : 20 }

    public init(_ metric: Metric, _ reason: Reason, _ value: Double, baseline: Double? = nil) {
        self.metric = metric
        self.reason = reason
        self.value = value
        self.baseline = baseline
    }
}

public struct Detection: Sendable {
    public let active: [Finding]
    public let started: [Finding]
    public init(active: [Finding] = [], started: [Finding] = []) {
        self.active = active
        self.started = started
    }
}

public struct Detector {
    private var history = [Sample]()
    private var lastFired = [Metric: TimeInterval]()
    private var active = [Metric: (finding: Finding, time: TimeInterval)]()

    public init() {}

    public mutating func reset() {
        history.removeAll(keepingCapacity: true)
        active.removeAll()
    }

    public mutating func add(_ sample: Sample, rules: Rules) -> Detection {
        let now = sample.time
        if let previous = history.last, abs(now - sample.duration - previous.time) > 0.5 {
            reset()
        }
        history.append(sample)
        history.removeAll { $0.time <= now - 320 }

        var started: [Finding] = []
        var current: [Finding] = []
        for metric in Metric.allCases {
            guard rules.enabled.contains(metric) else {
                active[metric] = nil
                continue
            }
            if let finding = evaluate(metric, rules: rules, sample: sample) {
                if active[metric] == nil && now - (lastFired[metric] ?? -.infinity) >= 600 {
                    started.append(finding)
                    lastFired[metric] = now
                }
                active[metric] = (finding, now)
            } else if let saved = active[metric], now - saved.time > 8 {
                active[metric] = nil
            }
            if let saved = active[metric] { current.append(saved.finding) }
        }
        return Detection(active: current, started: started)
    }

    /// Average physical traffic over the alert window, including gaps where nothing happened.
    public func context(for finding: Finding) -> Rates? {
        guard let now = history.last?.time else { return nil }
        var seconds = 0.0
        var totals = Rates(read: 0, write: 0)
        for item in history {
            guard let rates = item.disk else { continue }
            let dt = max(0, min(item.duration, finding.seconds - (now - item.time)))
            seconds += dt
            totals.read += rates.read * dt
            totals.write += rates.write * dt
            totals.operations += rates.operations * dt
        }
        guard seconds > 0 else { return nil }
        return Rates(read: totals.read / seconds, write: totals.write / seconds,
                     operations: totals.operations / seconds)
    }

    private func evaluate(_ metric: Metric, rules: Rules, sample: Sample) -> Finding? {
        let now = sample.time
        var fast = Window()
        var baseline = Window()
        var total = 0.0
        var minimumSwap = Double.infinity
        let limit = rules.sustained(metric)
        let relativeFloor = rules.relativeFloor(metric)
        for item in history {
            // Weight the two edges of a window by actual elapsed time. The UI samples
            // faster when open, so counting samples would skew both rate and volume.
            let age = now - item.time
            let overlap = max(0, min(item.duration, 20 - age))
            if metric == .swap, age <= 300, let used = item.swapUsed {
                minimumSwap = min(minimumSwap, used)
            }
            guard let rate = item.value(for: metric) else { continue }
            fast.add(rate, seconds: overlap, high: limit, floor: relativeFloor)
            let old = max(0, min(item.duration, 320 - age) - overlap)
            baseline.add(rate, seconds: old, high: limit, floor: relativeFloor)
            total += rate * max(0, min(item.duration, 300 - age))
        }

        // A single fast sample should not qualify as sustained activity.
        if fast.seconds >= 19.99, sample.value(for: metric) != nil {
            if fast.mean >= limit, fast.highSeconds >= 12 {
                return Finding(metric, .sustained, fast.mean)
            }
            if baseline.seconds >= 90, fast.mean >= max(relativeFloor, 6 * baseline.mean),
               fast.elevatedSeconds >= 12 {
                return Finding(metric, .aboveBaseline, fast.mean, baseline: baseline.mean)
            }
        }
        if metric == .swap {
            if let used = sample.swapUsed, used - minimumSwap >= rules.amount(.swap) {
                return Finding(.swap, .growth, used - minimumSwap)
            }
        } else if sample.disk != nil, total >= rules.amount(metric) {
            return Finding(metric, .amount, total)
        }
        return nil
    }
}

private extension Sample {
    func value(for metric: Metric) -> Double? {
        switch metric {
        case .read: disk?.read
        case .write: disk?.write
        case .operations: disk?.operations
        case .swap: swapOut
        }
    }
}

private struct Window {
    var seconds = 0.0
    var sum = 0.0
    var highSeconds = 0.0
    var elevatedSeconds = 0.0
    var mean: Double { seconds > 0 ? sum / seconds : 0 }

    mutating func add(_ rate: Double, seconds duration: Double, high: Double, floor: Double) {
        seconds += duration
        sum += rate * duration
        if rate >= high / 2 { highSeconds += duration }
        if rate >= floor / 2 { elevatedSeconds += duration }
    }
}
