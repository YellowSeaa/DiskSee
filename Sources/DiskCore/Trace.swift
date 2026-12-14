import Foundation

/// A time-weighted chart saved only when an alert starts. At most 60 bins
/// per incident, even if the panel has been open for hours.
public struct Trace: Codable, Sendable {
    private struct Bin: Codable, Sendable {
        let read: Double
        let write: Double
    }

    public let seconds: Double
    private let bins: [Bin?]

    public init?(samples: some BidirectionalCollection<Sample>, seconds: Double) {
        guard let last = samples.last, seconds > 0 else { return nil }
        let width = seconds / 60
        var read = Array(repeating: 0.0, count: 60)
        var write = read
        var duration = read
        let start = last.time - seconds

        for sample in samples.reversed() {
            if sample.time <= start { break }
            guard let rates = sample.disk else { continue }
            let left = max(0, sample.time - sample.duration - start)
            let right = min(seconds, sample.time - start)
            let firstBin = Int(left / width)
            let end = min(60, Int(ceil(right / width)))
            guard firstBin < end else { continue }
            for i in firstBin..<end {
                let overlap = min(right, Double(i + 1) * width) - max(left, Double(i) * width)
                guard overlap > 0 else { continue }
                read[i] += rates.read * overlap
                write[i] += rates.write * overlap
                duration[i] += overlap
            }
        }
        guard duration.contains(where: { $0 > 0 }) else { return nil }
        self.seconds = seconds
        bins = duration.indices.map { i in
            guard duration[i] > 0 else { return nil }
            return Bin(read: (read[i] / duration[i]).rounded(), write: (write[i] / duration[i]).rounded())
        }
    }

    public var samples: [Sample] {
        let width = seconds / Double(bins.count)
        return bins.enumerated().map { i, bin in
            Sample(time: Double(i + 1) * width, duration: width,
                   disk: bin.map { Rates(read: $0.read, write: $0.write) })
        }
    }
}
