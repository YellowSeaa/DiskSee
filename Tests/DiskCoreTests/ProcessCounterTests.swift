import Foundation
import Testing
@testable import DiskCore

// A signed correction of -32 KiB has this bit pattern in the UInt64 counters.
// The 1.3.0 formatter reports this as 18447 PB.
private let wrapped = UInt64.max - 32_767
private let worker = ProcessIdentity(pid: 42, start: 10)

private func snapshot(_ time: UInt64, start: UInt64 = 10, read: UInt64, write: UInt64) -> ProcessSnapshot {
    ProcessSnapshot(time: Double(time), absoluteTime: time, entries: [
        worker.pid: ProcessValues(start: start, read: read, write: write, memory: 500)
    ])
}

@Test func wrappedWriteIsExcludedFromLiveAndCumulativeReadings() throws {
    let before = snapshot(20, read: 123, write: 0)
    let after = snapshot(25, read: 623, write: wrapped)
    let interval = try #require(after.changes(since: before) { _ in "Worker" })
    #expect(interval.changes.count == 1)
    #expect(interval.changes.first?.read == 500)
    #expect(interval.changes.first?.write == 0)
    var tracker = ProcessTracker()
    tracker.append(before)
    tracker.append(after)
    #expect(tracker.top(.write).isEmpty)
    #expect(tracker.top(.read).first?.value == 100)
    #expect(tracker.top(.activity).first?.value == 100)
    #expect(tracker.top(.memory).first?.value == 500)
    let context = Rates(read: 10, write: 60 * MB)
    #expect(tracker.evidence(for: Finding(.write, .sustained, 60 * MB), context: context) == nil)
}

@Test func newOrReusedProcessCannotIntroduceAWrappedCounter() throws {
    let before = snapshot(30, read: 1, write: 300)
    let after = snapshot(35, start: 31, read: UInt64.max, write: 50)
    let interval = try #require(after.changes(since: before) { _ in "Worker" })
    #expect(interval.changes.first?.read == 0)
    #expect(interval.changes.first?.write == 50)
    var tracker = ProcessTracker()
    tracker.append(before)
    tracker.append(after)
    #expect(tracker.top(.read).isEmpty)
    #expect(tracker.top(.activity).first?.value == 10)
}

@Test func counterRecoveryResumesWithoutCountingTheBadInterval() throws {
    var history = ProcessHistory()
    let scans = [
        snapshot(40, read: 0, write: 0),
        snapshot(50, read: 256, write: 2048),
        snapshot(60, read: 512, write: wrapped),
        snapshot(70, read: 768, write: 0),
        snapshot(80, read: 1024, write: 4096)
    ]
    for (previous, current) in zip(scans, scans.dropFirst()) {
        let interval = try #require(current.changes(since: previous) { _ in "Worker" })
        history.append(interval, endingAt: current.time)
    }
    let report = history.report(seconds: 40, endingAt: 80)
    #expect(report.rows.first?.read == 1024)
    #expect(report.rows.first?.write == 6144)
    #expect(report.observed == 40)
}

@Test func historicInvalidDirectionIsDroppedBeforeRangeClipping() throws {
    let bad = ProcessUsage(id: worker, name: "Worker", read: 543 * MB, write: Double(wrapped))
    let valid = ProcessUsage(id: worker, name: "Worker", read: 0, write: 1500)
    let archive = [
        ProcessMinute(start: 0, end: 60, observed: 60, rows: [bad]),
        ProcessMinute(start: 60, end: 120, observed: 60, rows: [valid])
    ]
    var history = ProcessHistory()
    history.restore(archive, at: 120)
    let report = history.report(seconds: 86400, endingAt: 120)
    #expect(report.rows.first?.read == 543 * MB)
    #expect(report.rows.first?.write == 1500)
    #expect(report.observed == 120)
    #expect(history.report(seconds: 1, endingAt: 60).rows.first?.write == 0)
    #expect(history.records(since: 0).first?.rows.first?.write == 0)
}

@Test func invalidDeltaIsRemovedBeforeItCanSplitAcrossMinutes() throws {
    let row = ProcessUsage(id: worker, name: "Worker", read: Double(wrapped), write: 5000)
    var history = ProcessHistory()
    history.append(ProcessInterval(duration: 10, changes: [row]), endingAt: 65)
    let first = history.report(seconds: 5, endingAt: 60)
    let second = history.report(seconds: 5, endingAt: 65)
    #expect(first.rows.first?.read == 0)
    #expect(second.rows.first?.read == 0)
    #expect(first.rows.first?.write == 2500)
    #expect(second.rows.first?.write == 2500)
}

@Test func fullMinuteOfLargeRealTransfersAndHighBaselinesSurvive() throws {
    let unit: UInt64 = 1 << 30
    let start = UInt64.max - 500 * unit
    let old = snapshot(20, read: start, write: 0)
    let next = snapshot(30, read: start + 1, write: 250 * unit)
    let scan = try #require(next.changes(since: old) { _ in "Worker" })
    var tracker = ProcessTracker()
    tracker.append(old)
    tracker.append(next)
    #expect(tracker.top(.read).first?.value == 0.1)
    #expect(tracker.top(.write).first?.value == 25 * Double(unit))

    var history = ProcessHistory()
    for t in stride(from: 10, through: 60, by: 10) {
        history.append(scan, endingAt: Double(t))
    }
    var restored = ProcessHistory()
    restored.restore(history.records(since: 0), at: 60)
    let report = restored.report(seconds: 60, endingAt: 60)
    #expect(report.rows.first?.read == 6)
    #expect(report.rows.first?.write == 1500 * Double(unit))
    #expect(!report.excludedInvalidIO)
}

@Test func excludedFlagSurvivesSavingAndIsLimitedToTheAffectedPeriod() throws {
    let bad = ProcessUsage(id: worker, name: "Worker", read: Double(wrapped), write: .infinity)
    let good = ProcessUsage(id: .init(pid: 17, start: 1), name: "Other", read: 1024, write: 2048)
    var history = ProcessHistory()
    history.append(ProcessInterval(duration: 10, changes: [bad, good]), endingAt: 60)
    history.append(ProcessInterval(duration: 10, changes: [good]), endingAt: 70)
    let fine = history.report(seconds: 10, endingAt: 60)
    #expect(fine.rows == [good])
    #expect(fine.excludedInvalidIO)
    #expect(!history.report(seconds: 10, endingAt: 70).excludedInvalidIO)

    let data = try JSONEncoder().encode(history.records(since: 0))
    let saved = try JSONDecoder().decode([ProcessMinute].self, from: data)
    var restored = ProcessHistory()
    restored.restore(saved, at: 70)
    let full = restored.report(seconds: 70, endingAt: 70)
    #expect(full.excludedInvalidIO)
    #expect(full.rows.count == 1)
    #expect(full.rows.first?.write == 4096)
    #expect(!restored.report(seconds: 10, endingAt: 70).excludedInvalidIO)
}

@Test func archivedIncidentCannotBlameAnImpossibleProcessRate() {
    let invalid = ProcessHit(id: 42, name: "Worker", ranking: .write, value: Double(wrapped) / 20)
    #expect(!invalid.hasValidAmount)
    #expect(!invalid.isRelevant(to: Rates(read: 0, write: 65 * MB)))
    #expect(ProcessHit(id: 42, name: "Worker", ranking: .activity, value: 120 * GB).hasValidAmount)
}
