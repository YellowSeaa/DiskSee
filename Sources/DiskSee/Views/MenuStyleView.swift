import SwiftUI
import DiskCore

/// Use a fixed sample for the choice grid. Only the live preview observes
/// the next reading, so eight sample thumbnails don't refresh every tick.
extension MenuDisplay {
    static func example(_ style: MenuStyle, badge: Bool = false) -> Self {
        let samples = style.layout == .activity ? exampleHistory[...] : []
        return Self(style: style, rates: Rates(read: 8.3 * MB, write: 126_000),
                    capacity: Capacity(total: 100, available: 32), samples: samples, badge: badge)
    }

    private static let exampleHistory: [Sample] = {
        let read = [2, 3, 1, 4, 7, 5, 2, 3, 6, 8, 5, 1, 2, 4, 3]
        let write = [1, 1, 3, 5, 2, 1, 3, 1, 2, 3, 1, 4, 7, 3, 2]
        return read.indices.map { i in
            Sample(time: Double(i * 2), duration: 2,
                   disk: Rates(read: Double(read[i]), write: Double(write[i])))
        }
    }()
}

struct MenuThumbnail: View {
    let display: MenuDisplay
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var scale

    var body: some View {
        if let image = display.image(scale: scale, dark: scheme == .dark) {
            Image(decorative: image, scale: scale)
                .interpolation(.none)
                .frame(width: display.size.width, height: display.size.height)
                .accessibilityHidden(true)
        }
    }
}

struct MenuStyleView: View {
    @Bindable var monitor: Monitor
    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible())]

    var body: some View {
        ScrollView {
            VStack(spacing: 11) {
                LiveMenuSample(monitor: monitor)
                VStack(spacing: 8) {
                    HStack {
                        Text("布局示例").font(.system(size: 12.5, weight: .semibold))
                        Spacer()
                        Text("点选即生效").font(.system(size: 11)).foregroundStyle(Palette.muted)
                    }
                    .padding(.horizontal, 4)
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(MenuLayout.allCases, id: \.self) { layout in
                            let style = monitor.preferences.menu
                            let selected = style.layout == layout
                            StyleChoice(title: layout.title, selected: selected) {
                                monitor.preferences.menu.layout = layout
                            } content: {
                                MenuThumbnail(display: .example(style.withLayout(layout)))
                            }
                            .help(layout.hint)
                        }
                    }
                }
                VStack(spacing: 12) {
                    HStack(spacing: 6) {
                        Text("图标").font(.system(size: 12.5, weight: .medium))
                        Spacer(minLength: 6)
                        ForEach(DiskSymbol.allCases, id: \.self) { symbol in
                            StyleChoice(title: symbol.title, selected: monitor.preferences.menu.symbol == symbol,
                                        horizontal: true) {
                                monitor.preferences.menu.symbol = symbol
                            } content: {
                                MenuThumbnail(display: .example(MenuStyle(layout: .icon, symbol: symbol)))
                            }
                        }
                    }
                    Divider()
                    HStack(spacing: 8) {
                        Text("标记").font(.system(size: 12.5, weight: .medium))
                        Segments(values: RateLabels.allCases, selection: $monitor.preferences.menu.labels,
                                 width: 55, height: 27) {
                            $0 == .chinese ? "读 / 写" : "R / W"
                        }
                        Spacer()
                        Toggle("双色读写", isOn: $monitor.preferences.menu.colored)
                            .font(.system(size: 12)).toggleStyle(.switch).controlSize(.small)
                            .help("读取用蓝色，写入用橙色，速度数字保持系统单色。")
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 14).tile()
            }
            .padding(.bottom, 4)
        }
        .scrollIndicators(.hidden)
    }
}

private struct LiveMenuSample: View {
    let monitor: Monitor

    var body: some View {
        let display = monitor.menuDisplay
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                StatusDot(color: Palette.success)
                Text("实时预览").foregroundStyle(Palette.muted)
                Spacer()
                Button("恢复默认") { monitor.preferences.menu = MenuStyle() }
                    .buttonStyle(.link)
                    .disabled(monitor.preferences.menu == MenuStyle())
            }
            .font(.system(size: 11.5, weight: .medium))
            .frame(height: 25)
            .overlay { MenuThumbnail(display: display).allowsHitTesting(false) }
            Text(display.style.layout.hint)
                .font(.system(size: 11.5)).lineSpacing(1)
                .foregroundStyle(Palette.muted)
                .frame(maxWidth: .infinity, minHeight: 31, alignment: .topLeading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .tile()
    }
}

private struct StyleChoice<Content: View>: View {
    let title: String
    let selected: Bool
    var horizontal = false
    let action: () -> Void
    @ViewBuilder let content: () -> Content
    @State private var hovering = false

    var body: some View {
        let color = selected ? Palette.accent : Palette.muted
        let shape = RoundedRectangle(cornerRadius: horizontal ? 9 : 13, style: .continuous)
        Button(action: action) {
            Group {
                if horizontal {
                    HStack(spacing: 5) {
                        content()
                        Text(title)
                    }
                    .frame(width: 81, height: 32)
                } else {
                    VStack(spacing: 6) {
                        content()
                        HStack(spacing: 4) {
                            if selected {
                                Image(systemName: "checkmark.circle.fill").font(.system(size: 11.5))
                            }
                            Text(title)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 61)
                }
            }
            .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
            .foregroundStyle(color)
            .background(shape.fill(horizontal ? Palette.surface : Palette.card))
            .overlay(shape.fill(Palette.accent.opacity(selected ? 0.065 : hovering ? 0.04 : 0)))
            .overlay(shape.strokeBorder(selected ? Palette.accent : hovering ? color.opacity(0.42) : Palette.stroke,
                                        lineWidth: selected ? 1.5 : 0.65))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .onHover { hovering = $0 }
    }
}
