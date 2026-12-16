import Foundation

/// The preferences format has always stored seconds. Limit editing to whole
/// minutes so every shortcut fits in the same menu bar popover.
struct RangeChoice: RawRepresentable, Hashable, Sendable {
    let rawValue: Int

    static let minute = RangeChoice(minutes: 1)
    static let fiveMinutes = RangeChoice(minutes: 5)
    static let hour = RangeChoice(minutes: 60)
    static let day = RangeChoice(minutes: 1440)
    static let defaults: [Self] = [.minute, .fiveMinutes, .hour]

    private init(minutes: Int) { rawValue = minutes * 60 }

    init?(rawValue: Int) {
        guard (60...86400).contains(rawValue), rawValue.isMultiple(of: 60) else { return nil }
        self.rawValue = rawValue
    }

    var minutes: Int { rawValue / 60 }
    var label: String {
        minutes.isMultiple(of: 60) ? "\(minutes / 60) 小时" : "\(minutes) 分钟"
    }

    static func shortcuts(_ saved: [Int]?) -> [Self] {
        guard let saved, saved.count == 3 else { return defaults }
        let values = saved.compactMap { Self(rawValue: $0) }
        return Set(values).count == 3 ? values : defaults
    }
}

enum ProcessPeriod: Equatable, Sendable {
    case recent(RangeChoice)
    case custom(start: Date, end: Date)

    func bounds(at now: Double) -> (seconds: Double, end: Double) {
        switch self {
        case .recent(let range): return (Double(range.rawValue), now)
        case .custom(let start, let end):
            let lower = max(now - 86400, start.timeIntervalSince1970)
            let upper = min(now, end.timeIntervalSince1970)
            return (max(0, upper - lower), upper)
        }
    }
}

extension Preferences {
    var shortcuts: [RangeChoice] { RangeChoice.shortcuts(chartRanges) }

    mutating func setShortcuts(_ values: [RangeChoice]) {
        guard values.count == 3, Set(values).count == 3 else { return }
        let index = shortcuts.firstIndex { $0.rawValue == range } ?? 0
        chartRanges = values.map(\.rawValue)
        if !values.contains(where: { $0.rawValue == range }) { range = values[index].rawValue }
    }
}
