import Testing
@testable import DiskCore

private struct Timeline {
    var detector = Detector()
    var rules = Rules()
    var time = 0.0

    @discardableResult
    mutating func run(_ seconds: Int, step: Int = 2, read: Double = 0, write: Double = 0,
                      ops: Double = 0, out: Double? = nil, used: Double? = nil) -> [Finding] {
        var events = [Finding]()
        for _ in 0..<(seconds / step) {
            time += Double(step)
            let sample = Sample(time: time, duration: Double(step),
                                disk: Rates(read: read, write: write, operations: ops),
                                swapOut: out, swapUsed: used)
            events += detector.add(sample, rules: rules).started
        }
        return events
    }
}

@Test func independentReadsAndWritesWithoutSwap() {
    var t = Timeline()
    let first = t.run(20, read: 180 * MB)
    #expect(first == [Finding(.read, .sustained, 180 * MB)])
    let second = t.run(20, write: 60 * MB)
    #expect(second == [Finding(.write, .sustained, 60 * MB)])
    let third = t.run(20, ops: 4_000)
    #expect(third == [Finding(.operations, .sustained, 3_200)])
}

@Test func isolatedBurstDoesNotCountAsSustained() {
    var t = Timeline()
    t.run(100)
    let burst = t.run(2, read: 2 * GB, write: 800 * MB)
    let quiet = t.run(100)
    #expect(burst.isEmpty && quiet.isEmpty)
}

@Test func highVolumeDetectedEvenWhenIntermittent() {
    var t = Timeline()
    var result = [Finding]()
    for _ in 0..<8 {
        result += t.run(2, write: 250 * MB)
        result += t.run(28)
    }
    #expect(result == [Finding(.write, .amount, 4 * GB)])
}

@Test func relativeElevationUsesEarlierTimeNotSampleCount() {
    var t = Timeline()
    t.run(50, read: MB, write: MB)
    t.run(50, step: 1, read: MB, write: MB)
    let result = t.run(20, step: 1, read: 40 * MB, write: 16 * MB)
    #expect(result.map(\.metric) == [.write, .read] || result.map(\.metric) == [.read, .write])
    #expect(result.allSatisfy { $0.reason == .aboveBaseline && $0.baseline == MB })
}

@Test func steadyLoadDoesNotTriggerRelativeWarning() {
    var t = Timeline()
    let result = t.run(260, write: 13 * MB)
    #expect(result.isEmpty)
}

@Test func existingSwapOccupancyIsNotAnAlert() {
    var t = Timeline()
    let stable = t.run(60, out: 0, used: 9 * GB)
    let growth = t.run(2, out: 0, used: 10 * GB)
    #expect(stable.isEmpty)
    #expect(growth == [Finding(.swap, .growth, GB)])
}

@Test func swapChurnDetectedWithoutGrowth() {
    var t = Timeline()
    let result = t.run(20, out: 10 * MB, used: 6 * GB)
    #expect(result == [Finding(.swap, .sustained, 10 * MB)])
}

@Test func cooldownIsPerMetricAndResetsAfterRecovery() {
    var t = Timeline()
    let initial = t.run(640, ops: 5_000)
    #expect(initial.count == 1)
    t.run(40)
    let repeated = t.run(20, ops: 5_000)
    #expect(repeated.count == 1)
    t.run(40)
    let quiet = t.run(20, read: 200 * MB, ops: 5_000)
    #expect(quiet.map(\.metric) == [.read])
}

@Test func sensitivityAndDisabledMetrics() {
    var t = Timeline()
    t.rules.enabled.remove(.read)
    t.rules.sensitivity = .sensitive
    let result = t.run(20, read: 900 * MB, write: 35 * MB)
    #expect(result == [Finding(.write, .sustained, 35 * MB)])
}

@Test func gapsDoNotStitchEventsTogether() {
    var t = Timeline()
    t.run(14, write: 65 * MB)
    t.time += 300
    let result = t.run(14, write: 65 * MB)
    #expect(result.isEmpty)
}

@Test func oldBurstsExpireFromVolumeWindow() {
    var t = Timeline()
    t.run(2, write: 1.5 * GB)
    t.run(300)
    let result = t.run(2, write: 1.5 * GB)
    #expect(result.isEmpty)
}

@Test func contextMatchesIncidentWindow() {
    var timeline = Timeline()
    timeline.run(8, read: 10 * MB)
    timeline.run(12, read: 40 * MB, write: 25 * MB)
    timeline.run(8, step: 1, read: 1 * MB, write: 5 * MB)
    let context = timeline.detector.context(for: Finding(.operations, .sustained, 5000))
    #expect(context?.read == 24.4 * MB)
    #expect(context?.write == 17 * MB)
}

@Test func longRunningMonitorRearmsAfterRecovery() {
    var timeline = Timeline()
    let initial = timeline.run(3_600, read: 8 * MB, write: 3 * MB, ops: 200, out: 0, used: 7 * GB)
    #expect(initial.isEmpty)

    // An hour of continuous activity must not produce another banner every ten minutes.
    let busy = timeline.run(3_600, read: 170 * MB, write: 85 * MB, ops: 5_000)
    #expect(busy.count == 3)
    #expect(Set(busy.map(\.metric)) == [.read, .write, .operations])

    let recovery = timeline.run(3_600, read: MB, write: MB, ops: 20)
    #expect(recovery.isEmpty)
    let again = timeline.run(20, write: 50 * MB)
    #expect(again.count == 1)
    #expect(again.first?.metric == .write)
    #expect(again.first?.reason == .aboveBaseline)
}

@Test func busySwapDoesNotMaskStorageAlert() {
    var timeline = Timeline()
    let batch = timeline.run(20, read: 165 * MB, write: 90 * MB, ops: 4_000, out: 12 * MB, used: 6 * GB)
    #expect(Set(batch.map(\.metric)) == Set(Metric.allCases))
}

@Test func unavailableDiskDoesNotDisableSwapDetection() {
    var detector = Detector()
    var started = [Finding]()
    for t in 1...20 {
        let point = Sample(time: Double(t), duration: 1, disk: nil, swapOut: 10 * MB)
        started += detector.add(point, rules: Rules()).started
    }
    #expect(started == [Finding(.swap, .sustained, 10 * MB)])
}
