import SwiftUI
import DiskCore

enum Palette {
    static let read = adaptive(0x007DAB, 0x59CCFF)
    static let readLine = adaptive(0x079DCD, 0x44C8FF)
    static let write = adaptive(0xC15417, 0xFFA876)
    static let writeLine = adaptive(0xF27F39, 0xFF975B)
    static let success = adaptive(0x087C58, 0x5BD6A6)
    static let accent = adaptive(0x0478B2, 0x65CBFF)
    static let surface = adaptive(0xF0F3F7, 0x1E2126)
    static let selected = adaptive(0xFFFFFF, 0x50565F)
    static let card = adaptive(0xFFFFFF, 0x2A2E35)
    static let muted = adaptive(0x616D7A, 0xADB6C1)
    static let stroke = Color.primary.opacity(0.075)

    private static func adaptive(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }
}

extension View {
    func tile(_ radius: CGFloat = 16) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background {
            shape.fill(Palette.card)
                .shadow(color: .black.opacity(0.035), radius: 3, y: 1.5)
        }
        .overlay(shape.strokeBorder(Palette.stroke, lineWidth: 0.7).allowsHitTesting(false))
    }

    func numeric(size: CGFloat = 12, weight: Font.Weight = .medium) -> some View {
        font(.system(size: size, weight: weight, design: .rounded)).monospacedDigit()
    }
}

struct IconButton: View {
    let symbol: String
    let title: String
    var selected = false
    var badge = false
    var size: CGFloat = 14
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(selected ? Palette.accent : hovering ? Color.primary : Palette.muted)
                .frame(width: 27, height: 27)
                .background((selected ? Palette.accent : Color.primary)
                    .opacity(selected ? 0.11 : (hovering ? 0.075 : 0)),
                            in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
                .overlay(alignment: .topTrailing) {
                    if badge {
                        Circle().fill(Palette.writeLine).frame(width: 7, height: 7)
                            .overlay(Circle().stroke(Palette.surface, lineWidth: 1.3))
                            .padding(3)
                    }
                }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(title)
        .help(title)
    }
}

struct Segments<Value: Hashable>: View {
    let values: [Value]
    @Binding var selection: Value
    var width: CGFloat
    var height: CGFloat = 25
    let label: (Value) -> String

    var body: some View {
        HStack(spacing: 0) {
            ForEach(values, id: \.self) { value in
                let isOn = value == selection
                Button {
                    selection = value
                } label: {
                    Text(label(value))
                        .font(.system(size: 11, weight: isOn ? .semibold : .medium))
                        .foregroundStyle(isOn ? Color.primary : Palette.muted)
                        .frame(width: width, height: height - 4)
                        .background {
                            if isOn {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Palette.selected)
                                    .shadow(color: .black.opacity(0.10), radius: 1.5, y: 0.6)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .accessibilityAddTraits(isOn ? [.isSelected] : [])
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct StatusDot: View {
    let color: Color
    var body: some View {
        Circle().fill(color).frame(width: 6, height: 6)
    }
}

extension Pressure {
    var color: Color {
        switch self {
        case .normal: Palette.success
        case .warning: Palette.write
        case .critical: .red
        case .unknown: Palette.muted
        }
    }
}
