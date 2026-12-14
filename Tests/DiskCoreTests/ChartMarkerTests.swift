import Foundation
import Testing
@testable import DiskCore

@Test func markersOnlyRepresentRecordedTime() {
    let now = Date()
    let finding = Finding(.write, .sustained, 80 * MB)
    let id = UUID()
    let marks = ChartMarker.layout(events: [
        (UUID(), now.addingTimeInterval(-65), finding),
        (UUID(), now.addingTimeInterval(-59), finding),
        (id, now.addingTimeInterval(-15), finding),
        (UUID(), now.addingTimeInterval(2), finding)
    ], endingAt: now, seconds: 60, available: 50)
    #expect(marks.map(\.id) == [id])
    #expect(marks.first?.fraction == 0.75)
}

@Test func closeAlertsShareTheLatestTargetWithoutLosingCount() {
    let now = Date()
    let finding = Finding(.operations, .sustained, 5000)
    let swap = Finding(.swap, .growth, GB)
    let latest = UUID()
    let marks = ChartMarker.layout(events: [
        (UUID(), now.addingTimeInterval(-2), finding),
        (latest, now, swap),
        (UUID(), now.addingTimeInterval(-12), finding)
    ], endingAt: now, seconds: 60, available: 60)
    #expect(marks.map(\.count) == [2, 1])
    #expect(marks.first?.id == latest)
    #expect(marks.first?.metric == .swap)
}

@Test func atMostOneMarkerPerTapTarget() {
    let now = Date()
    let events = (0..<50).map { (UUID(), now.addingTimeInterval(-Double($0)), Finding(.read, .sustained, GB)) }
    let marks = ChartMarker.layout(events: events, endingAt: now, seconds: 60, available: 60)
    #expect(marks.reduce(0) { $0 + $1.count } == 50)
    for (a, b) in zip(marks, marks.dropFirst()) {
        #expect(a.fraction - b.fraction >= 0.065)
    }
}
