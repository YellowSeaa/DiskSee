import AppKit

/// Keep the native button for input and accessibility. Replacing only its
/// text layer avoids triggering a menu bar layout on every speed change.
@MainActor
final class StatusReadout: NSView {
    private var read = "—"
    private var write = "—"
    private var compact = false
    private var badge = false
    private let inkLayer = CALayer()
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(item: NSStatusItem, read: String, write: String, compact: Bool, badge: Bool) {
        guard let button = item.button else { return }
        if superview == nil {
            frame = button.bounds
            autoresizingMask = [.width, .height]
            wantsLayer = true
            layer?.addSublayer(inkLayer)
            button.addSubview(self)
        }
        let length: CGFloat = (compact ? 29 : 50) + (badge ? 8 : 0)
        if item.length != length { item.length = length }
        self.read = read
        self.write = write
        self.compact = compact
        self.badge = badge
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
        guard let window else { return }
        let size = StatusImage.size(compact: compact, badge: badge)
        let scale = window.backingScaleFactor
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale),
                pixelsHigh: Int(size.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: scale, y: scale)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            StatusImage.paint(read: read, write: write, compact: compact, badge: badge, ink: .labelColor)
        }
        NSGraphicsContext.restoreGraphicsState()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        inkLayer.bounds = CGRect(origin: .zero, size: size)
        inkLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        inkLayer.contentsScale = scale
        inkLayer.contents = bitmap.cgImage
        CATransaction.commit()
    }
}

enum StatusImage {
    static func size(compact: Bool, badge: Bool) -> NSSize {
        NSSize(width: (compact ? 19 : 42) + (badge ? 8 : 0), height: 22)
    }

    #if DEBUG
    static func draw(read: String, write: String, compact: Bool, badge: Bool) -> NSImage {
        let size = size(compact: compact, badge: badge)
        return NSImage(size: size, flipped: false) { _ in
            paint(read: read, write: write, compact: compact, badge: badge, ink: .black)
            return true
        }
    }
    #endif

    static func paint(read: String, write: String, compact: Bool, badge: Bool, ink: NSColor) {
        let bounds = size(compact: compact, badge: badge)
        ink.set()
        if compact {
            let disk = NSBezierPath(roundedRect: NSRect(x: 1, y: 4.5, width: 17, height: 13),
                                    xRadius: 3.5, yRadius: 3.5)
            disk.lineWidth = 1.6
            disk.stroke()
            let wave = NSBezierPath()
            wave.move(to: CGPoint(x: 3.5, y: 10.5))
            for (x, y) in [(6.0,10.5),(8,14),(10.5,8),(12.5,11.5),(15.5,11.5)] {
                wave.line(to: CGPoint(x: x, y: y))
            }
            wave.lineCapStyle = .round
            wave.lineJoinStyle = .round
            wave.lineWidth = 1.5
            wave.stroke()
        } else {
            let font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .semibold)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
            for (index, label) in [read, write].enumerated() {
                let center: CGFloat = index == 0 ? 16.2 : 5.8
                let d: CGFloat = index == 0 ? -1 : 1
                let path = NSBezierPath()
                path.lineWidth = 1.35
                path.lineJoinStyle = .round
                path.lineCapStyle = .round
                path.move(to: CGPoint(x: 4, y: center - 3.4 * d))
                path.line(to: CGPoint(x: 4, y: center + 3.4 * d))
                path.move(to: CGPoint(x: 1.2, y: center + 0.6 * d))
                path.line(to: CGPoint(x: 4, y: center + 3.4 * d))
                path.line(to: CGPoint(x: 6.8, y: center + 0.6 * d))
                path.stroke()
                let text = label as NSString
                let size = text.size(withAttributes: attrs)
                text.draw(at: CGPoint(x: 10, y: (center - size.height / 2).rounded()), withAttributes: attrs)
            }
        }
        if badge {
            let dot = NSBezierPath(ovalIn: NSRect(x: bounds.width - 7.5, y: 8, width: 6, height: 6))
            dot.fill()
        }
    }
}
