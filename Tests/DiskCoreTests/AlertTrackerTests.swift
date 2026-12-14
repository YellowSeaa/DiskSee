import Testing
import Foundation
@testable import DiskCore

@Test func simultaneousAlertsAccumulateIndependently() throws {
    let write = Finding(.write, .sustained, 80 * MB)
    let read = Finding(.read, .amount, 12 * GB)
    let writeID = UUID()
    var tracker = AlertTracker()
    tracker.start(id: writeID, metric: .write)
    tracker.start(id: UUID(), metric: .read)
    let a = Sample(time: 12, duration: 2, disk: Rates(read: MB, write: 50 * MB))
    let b = Sample(time: 13, duration: 1, disk: Rates(read: MB, write: 300 * MB))
    let pending = tracker.advance(a, active: [write, read])
    #expect(pending.isEmpty)
    let reads = tracker.advance(b, active: [write])
    #expect(reads.count == 1)
    #expect(reads.first?.amount == 2 * MB)
    #expect(tracker.ongoing[.read] == nil)
    let writes = tracker.advance(nil, active: [])
    let progress = try #require(writes.first)
    #expect(progress.id == writeID)
    #expect(progress.amount == 400 * MB)
    #expect(progress.peak == 300 * MB)
    #expect(progress.seconds == 3)
    #expect(tracker.ongoing.isEmpty)
    let data = try JSONEncoder().encode(progress)
    #expect(try JSONDecoder().decode(AlertProgress.self, from: data) == progress)
}

@Test func clearingAnActiveAlertDoesNotBringItBack() {
    let busy = Finding(.operations, .sustained, 6500)
    let out = Finding(.swap, .sustained, 10 * MB)
    var tracker = AlertTracker()
    tracker.start(id: UUID(), metric: .swap)
    tracker.start(id: UUID(), metric: .operations)
    let sample = Sample(time: 40, duration: 1.5, disk: Rates(read: 0, write: 0, operations: 7000),
                        swapOut: 11 * MB)
    _ = tracker.advance(sample, active: [busy, out])
    #expect(tracker.ongoing[.swap]?.amount == 16.5 * MB)
    #expect(tracker.ongoing[.operations]?.amount == 10500)
    tracker.discard(.swap)
    let completed = tracker.advance(nil, active: [])
    #expect(completed.map(\.metric) == [.operations])
}

@Test func missingDataDoesNotCountAsTimeOrBytes() {
    var progress = AlertProgress(id: UUID(), metric: .read)
    progress.record(Sample(time: 50, duration: 2, disk: nil))
    #expect(progress.seconds == 0)
    #expect(progress.amount == 0)
}
