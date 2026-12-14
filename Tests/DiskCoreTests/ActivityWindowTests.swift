import Testing
@testable import DiskCore

private func point(_ time: Double, duration: Double = 1, read: Double = 1, write: Double = 2) -> Sample {
    Sample(time: time, duration: duration, disk: Rates(read: read, write: write, operations: 8))
}

@Test func rangeTotalsCountOnlyObservedPortions() throws {
    var history = SampleHistory()
    history.append(point(12, duration: 2, read: 100))
    history.append(point(14, duration: 2, read: 10))
    history.append(point(15, read: 7))
    let window = history.window(seconds: 4)
    #expect(window.observed == 4)
    #expect(window.totals?.read == 127)
    #expect(window.totals?.write == 8)
    #expect(window.peaks?.read == 100)
    #expect(window.totals?.operations == 32)
    #expect(history.nearest(to: 13.8)?.time == 14)
    #expect(history.nearest(to: 12.1)?.time == 12)
    #expect(history.nearest(to: 7) == nil)
    #expect(history.nearest(to: 16) == nil)
}

@Test func longChartPreservesSeparatePeaksAndEndpoints() {
    var history = SampleHistory()
    for t in 1...3600 {
        history.append(point(Double(t), read: t == 1205 ? 800 : 1, write: t == 1207 ? 700 : 2))
    }
    let window = history.window(seconds: 3600)
    #expect(window.read.count <= 304)
    #expect(window.write.count <= 304)
    #expect(window.read.contains { $0.value == 800 && $0.time == 1205 })
    #expect(window.write.contains { $0.value == 700 && $0.time == 1207 })
    #expect(window.read.first?.time == 1)
    #expect(window.write.last?.time == 3600)
    #expect(window.totals?.read == 4399)
    #expect(window.peaks?.write == 700)
    #expect(history.nearest(to: 1206)?.disk?.read == 1)
    #expect(history.nearest(to: 1206)?.disk?.write == 2)
}

@Test func gapsBreakLinesAndDoNotAddVolume() {
    let samples = [point(1), point(2), Sample(time: 3, duration: 1, disk: nil), point(4), point(9)]
    let window = ActivityWindow(samples: samples[...], seconds: 10, columns: 1)
    #expect(window.read.filter(\.startsSegment).map(\.time) == [1, 4, 9])
    #expect(window.observed == 4)
    #expect(window.totals?.read == 4)
    #expect(ActivityWindow().totals == nil)
}

@Test func historyIsBoundedAndSearchableAfterCompaction() {
    var history = SampleHistory()
    for i in 1...30_000 { history.append(point(Double(i))) }
    #expect(history.samples.count == 3600)
    #expect(history.samples.startIndex < 512)
    #expect(history.nearest(to: 29_876)?.time == 29876)
    #expect(history.window(seconds: 60).totals?.read == 60)
    #expect(history.window(seconds: 60).read.count <= 61)
    #expect(Trace(samples: history.samples, seconds: 60)?.samples.last?.disk?.read == 1)
    history.reset()
    #expect(history.samples.isEmpty)
    #expect(history.nearest(to: 30000) == nil)
}

@Test func peakExpiresWithTheLastContributingInterval() {
    var history = SampleHistory()
    history.append(point(2, duration: 2, read: GB))
    history.append(point(4, duration: 2, read: 8))
    let window = history.window(seconds: 2)
    #expect(window.peaks?.read == 8)
    #expect(window.totals?.read == 16)
}
