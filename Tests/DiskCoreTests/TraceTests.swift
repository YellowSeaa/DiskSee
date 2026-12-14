import Foundation
import Testing
@testable import DiskCore

@Test func tracePreservesGapsAndWeightsByTime() throws {
    let samples = [
        Sample(time: 400, duration: 4, disk: Rates(read: 90, write: 0)),
        Sample(time: 401, duration: 1, disk: Rates(read: 0, write: 60)),
        Sample(time: 405, duration: 4, disk: Rates(read: 50, write: 30)),
        Sample(time: 410, duration: 5, disk: nil)
    ]
    let trace = try #require(Trace(samples: samples, seconds: 300))
    let saved = try JSONEncoder().encode(trace)
    let loaded = try JSONDecoder().decode(Trace.self, from: saved)
    let rows = loaded.samples
    #expect(rows.count == 60)
    #expect(rows[0].disk == nil)
    #expect(rows[57].disk?.read == 90)
    #expect(rows[58].disk?.read == 40)
    #expect(rows[58].disk?.write == 36)
    #expect(rows[59].disk == nil)
    #expect(Trace(samples: [], seconds: 60) == nil)
}

@Test func traceIgnoresOldDataAndSplitsAcrossBuckets() throws {
    let samples = [
        Sample(time: 2, duration: 2, disk: Rates(read: 10000, write: 10000)),
        Sample(time: 64, duration: 2, disk: Rates(read: 20, write: 40))
    ]
    let trace = try #require(Trace(samples: samples, seconds: 60))
    #expect(trace.samples[0].disk == nil)
    #expect(trace.samples[58].disk?.read == 20)
    #expect(trace.samples[59].disk?.write == 40)
}
