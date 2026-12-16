import Foundation

/// A slice advances its lower bound without moving the entire history every tick.
/// Occasionally release the unused prefix so the backing allocation stays bounded.
public struct SampleHistory: Sendable {
    private let retention: Double
    public private(set) var samples = ArraySlice<Sample>()

    public init(retention: Double = 3600) { self.retention = max(1, retention) }

    public mutating func append(_ sample: Sample) {
        if let last = samples.last, last.time >= sample.time { reset() }
        samples.append(sample)
        prune(at: sample.time)
    }

    public mutating func prune(at time: Double) {
        if let last = samples.last, last.time > time + 1 { reset() }
        while let first = samples.first, first.time <= time - retention {
            samples.removeFirst()
        }
        if samples.startIndex >= max(512, samples.count / 10) { samples = Array(samples)[...] }
    }

    public mutating func reset() { samples = [] }

    public func records(since time: Double) -> [Sample] {
        Array(samples[lowerBound(time.nextUp)...])
    }

    public func nearest(to time: Double) -> Sample? {
        guard let first = samples.first, let last = samples.last,
              time >= first.time - first.duration, time <= last.time else { return nil }
        let next = lowerBound(time)
        guard next > samples.startIndex else { return first }
        let before = samples[next - 1], after = samples[next]
        if time > before.time && time < after.time - after.duration - 0.001 { return nil }
        return time - before.time < after.time - time ? before : after
    }

    public func window(seconds: Double) -> ActivityWindow {
        guard let last = samples.last else { return ActivityWindow() }
        return ActivityWindow(samples: samples[lowerBound(last.time - seconds)...], seconds: seconds)
    }

    private func lowerBound(_ time: Double) -> Int {
        var lo = samples.startIndex
        var hi = samples.endIndex
        while lo < hi {
            let mid = lo + (hi - lo) / 2
            if samples[mid].time < time { lo = mid + 1 }
            else { hi = mid }
        }
        return lo
    }
}

/// Statistics use every sample. Only the paths sent to the screen are simplified.
public final class ActivityWindow: Sendable {
    public struct Point: Sendable {
        public let time: Double
        public let value: Double
        public let startsSegment: Bool
    }

    public let end: Double
    public let seconds: Double
    public let totals: Rates?
    public let peaks: Rates?
    public let read: [Point]
    public let write: [Point]
    public let observed: Double
    public let latest: Sample?

    public init(samples: ArraySlice<Sample> = [], seconds: Double = 60, columns: Int = 150) {
        let now = samples.last?.time ?? 0
        end = now
        latest = samples.last
        self.seconds = max(1, seconds)
        let start = now - self.seconds
        var totals = Rates(read: 0, write: 0)
        var peaks = totals
        var observed = 0.0
        let width = self.seconds / Double(max(1, columns))
        var reads = Plot(), writes = Plot()
        var previous: Double?
        let simplify = samples.count > columns
        for item in samples {
            guard item.time > start else { continue }
            guard let disk = item.disk else {
                reads.endSegment()
                writes.endSegment()
                previous = nil
                continue
            }
            if let previous, item.time - item.duration > previous + 0.001 {
                reads.endSegment()
                writes.endSegment()
            }
            previous = item.time
            let dt = max(0, min(item.duration, item.time - start))
            observed += dt
            totals.read += disk.read * dt
            totals.write += disk.write * dt
            totals.operations += disk.operations * dt
            peaks.read = max(peaks.read, disk.read)
            peaks.write = max(peaks.write, disk.write)
            peaks.operations = max(peaks.operations, disk.operations)
            let bin = simplify ? Int((item.time - start) / width) : nil
            reads.append(time: item.time, value: disk.read, bin: bin)
            writes.append(time: item.time, value: disk.write, bin: bin)
        }
        reads.endSegment()
        writes.endSegment()
        read = reads.points
        write = writes.points
        self.observed = observed
        self.totals = observed > 0 ? totals : nil
        self.peaks = observed > 0 ? peaks : nil
    }

    private struct Plot {
        var points = [Point]()
        var bin: Int?
        var low: Point?
        var high: Point?
        var last: Point?

        mutating func append(time: Double, value: Double, bin: Int?) {
            let point = Point(time: time, value: value, startsSegment: last == nil)
            if bin == nil || last == nil {
                points.append(point)
            } else if self.bin != bin {
                flush()
            }
            if bin != nil {
                if value < (low?.value ?? .infinity) { low = point }
                if value > (high?.value ?? -.infinity) { high = point }
            }
            self.bin = bin
            last = point
        }

        // Keep the extrema in their actual time order, including short spikes.
        mutating func flush() {
            guard let low, let high else { return }
            let (first, second) = low.time < high.time ? (low, high) : (high, low)
            if points.last?.time != first.time { points.append(first) }
            if first.time != second.time { points.append(second) }
            self.low = nil
            self.high = nil
        }

        mutating func endSegment() {
            flush()
            if let last, points.last?.time != last.time { points.append(last) }
            last = nil
            bin = nil
        }
    }
}
