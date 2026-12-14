import Foundation
import DiskCore

actor Sampler {
    private var meter = RateMeter()
    private var detector = Detector()
    private var tracker = ProcessTracker()
    private var capacity: Capacity?
    private var capacityTime = -Double.infinity
    private var processes = [Ranking: [ProcessHit]]()

    func tick(rules: Rules, visible: Bool, reset: Bool) -> Update {
        if reset { meter = RateMeter() }
        let input = SystemProbe.read()
        let now = input.time
        let sample = meter.measure(input)
        if sample == nil {
            detector.reset()
            tracker = ProcessTracker()
            processes = [:]
            capacityTime = -.infinity
        }
        if now - capacityTime >= (visible ? 10 : 60) {
            capacity = SystemProbe.capacity()
            capacityTime = now
        }
        let detection = sample.map { detector.add($0, rules: rules) } ?? Detection()
        if now - (tracker.lastTime ?? -.infinity) >= (visible ? 1.9 : 5.9) || !detection.started.isEmpty {
            tracker.update(at: now)
            for ranking in [Ranking.write, .read, .memory] {
                processes[ranking] = tracker.top(ranking)
            }
        }
        let incidents = detection.started.map {
            let context = detector.context(for: $0)
            return Incident(finding: $0, process: tracker.evidence(for: $0, context: context),
                            pressure: input.memory.pressure, swapUsed: sample?.swapUsed, context: context)
        }
        return Update(sample: sample, capacity: capacity,
                      detection: detection, incidents: incidents, processes: processes)
    }
}
