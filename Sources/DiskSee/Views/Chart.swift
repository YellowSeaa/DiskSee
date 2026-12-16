import DiskCore
import SwiftUI

struct ThroughputCard: View {
    @Bindable var monitor: Monitor
    @State private var selected: Sample?

    private func inspect(_ fraction: Double?) {
        guard let fraction else { selected = nil; return }
        let window = monitor.chart
        let time = window.end - (1 - fraction) * window.seconds
        guard let sample = monitor.series.nearest(to: time), sample.time > window.end - window.seconds else {
            selected = nil
            return
        }
        if sample.time != selected?.time { selected = sample }
    }

    var body: some View {
        let current = selected ?? monitor.chart.latest
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                speed("读取", symbol: "arrow.down", tint: Palette.read, bytes: current?.disk?.read)
                Rectangle().fill(Palette.stroke).frame(width: 1, height: 42)
                speed("写入", symbol: "arrow.up", tint: Palette.write, bytes: current?.disk?.write)
                    .padding(.leading, 20)
            }
            .frame(height: 57)
            .padding(.bottom, 10)
            TrafficChart(window: monitor.chart, requested: Double(monitor.range.rawValue), selected: selected,
                         time: selected.map { monitor.chartDate.addingTimeInterval($0.time - monitor.chart.end) },
                         markers: monitor.markers, inspect: inspect, openIncident: { monitor.showIncident($0) })
                .frame(height: 100)
            Spacer(minLength: 10)
            HStack {
                Segments(values: monitor.preferences.shortcuts, selection: $monitor.range, width: 63) { $0.label }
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
        .onChange(of: monitor.range) { selected = nil }
        .onChange(of: monitor.chart.end) { _, now in
            if let old = selected?.time, old > now || now - old >= monitor.chart.seconds { selected = nil }
        }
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

/// Only overlay layers change when the pointer moves. The curves have a separate
/// identity and are redrawn once per sample, not on every pointer event.
struct TrafficChart: View {
    let window: ActivityWindow
    var requested: Double?
    var selected: Sample?
    var time: Date?
    var archived = false
    var markers: [ChartMarker] = []
    var inspect: ((Double?) -> Void)?
    var openIncident: ((UUID) -> Void)?

    private var ceiling: Double {
        let peak = max(1_000, window.peaks?.read ?? 0, window.peaks?.write ?? 0)
        let magnitude = pow(10.0, floor(log10(peak)))
        let scale = [1.0, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10].first { $0 * magnitude >= peak } ?? 10
        return magnitude * scale
    }

    private func axisLabel(_ bytes: Double) -> String {
        let unit = bytes >= GB ? "GB" : bytes >= MB ? "MB" : "KB"
        let value = bytes / (bytes >= GB ? GB : bytes >= MB ? MB : 1000)
        return String(format: value == value.rounded() ? "%.0f" : "%.1f", value) + " " + unit + "/s"
    }

    private func ago(_ seconds: Double) -> String {
        switch seconds {
        case ..<1: "现在"
        case ..<60: "\(Int(seconds)) 秒前"
        case ..<3600:
            seconds.truncatingRemainder(dividingBy: 60) == 0
                ? "\(Int(seconds / 60)) 分钟前"
                : "\(Int(seconds / 60)) 分 \(Int(seconds) % 60) 秒前"
        default:
            Int(seconds) % 3600 == 0
                ? "\(Int(seconds / 3600)) 小时前"
                : "\(Int(seconds / 3600)) 小时 \(Int(seconds) / 60 % 60) 分前"
        }
    }

    var body: some View {
        let maxValue = ceiling
        VStack(spacing: 4) {
            ZStack(alignment: .topTrailing) {
                TrafficLines(window: window, ceiling: maxValue).equatable()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(archived ? "触发前" : "最近")\(ago(window.seconds).dropLast())的读写趋势")
                Text(axisLabel(maxValue)).numeric(size: 10)
                    .padding(.trailing, 1).accessibilityHidden(true)
                if window.read.count < 2 {
                    Text(window.latest?.disk == nil && window.latest != nil ? "暂无磁盘读写数据" : "正在收集读写数据…")
                        .font(.system(size: 11.5)).padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Palette.card)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                GeometryReader { proxy in
                    let width = max(1, proxy.size.width - 10)
                    let base = proxy.size.height - 5
                    if let point = selected ?? window.latest, let disk = point.disk {
                        let x = 5 + width * (1 - (window.end - point.time) / window.seconds)
                        if selected != nil {
                            Rectangle().fill(Palette.muted.opacity(0.46))
                                .frame(width: 1, height: base - 8)
                                .position(x: x, y: (base + 8) / 2)
                        }
                        dot(Palette.readLine, x: x, y: base - (base - 15) * disk.read / maxValue)
                        dot(Palette.writeLine, x: x, y: base - (base - 15) * disk.write / maxValue)
                    }
                    if let inspect {
                        Color.clear.contentShape(Rectangle())
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let position):
                                    inspect(min(1, max(0, (position.x - 5) / width)))
                                case .ended: inspect(nil)
                                }
                            }
                    }
                    ForEach(markers) { mark in
                        marker(mark, x: 5 + width * mark.fraction, base: base)
                    }
                }
            }
            ZStack {
                HStack {
                    Text(ago(window.seconds))
                    Spacer()
                    Text(archived ? "触发时" : "现在")
                }
                if let time {
                    Text(time.formatted(.dateTime.hour().minute().second()))
                        .foregroundStyle(Palette.accent)
                        .padding(.horizontal, 6)
                        .background(Palette.accent.opacity(0.09), in: Capsule())
                } else if let requested, window.observed > 0, window.observed < requested - 3 {
                    Text("已记录 " + observedTime(window.observed))
                        .lineLimit(1)
                        .help("只统计有采样数据的时间。曲线会随记录增长而展开。")
                } else {
                    Text(ago(window.seconds / 2))
                }
            }.numeric(size: 10.5)
        }
        .foregroundStyle(Palette.muted)
    }

    private func dot(_ color: Color, x: CGFloat, y: CGFloat) -> some View {
        Circle().fill(color)
            .frame(width: selected == nil ? 6 : 8, height: selected == nil ? 6 : 8)
            .overlay(Circle().stroke(Palette.card, lineWidth: 1.2))
            .position(x: x, y: y)
    }

    private func marker(_ mark: ChartMarker, x: CGFloat, base: CGFloat) -> some View {
        let tint = mark.metric == .read ? Palette.read : Palette.write
        return ZStack {
            Path { line in
                line.move(to: CGPoint(x: x, y: 24))
                line.addLine(to: CGPoint(x: x, y: base))
            }
            .stroke(tint.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
            .allowsHitTesting(false)
            Button {
                openIncident?(mark.id)
            } label: {
                Image(systemName: "diamond.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(tint)
                    .background(Circle().fill(Palette.card).frame(width: 12, height: 12))
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(mark.label)
            .accessibilityLabel(mark.label)
            .position(x: x, y: 18)
        }
    }
}

private struct TrafficLines: View, Equatable {
    let window: ActivityWindow
    let ceiling: Double

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.window === rhs.window && lhs.ceiling == rhs.ceiling
    }

    var body: some View {
        Canvas { context, size in
            let base = size.height - 5
            let height = base - 15
            let width = size.width - 10
            for fraction in [0.0, 0.5, 1] {
                let lineY = base - height * fraction
                var path = Path()
                path.move(to: CGPoint(x: 0, y: lineY))
                path.addLine(to: CGPoint(x: size.width, y: lineY))
                context.stroke(path, with: .color(Color.primary.opacity(0.115)),
                               style: .init(lineWidth: 0.7, dash: fraction == 0 ? [] : [3, 3]))
            }
            func plot(_ values: [ActivityWindow.Point], color: Color) {
                var line = Path()
                var start: CGPoint?
                var previous: CGPoint?
                func drawSegment() {
                    guard let start, let previous else { return }
                    var fill = line
                    fill.addLine(to: .init(x: previous.x, y: base))
                    fill.addLine(to: .init(x: start.x, y: base))
                    fill.closeSubpath()
                    context.fill(fill, with: .linearGradient(
                        .init(colors: [color.opacity(0.26), color.opacity(0.015)]),
                        startPoint: .init(x: 0, y: 15), endPoint: .init(x: 0, y: base)))
                    context.stroke(line, with: .color(color),
                                   style: .init(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                }
                for item in values {
                    let point = CGPoint(x: 5 + width * (1 - (window.end - item.time) / window.seconds),
                                        y: base - height * item.value / ceiling)
                    if let last = previous, !item.startsSegment {
                        if point.x - last.x < 2 {
                            line.addLine(to: point)
                        } else {
                            let mid = (last.x + point.x) / 2
                            line.addCurve(to: point, control1: .init(x: mid, y: last.y),
                                          control2: .init(x: mid, y: point.y))
                        }
                    } else {
                        drawSegment()
                        start = point
                        line = Path()
                        line.move(to: point)
                    }
                    previous = point
                }
                drawSegment()
            }
            plot(window.read, color: Palette.readLine)
            plot(window.write, color: Palette.writeLine)
        }
        .clipped()
    }
}

private extension ChartMarker {
    var label: String {
        count > 1 ? "附近有 \(count) 条提醒，查看最近的「\(finding.title)」" : "查看「\(finding.title)」记录"
    }
}
