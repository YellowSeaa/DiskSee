import Foundation

/// Position incidents relative to the latest sample. Nearby markers share
/// a click target that opens the most recent record in the group.
public struct ChartMarker: Identifiable, Sendable {
    public let id: UUID
    public var metric: Metric { finding.metric }
    public let fraction: Double
    public let finding: Finding
    public private(set) var count: Int

    public static func layout(events: [(id: UUID, date: Date, finding: Finding)], endingAt end: Date,
                              seconds: Double, available: Double) -> [Self] {
        guard seconds > 0, available > 0 else { return [] }
        var result = [Self]()
        for event in events.sorted(by: { $0.date > $1.date }) {
            let age = end.timeIntervalSince(event.date)
            guard age >= 0, age <= min(seconds, available) else { continue }
            let fraction = 1 - age / seconds
            if let last = result.last, last.fraction - fraction < 0.065 {
                result[result.count - 1].count += 1
            } else {
                result.append(Self(id: event.id, fraction: fraction,
                                   finding: event.finding, count: 1))
            }
        }
        return result
    }
}
