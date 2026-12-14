import Foundation
import DiskCore

actor Sampler {
    private var meter = RateMeter()
    private var detector = Detector()
    private var tracker = ProcessTracker()
    private var capacity: Capacity?
    private var capacityTime = -Double.infinity
    func rankings() -> (rows: [Ranking: [ProcessHit]], span: Double) {
        let rows = [Ranking.write: tracker.top(.write), .read: tracker.top(.read),
                    .memory: tracker.top(.memory), .growth: tracker.top(.growth, over: 300)]
        return (rows, tracker.span(over: 300))
    }

    func tick(rules: Rules, dashboard: Bool, reset: Bool) -> Update {
        if reset { meter = RateMeter() }
        let input = SystemProbe.read()
        let now = input.time
        let sample = meter.measure(input)
        if sample == nil {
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
        if now - (tracker.lastTime ?? -.infinity) >= interval || !detection.started.isEmpty {
            tracker.update(at: now)
            if dashboard { result = rankings() }
        }
        let incidents = detection.started.map {
            let context = detector.context(for: $0)
            return Incident(finding: $0, process: tracker.evidence(for: $0, context: context),
                            pressure: input.memory.pressure, swapUsed: sample?.swapUsed, context: context)
        }
        return Update(sample: sample, capacity: capacity,
                      detection: detection, incidents: incidents, processes: result?.rows,
                      growthSpan: result?.span ?? 0)
    }
}
