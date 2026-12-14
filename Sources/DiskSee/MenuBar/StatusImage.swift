import AppKit
import CoreText

/// Keep the native status button for input and accessibility. Only a style
/// change can affect its width. Numbers and the alert dot never move its neighbors.
@MainActor
final class StatusReadout: NSView {
    private var display: MenuDisplay?
    private let inkLayer = CALayer()
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(item: NSStatusItem, display: MenuDisplay) {
        guard self.display != display, let button = item.button else { return }
        if superview == nil {
            frame = button.bounds
            autoresizingMask = [.width, .height]
            wantsLayer = true
            layer?.addSublayer(inkLayer)
            button.addSubview(self)
        }
        let length = display.size.width + 10
        if item.length != length { item.length = length }
        self.display = display
        refresh()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refresh()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refresh()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        refresh()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        inkLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.commit()
    }

    private func refresh() {
        guard let window, let display else { return }
        let scale = window.backingScaleFactor
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        guard let image = display.image(scale: scale, dark: dark) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        inkLayer.bounds = CGRect(origin: .zero, size: display.size)
        inkLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        inkLayer.contentsScale = scale
        inkLayer.contents = image
        CATransaction.commit()
    }
}

extension MenuDisplay {
    var size: CGSize {
        let width: CGFloat = switch style.layout {
        case .stacked: 66
        case .inline: 134
        case .read, .write: 74
        case .combined: 82
        case .activity: 82
        case .capacity: 90
        case .icon: 20
        }
        return CGSize(width: width, height: 22)
    }

    /// The popover previews and menu bar share one rendering path, including
    /// font metrics, appearance, alignment and the alert indicator.
    @MainActor
    func image(scale: CGFloat, dark: Bool) -> CGImage? {
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale),
                pixelsHigh: Int(size.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: scale, y: scale)
        let painter = MenuPainter(dark: dark, color: style.colored, scale: scale, context: context.cgContext)
        painter.draw(self)
        return bitmap.cgImage
    }
}

@MainActor
private struct MenuPainter {
    let ink: NSColor
    let blue: NSColor
    let orange: NSColor
    let dark: Bool
    let scale: CGFloat
    let context: CGContext

    init(dark: Bool, color: Bool, scale: CGFloat, context: CGContext) {
        self.dark = dark
        self.scale = scale
        self.context = context
        let ink = NSColor(white: dark ? 1 : 0, alpha: 0.95)
        self.ink = ink
        self.blue = !color ? ink : dark ? NSColor(srgbRed: 0.36, green: 0.84, blue: 1, alpha: 1)
                                      : NSColor(srgbRed: 0, green: 0.37, blue: 0.62, alpha: 1)
        self.orange = !color ? ink : dark ? NSColor(srgbRed: 1, green: 0.68, blue: 0.38, alpha: 1)
                                        : NSColor(srgbRed: 0.66, green: 0.23, blue: 0.01, alpha: 1)
    }

    func draw(_ display: MenuDisplay) {
        let style = display.style
        style.symbol.paint(ink: ink, badge: display.badge, dark: dark)
        let labels = style.labels
        switch display.value {
        case .pair(let read, let write):
            if style.layout == .stacked {
                row(label: labels.read, speed: read, x: 24, y: 16.5, compact: true, tint: blue)
                row(label: labels.write, speed: write, x: 24, y: 5.5, compact: true, tint: orange)
            } else {
                row(label: labels.read, speed: read, x: 24, y: 11, compact: false, tint: blue)
                ink.withAlphaComponent(0.28).setFill()
                context.fill(.init(x: 77, y: 5, width: 1, height: 12))
                row(label: labels.write, speed: write, x: 83, y: 11, compact: false, tint: orange)
            }
        case .single(let rate):
            if style.layout == .combined {
                text("I/O", x: 24, y: 11, size: 11, tint: ink, weight: .bold)
                text(rate, x: 45, y: 11, size: 12, tint: ink)
            } else {
                let reading = style.layout == .read
                row(label: reading ? labels.read : labels.write, speed: rate, x: 24, y: 11,
                    compact: false, tint: reading ? blue : orange)
            }
        case .history(let columns):
            text(labels.read, x: 24, y: 16.5, size: 9.5, tint: blue)
            text(labels.write, x: 24, y: 5.5, size: 9.5, tint: orange)
            for (i, column) in columns.enumerated() {
                let x = 36 + CGFloat(i * 3)
                bar(x: x, bottom: 12.5, height: column.read, color: blue)
                bar(x: x, bottom: 1.5, height: column.write, color: orange)
            }
            if columns.isEmpty { text("—", x: 51, y: 11, size: 11, tint: ink) }
        case .used(let percent):
            let track = CGRect(x: 25, y: 8.5, width: 23, height: 5)
            ink.withAlphaComponent(0.23).setFill()
            NSBezierPath(roundedRect: track, xRadius: 2.5, yRadius: 2.5).fill()
            if let percent, percent > 0 {
                ink.setFill()
                let fill = CGRect(x: track.minX, y: track.minY,
                                  width: track.width * CGFloat(percent) / 100, height: track.height)
                NSBezierPath(roundedRect: fill, xRadius: 2.5, yRadius: 2.5).fill()
            }
            text(percent.map { "\($0)%" } ?? "—", x: 53, y: 11, size: 11.5, tint: ink)
        case .icon:
            break
        }
    }

    private func row(label: String, speed: String, x: CGFloat, y: CGFloat, compact: Bool, tint: NSColor) {
        text(label, x: x, y: y, size: compact ? 9.5 : 11.5, tint: tint, weight: .bold)
        text(speed, x: x + (compact ? 12 : 14), y: y, size: compact ? 10 : 12, tint: ink)
    }

    private func text(_ string: String, x: CGFloat, y: CGFloat, size: CGFloat,
                      tint: NSColor, weight: NSFont.Weight = .semibold) {
        let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        let text = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: tint])
        let line = CTLineCreateWithAttributedString(text)
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: x, y: ((y - bounds.midY) * scale).rounded() / scale)
        CTLineDraw(line, context)
    }

    private func bar(x: CGFloat, bottom: CGFloat, height: Int, color: NSColor) {
        (height > 0 ? color : ink.withAlphaComponent(0.23)).setFill()
        let rect = CGRect(x: x, y: bottom, width: 2, height: CGFloat(max(1, height)))
        NSBezierPath(roundedRect: rect, xRadius: 0.8, yRadius: 0.8).fill()
    }
}
