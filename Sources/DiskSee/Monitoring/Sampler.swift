import Foundation
import DiskCore

actor Sampler {
    private var meter = RateMeter()
    private var detector = Detector()
    private var tracker = ProcessTracker()
    private var capacity: Capacity?
    private var capacityTime = -Double.infinity
    private var wallOffset: Double?
    func rankings() -> (rows: [Ranking: [ProcessHit]], span: Double) {
        let rows = [Ranking.write: tracker.top(.write), .read: tracker.top(.read),
                    .memory: tracker.top(.memory), .growth: tracker.top(.growth, over: 300)]
        return (rows, tracker.span(over: 300))
    }

    func tick(rules: Rules, dashboard: Bool, reset: Bool) -> Update {
        let input = SystemProbe.read()
        let now = input.time
        // Keep monotonic durations for all speed/alert calculations. Anchor the
        // timeline once per uninterrupted session so sleep is a gap on the chart.
        let offset = Date().timeIntervalSince1970 - now
        if reset || abs(offset - (wallOffset ?? offset)) > 2 { meter = RateMeter() }
        let sample = meter.measure(input)
        if sample == nil {
            wallOffset = offset
            detector.reset()
            tracker = ProcessTracker()
            capacityTime = -.infinity
        }
        if now - capacityTime >= (dashboard ? 10 : 60) {
            capacity = SystemProbe.capacity()
            capacityTime = now
        }
        let detection = sample.map { detector.add($0, rules: rules) } ?? Detection()
        // Collect evidence in the background without computing invisible rankings.
        // Shorten the checkpoint interval when the disk or swap is busy.
        let disk = sample?.disk
        let busy = (disk?.write ?? 0) + (disk?.read ?? 0) >= 8 * MB ||
            (disk?.operations ?? 0) >= 1_000 || (sample?.swapOut ?? 0) > 0
        let interval = dashboard ? 1.9 : busy ? 5.9 : 9.9
        var result: (rows: [Ranking: [ProcessHit]], span: Double)?
        var changes: ProcessInterval?
        if now - (tracker.lastTime ?? -.infinity) >= interval || !detection.started.isEmpty {
            changes = tracker.update(at: now)
            if dashboard { result = rankings() }
        }
        let incidents = detection.started.map {
            let context = detector.context(for: $0)
            return Incident(finding: $0, process: tracker.evidence(for: $0, context: context),
                            pressure: input.memory.pressure, swapUsed: sample?.swapUsed, context: context)
        }
        let time = now + (wallOffset ?? offset)
        let chartSample = sample.map {
            Sample(time: time, duration: $0.duration, disk: $0.disk, swapOut: $0.swapOut,
                   swapUsed: $0.swapUsed, pressure: $0.pressure)
        }
        return Update(sample: chartSample, capacity: capacity,
                      detection: detection, incidents: incidents, processes: result?.rows,
                      growthSpan: result?.span ?? 0, wallTime: time, processInterval: changes)
    }
}
