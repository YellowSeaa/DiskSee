import DiskCore
import SwiftUI

struct ThroughputCard: View {
    @Bindable var monitor: Monitor
    @State private var hover: Double?

    private var seconds: Double {
        let collected = (monitor.series.last?.time ?? 0) - (monitor.series.first?.time ?? 0)
        // Expand the axis as data arrives. Never draw synthetic activity before launch.
        let step = collected < 60 ? 10.0 : collected < 300 ? 60.0 : 120.0
        return min(Double(monitor.range.rawValue), max(step, ceil(collected / step) * step))
    }
    private var recent: ArraySlice<Sample> {
        let start = (monitor.series.last?.time ?? 0) - seconds
        let startIndex = monitor.series.lastIndex { $0.time < start } ?? 0
        return monitor.series[startIndex...]
    }

    private var selection: Sample? {
        guard let hover, let now = recent.last?.time else { return nil }
        let point = now - seconds * (1 - hover)
        guard let earliest = recent.first?.time, point >= earliest - 0.5 else { return nil }
        return recent.min { abs($0.time - point) < abs($1.time - point) }
    }

    var body: some View {
        let selected = selection
        let current = selected ?? monitor.update.sample
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                speed("读取", symbol: "arrow.down", tint: Palette.read, bytes: current?.disk?.read)
                Rectangle().fill(Palette.stroke).frame(width: 1, height: 42)
                speed("写入", symbol: "arrow.up", tint: Palette.write, bytes: current?.disk?.write)
                    .padding(.leading, 20)
            }
            .frame(height: 57)
            .padding(.bottom, 10)
            TrafficChart(points: recent, seconds: seconds, selected: selected, hover: $hover)
                .frame(height: 100)
            Spacer(minLength: 10)
            HStack {
                Segments(values: RangeChoice.allCases, selection: $monitor.range, width: 52) { $0.label }
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: "waveform.path").font(.system(size: 12, weight: .semibold))
                    Text(current?.disk.map { "\(Int($0.operations.rounded())) 次/秒" } ?? "— 次/秒")
                        .numeric(size: 11.5)
                }
                .foregroundStyle(Palette.muted)
                .help("所有已统计磁盘每秒完成的读写操作次数")
            }
        }
        .padding(.horizontal, 17)
        .padding(.vertical, 15)
        .frame(height: 225)
        .tile()
        .onChange(of: monitor.range) { hover = nil }
    }

    private func speed(_ label: String, symbol: String, tint: Color, bytes: Double?) -> some View {
        let quantity = Quantity(bytes, rate: true)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 18, height: 18)
                    .background(tint.opacity(0.12), in: Circle())
                Text(label).font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(tint)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(quantity.number).numeric(size: 31, weight: .semibold)
                Text(quantity.unit).numeric(size: 13).foregroundStyle(Palette.muted)
            }
            .lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct TrafficChart: View {
    let points: ArraySlice<Sample>
    let seconds: Double
    let selected: Sample?
    @Binding var hover: Double?
    var archived = false

    private var ceiling: Double {
        let peak = points.reduce(0.0) { max($0, $1.disk?.read ?? 0, $1.disk?.write ?? 0) }
        let magnitude = pow(10.0, floor(log10(max(1_000, peak))))
        let scale = [1.0, 2, 5, 10].first { $0 * magnitude >= peak } ?? 10
        return magnitude * scale
    }

    private func axisLabel(_ bytes: Double) -> String {
        if bytes >= GB { return "\(Int(bytes / GB)) GB/s" }
        if bytes >= MB { return "\(Int(bytes / MB)) MB/s" }
        return "\(Int(bytes / 1000)) KB/s"
    }

    private func ago(_ seconds: Double) -> String {
        switch seconds {
        case ..<1: "现在"
        case ..<60: "\(Int(seconds)) 秒前"
        case ..<3600:
            seconds.truncatingRemainder(dividingBy: 60) == 0
                ? "\(Int(seconds / 60)) 分钟前"
                : "\(Int(seconds / 60)) 分 \(Int(seconds) % 60) 秒前"
        default: "1 小时前"
        }
    }

    var body: some View {
        let maxValue = ceiling
        let now = points.last?.time ?? 0
        VStack(spacing: 5) {
            ZStack(alignment: .topTrailing) {
                Canvas { context, size in
                    let height = size.height - 19
                    let width = size.width - 8
                    let base = size.height - 4
                    let x: (Double) -> CGFloat = { width + 4 - (now - $0) * width / seconds }
                    let y: (Double) -> CGFloat = { base - height * $0 / maxValue }
                    for fraction in [0.0, 0.5, 1] {
                        let lineY = base - height * fraction
                        var path = Path()
                        path.move(to: CGPoint(x: 0, y: lineY))
                        path.addLine(to: CGPoint(x: size.width, y: lineY))
                        context.stroke(path, with: .color(Color.primary.opacity(0.115)),
                                       style: .init(lineWidth: 0.7, dash: fraction == 0 ? [] : [3, 3]))
                    }
                    for read in [true, false] {
                        let color = read ? Palette.readLine : Palette.writeLine
                        var line = Path()
                        var start: CGPoint?
                        var previous: CGPoint?
                        var previousTime = 0.0
                        func drawSegment() {
                            guard let start, let previous else { return }
                            var fill = line
                            fill.addLine(to: .init(x: previous.x, y: base))
                            fill.addLine(to: .init(x: start.x, y: base))
                            fill.closeSubpath()
                            context.fill(fill, with: .linearGradient(
                                .init(colors: [color.opacity(0.24), color.opacity(0.015)]),
                                startPoint: .zero, endPoint: .init(x: 0, y: base)))
                            context.stroke(line, with: .color(color),
                                           style: .init(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                        }
                        for sample in points {
                            guard let rates = sample.disk else { continue }
                            let point = CGPoint(x: x(sample.time), y: y(read ? rates.read : rates.write))
                            if let last = previous, sample.time - previousTime <= sample.duration + 0.5 {
                                let mid = (last.x + point.x) / 2
                                line.addCurve(to: point, control1: .init(x: mid, y: last.y),
                                              control2: .init(x: mid, y: point.y))
                            } else {
                                drawSegment()
                                start = point
                                line = Path()
                                line.move(to: point)
                            }
                            previousTime = sample.time
                            previous = point
                        }
                        drawSegment()
                        if let sample = selected ?? points.last, let rates = sample.disk {
                            let px = x(sample.time), py = y(read ? rates.read : rates.write)
                            if selected != nil && read {
                                var tick = Path()
                                tick.move(to: CGPoint(x: px, y: 0))
                                tick.addLine(to: CGPoint(x: px, y: base))
                                context.stroke(tick, with: .color(Palette.muted.opacity(0.55)), lineWidth: 1)
                            }
                            let marker = Path(ellipseIn: .init(x: px - 3, y: py - 3, width: 6, height: 6))
                            context.fill(marker, with: .color(color))
                            context.stroke(marker, with: .color(Palette.card), lineWidth: 1)
                        }
                    }
                }
                .clipped()
                if points.count < 2 {
                    Text("正在收集读写数据…").font(.system(size: 11.5))
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Palette.card)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Text(axisLabel(maxValue)).numeric(size: 10)
                    .padding(.trailing, 1)
            }
            HStack {
                Text(ago(seconds))
                Spacer()
                if let selected {
                    let calculated = Date(timeIntervalSinceNow: selected.time - now)
                    Text(calculated.formatted(.dateTime.hour().minute().second()))
                        .foregroundStyle(Palette.accent)
                } else {
                    Text(ago(seconds / 2))
                }
                Spacer()
                Text(archived ? "触发时" : "现在")
            }.numeric(size: 10)
        }
        .foregroundStyle(Palette.muted)
        .contentShape(Rectangle())
        .overlay {
            GeometryReader { proxy in
                Color.clear.contentShape(Rectangle()).onContinuousHover { phase in
                    guard !archived else { return }
                    switch phase {
                    case .active(let location):
                        hover = min(1, max(0, (location.x - 4) / max(1, proxy.size.width - 8)))
                    case .ended: hover = nil
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("最近\(ago(seconds).dropLast())的读取和写入趋势")
    }
}
