import Testing
import Darwin
@testable import DiskCore

@Test func reusedPIDDoesNotInheritIO() {
    let first = ProcessValues(start: 20, read: 200, write: 900, memory: 0)
    let last = ProcessValues(start: 21, read: 800, write: 1000, memory: 99)
    #expect(last.value(.read, since: first, elapsed: 1) == 0)
    #expect(last.value(.write, since: first, elapsed: 1) == 0)
    #expect(last.value(.growth, since: first, elapsed: 1) == 0)
    #expect(last.value(.memory, since: first, elapsed: 1) == 99)
}

@Test func processRanksUseDeltas() {
    let first = ProcessValues(start: 12, read: 10, write: 100, memory: 500)
    let last = ProcessValues(start: 12, read: 16, write: 180, memory: 700)
    #expect(last.value(.read, since: first, elapsed: 2) == 3)
    #expect(last.value(.write, since: first, elapsed: 2) == 40)
    #expect(last.value(.growth, since: first, elapsed: 2) == 200)
    #expect(last.value(.activity, since: first, elapsed: 2) == 43)
}

@Test func liveMacSampling() async throws {
    var meter = RateMeter()
    let first = SystemProbe.read()
    #expect(!first.disks.isEmpty)
    #expect(first.memory.used != nil)
    #expect(first.memory.outBytes != nil)
    #expect(SystemProbe.capacity() != nil)
    _ = meter.measure(first)
    var tracker = ProcessTracker()
    tracker.update(at: first.time)
    try await Task.sleep(for: .milliseconds(750))
    let second = SystemProbe.read()
    let sample = meter.measure(second)
    let speed = try #require(sample?.disk)
    #expect(speed.read >= 0 && speed.write >= 0)
    tracker.update(at: second.time)
    let results = tracker.top(.memory)
    #expect(!results.isEmpty)
    #expect(results.allSatisfy { !$0.name.isEmpty && $0.value > 0 })
    #expect(results.map(\.value) == results.map(\.value).sorted(by: >))
}

@Test func newProcessCountsOnlyItsOwnIO() {
    let process = ProcessValues(start: 9_020, read: 500, write: 300, memory: 800)
    #expect(process.value(.read, since: nil, elapsed: 5, windowStart: 9_000) == 100)
    #expect(process.value(.write, since: nil, elapsed: 5, windowStart: 9_000) == 60)
    #expect(process.value(.read, since: nil, elapsed: 5, windowStart: 9_050) == 0)
    #expect(process.value(.growth, since: nil, elapsed: 5, windowStart: 9_000) == 0)
}

@Test func unrelatedProcessesAreNotNamed() {
    let low = ProcessHit(id: 1, name: "Fixture", ranking: .activity, value: 900_000)
    let high = ProcessHit(id: 2, name: "Fixture", ranking: .write, value: 15 * MB)
    let rates = Rates(read: 60 * MB, write: 90 * MB)
    #expect(!low.isRelevant(to: rates))
    #expect(!high.isRelevant(to: nil))
    #expect(high.isRelevant(to: rates))
}

@Test func growthOfRecentlyLaunchedProcessUsesItsFirstFootprint() {
    var tracker = ProcessTracker()
    let pid: pid_t = 2_000_001
    func add(time: UInt64, start: UInt64, memoryMB: Double) {
        let value = ProcessValues(start: start, read: 0, write: 0, memory: UInt64(memoryMB * MB))
        tracker.append(ProcessSnapshot(time: Double(time), absoluteTime: time, entries: [pid: value]))
    }
    add(time: 100, start: 50, memoryMB: 2)
    add(time: 150, start: 142, memoryMB: 300)
    #expect(tracker.top(.growth, over: 300).isEmpty)
    add(time: 178, start: 142, memoryMB: 322)
    #expect(tracker.top(.growth, over: 300).first?.value == 22 * MB)
    #expect(tracker.top(.growth, over: 300, count: 0).isEmpty)
    add(time: 200, start: 142, memoryMB: 274)
    #expect(tracker.top(.growth, over: 300).isEmpty)
}
