import Foundation
import Testing
@testable import DiskCore

private func process(_ pid: Int32, start: UInt64 = 1, read: Double, write: Double) -> ProcessUsage {
    ProcessUsage(id: .init(pid: pid, start: start), name: "Worker", read: read, write: write)
}

private func window(_ changes: [ProcessUsage], duration: Double = 10) -> ProcessInterval {
    ProcessInterval(duration: duration, changes: changes)
}

@Test func allActiveProcessesContributeWithoutLifetimeCounters() throws {
    var before = [Int32: ProcessValues]()
    var after = before
    for i: Int32 in 1...8 {
        // The large base also catches accidental floating point subtraction.
        before[i] = ProcessValues(start: 100, read: UInt64.max - 10, write: 10_000, memory: 800)
        after[i] = ProcessValues(start: 100, read: UInt64.max - 9, write: 10_000 + UInt64(i), memory: 50)
    }
    before[9] = ProcessValues(start: 100, read: 1, write: 1, memory: 0)
    after[9] = ProcessValues(start: 100, read: 1, write: 1, memory: 999)
    after[10] = ProcessValues(start: 80, read: 9_999, write: 9_999, memory: 0)
    let old = ProcessSnapshot(time: 10, absoluteTime: 1000, entries: before)
    let new = ProcessSnapshot(time: 18, absoluteTime: 1800, entries: after)
    var lookups = 0
    let interval = try #require(new.changes(since: old) { _ in lookups += 1; return "Worker" })
    #expect(lookups == 8)
    #expect(interval.duration == 8)
    #expect(interval.changes.count == 8)
    #expect(interval.changes.reduce(0) { $0 + $1.read } == 8)
    #expect(interval.changes.reduce(0) { $0 + $1.write } == 36)
}

@Test func processDeltasHandleReuseResetAndMissingScans() throws {
    let first = ProcessSnapshot(time: 10, absoluteTime: 1000, entries: [
        1: ProcessValues(start: 220, read: 900, write: 200, memory: 0),
        2: ProcessValues(start: 200, read: 700, write: 600, memory: 0)
    ])
    let second = ProcessSnapshot(time: 20, absoluteTime: 2000, entries: [
        1: ProcessValues(start: 220, read: 1, write: 270, memory: 0),
        2: ProcessValues(start: 1500, read: 80, write: 10, memory: 0),
        3: ProcessValues(start: 1600, read: 20, write: 0, memory: 100)
    ])
    let changes = try #require(second.changes(since: first) { _ in "Worker" })
    #expect(changes.changes.contains(process(1, start: 220, read: 0, write: 70)))
    #expect(changes.changes.contains(process(2, start: 1500, read: 80, write: 10)))
    #expect(changes.changes.contains(process(3, start: 1600, read: 20, write: 0)))
    let missing = ProcessSnapshot(time: 24, absoluteTime: 2500, entries: [:])
    let later = ProcessSnapshot(time: 3600, absoluteTime: 5000, entries: second.entries)
    #expect(missing.changes(since: second, name: { _ in "" }) == nil)
    #expect(later.changes(since: second, name: { _ in "" }) == nil)
    #expect(first.changes(since: second, name: { _ in "" }) == nil)
}

@Test func exitedProcessesStaySeparateFromReusedPIDs() {
    let old = process(23, start: 10, read: 700, write: 80)
    let new = process(23, start: 20, read: 3, write: 100)
    var history = ProcessHistory()
    history.append(window([old]), endingAt: 15)
    history.append(window([]), endingAt: 25)
    history.append(window([new]), endingAt: 35)
    history.append(window([new]), endingAt: 35) // Duplicate callback
    history.append(window([old]), endingAt: 5)
    history.append(window([]), endingAt: 605) // Sleep or no observation
    let report = history.report(seconds: 86400, endingAt: 605)
    #expect(report.rows.count == 2)
    #expect(report.rows.contains(old))
    #expect(report.rows.contains(new))
    #expect(report.observed == 40)
    #expect(history.report(seconds: 120, endingAt: 600).observed == 5)
    #expect(history.report(seconds: 100, endingAt: 250).rows.isEmpty)
}

@Test func minuteBoundariesPreserveCountsAndClipCustomWindows() throws {
    var history = ProcessHistory()
    history.append(window([process(1, read: 90, write: 30)], duration: 9), endingAt: 63)
    let first = history.report(seconds: 60, endingAt: 60)
    let second = history.report(seconds: 60, endingAt: 120)
    #expect(first.observed == 6)
    #expect(first.rows.first?.read == 60)
    #expect(second.observed == 3)
    #expect(second.rows.first?.read == 30)
    let custom = history.report(seconds: 6, endingAt: 62)
    #expect(custom.rows.first?.write == 20)
    #expect(custom.rows.first?.read == 60)
    #expect(custom.observed == 6)
    #expect(history.report(seconds: 0, endingAt: 59).rows.isEmpty)
}

@Test func dayWindowExpiresExactlyAndRemainsBounded() {
    var history = ProcessHistory()
    var chart = SampleHistory(retention: 86400)
    let entry = process(12, read: 100, write: 40)
    for i in 1...18000 { // 50 hours
        let time = Double(i * 10)
        history.append(window([entry]), endingAt: time)
        chart.append(Sample(time: time, duration: 10, disk: Rates(read: 10, write: 4)))
    }
    let report = history.report(seconds: 180000, endingAt: 180000)
    #expect(report.rows.first?.read == 864_000)
    #expect(report.rows.first?.write == 345_600)
    #expect(report.observed == 86400)
    #expect(history.records(since: 0).count == 1440)
    let graph = chart.window(seconds: 86400)
    #expect(graph.totals?.read == report.rows.first?.read)
    #expect(graph.read.count <= 304)
    #expect(chart.samples.count == 8640)
    #expect(chart.nearest(to: 10000) == nil)
    history.prune(at: 266400)
    chart.prune(at: 266400)
    #expect(history.end == nil)
    #expect(chart.samples.isEmpty)
}

@Test func checkpointWithinAMinuteDoesNotCountPastIntervalsTwice() throws {
    var history = ProcessHistory()
    let period = window([process(123, read: 10, write: 0)])
    history.append(period, endingAt: 10)
    history.seal()
    history.append(period, endingAt: 20)
    history.seal()
    let encoded = try JSONEncoder().encode(history.records(since: 0))
    let minutes = try JSONDecoder().decode([ProcessMinute].self, from: encoded)
    var restored = ProcessHistory()
    restored.restore(minutes, at: 20)
    restored.restore(minutes, at: 20)
    restored.append(period, endingAt: 60)
    let report = restored.report(seconds: 60, endingAt: 60)
    #expect(report.observed == 30)
    #expect(report.rows.first?.read == 30)
    #expect(restored.records(since: 10).count == 2)
}

@Test func shortRollingPeriodExcludesAnExpiredBurstInAMixedMinute() {
    var history = ProcessHistory()
    let row = process(7, read: 500, write: 900)
    history.append(window([row]), endingAt: 10)
    for time in stride(from: 20, through: 80, by: 10) {
        history.append(window([]), endingAt: Double(time))
    }
    #expect(history.report(seconds: 60, endingAt: 80).rows.isEmpty)
    #expect(history.report(seconds: 60, endingAt: 80).observed == 60)
    #expect(history.report(seconds: 80, endingAt: 80).rows.first == row)
}
