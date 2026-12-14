import Testing
@testable import DiskCore

@Test func hotPlugDoesNotCountHistoricalIO() throws {
    var meter = RateMeter()
    let first = DiskCounters(read: 0, write: 20, operations: 10)
    let last = DiskCounters(read: 120, write: 220, operations: 30)
    let new = DiskCounters(read: 900_000_000_000, write: 900_000_000_000, operations: 599_999)
    #expect(meter.measure(Reading(time: 0, disks: [1: first], memory: .init())) == nil)
    let sample = meter.measure(Reading(time: 2, disks: [1: last, 2: new], memory: .init()))
    let result = try #require(sample)
    #expect(result.disk?.read == 60)
    #expect(result.disk?.write == 100)
    #expect(result.disk?.operations == 10)
}

@Test func noSpikesOnResetOrWake() {
    var meter = RateMeter()
    let counts = DiskCounters(read: 200, write: 200, operations: 15)
    let reset = DiskCounters(read: 0, write: 180, operations: 6)
    _ = meter.measure(Reading(time: 0, disks: [1: counts], memory: .init(outBytes: 100)))
    let invalid = meter.measure(Reading(time: 2, disks: [1: reset], memory: .init(outBytes: 0)))
    #expect(invalid?.disk == nil)
    #expect(invalid?.swapOut == nil)
    let slept = meter.measure(Reading(time: 30, disks: [1: counts], memory: .init(outBytes: 1000)))
    #expect(slept == nil)
    let resumed = meter.measure(Reading(time: 31, disks: [1: counts], memory: .init(outBytes: 2000)))
    #expect(resumed?.swapOut == 1000)
    #expect(resumed?.disk?.write == 0)
}

@Test func missingCountersDoNotMasqueradeAsZero() {
    var meter = RateMeter()
    _ = meter.measure(Reading(time: 1, disks: [:], memory: .init()))
    let unavailable = meter.measure(Reading(time: 3, disks: [:], memory: .init(used: 90)))
    #expect(unavailable?.disk == nil)
    #expect(unavailable?.swapUsed == 90)
    #expect(unavailable?.swapOut == nil)
}

@Test func multipleDrivesRemainIndependent() {
    var meter = RateMeter()
    let base = DiskCounters(read: 0, write: 0, operations: 0)
    let one = DiskCounters(read: 100, write: 120, operations: 20)
    let two = DiskCounters(read: 300, write: 80, operations: 20)
    _ = meter.measure(Reading(time: 0, disks: [1: base, 2: base], memory: .init()))
    let combined = meter.measure(Reading(time: 2, disks: [1: one, 2: two], memory: .init()))
    #expect(combined?.disk == Rates(read: 200, write: 100, operations: 20))
    let remaining = meter.measure(Reading(time: 4, disks: [1: one], memory: .init()))
    #expect(remaining?.disk == Rates(read: 0, write: 0, operations: 0))
}
