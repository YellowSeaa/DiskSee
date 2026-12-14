import AppKit

enum StatusImage {
    static func draw(read: String, write: String, compact: Bool, badge: Bool) -> NSImage {
        let width: CGFloat = compact ? 19 : 42
        let image = NSImage(size: NSSize(width: width + (badge ? 9 : 0), height: 22), flipped: false) { bounds in
            NSColor.black.set()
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
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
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
            return true
        }
        image.isTemplate = true
        return image
    }
}
