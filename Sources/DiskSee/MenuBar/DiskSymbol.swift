import AppKit

extension DiskSymbol {
    /// Draw in the same 20 × 22 point box for every layout. The transparent
    /// details reveal the actual menu bar, including on translucent backgrounds.
    @MainActor
    func paint(ink: NSColor, badge: Bool, dark: Bool) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        ink.set()
        switch self {
        case .drive: drive(in: context)
        case .platter: platter(in: context)
        case .stack: stack()
        }
        if badge {
            context.setBlendMode(.clear)
            context.fillEllipse(in: CGRect(x: 12, y: 12.5, width: 8.5, height: 8.5))
            context.setBlendMode(.normal)
            let dot = dark ? NSColor(srgbRed: 1, green: 0.63, blue: 0.27, alpha: 1)
                           : NSColor(srgbRed: 0.86, green: 0.27, blue: 0.05, alpha: 1)
            dot.setFill()
            context.fillEllipse(in: CGRect(x: 13.5, y: 14, width: 5.5, height: 5.5))
        }
    }

    @MainActor
    private func drive(in context: CGContext) {
        let top = NSBezierPath()
        top.move(to: .init(x: 1.6, y: 8.5))
        top.line(to: .init(x: 4.1, y: 16.0))
        top.curve(to: .init(x: 6.2, y: 17.5), controlPoint1: .init(x: 4.45, y: 17.1),
                  controlPoint2: .init(x: 5.1, y: 17.5))
        top.line(to: .init(x: 13.8, y: 17.5))
        top.curve(to: .init(x: 15.9, y: 16.0), controlPoint1: .init(x: 14.9, y: 17.5),
                  controlPoint2: .init(x: 15.55, y: 17.1))
        top.line(to: .init(x: 18.4, y: 8.5))
        top.lineWidth = 1.55
        top.lineCapStyle = .round
        top.stroke()
        NSBezierPath(roundedRect: .init(x: 0.8, y: 3.5, width: 18.4, height: 7),
                     xRadius: 2.55, yRadius: 2.55).fill()
        context.setBlendMode(.clear)
        NSBezierPath(roundedRect: .init(x: 3.7, y: 6.25, width: 6.2, height: 1.5),
                     xRadius: 0.75, yRadius: 0.75).fill()
        context.fillEllipse(in: .init(x: 13.6, y: 5.85, width: 2.3, height: 2.3))
    }

    @MainActor
    private func platter(in context: CGContext) {
        context.fillEllipse(in: .init(x: 1.5, y: 2.5, width: 17, height: 17))
        context.setBlendMode(.clear)
        context.fillEllipse(in: .init(x: 7.7, y: 8.7, width: 4.6, height: 4.6))
        let groove = NSBezierPath()
        groove.appendArc(withCenter: .init(x: 10, y: 11), radius: 5.85, startAngle: 100, endAngle: 173)
        groove.lineWidth = 1.4
        groove.lineCapStyle = .round
        groove.stroke()
        let arm = NSBezierPath()
        arm.move(to: .init(x: 12.4, y: 8.6))
        arm.line(to: .init(x: 16.4, y: 2.7))
        arm.line(to: .init(x: 18.4, y: 4.8))
        arm.close()
        arm.lineWidth = 2.5
        arm.lineJoinStyle = .round
        arm.stroke()
        arm.fill()
        context.setBlendMode(.normal)
        arm.fill()
        context.fillEllipse(in: .init(x: 15, y: 2.3, width: 3.7, height: 3.7))
    }

    @MainActor
    private func stack() {
        let shell = NSBezierPath()
        shell.appendOval(in: .init(x: 2.5, y: 13.0, width: 15, height: 6))
        for y: CGFloat in [16, 11] {
            shell.move(to: .init(x: 2.5, y: y))
            shell.line(to: .init(x: 2.5, y: y - 5))
            shell.curve(to: .init(x: 17.5, y: y - 5),
                        controlPoint1: .init(x: 2.5, y: y - 9),
                        controlPoint2: .init(x: 17.5, y: y - 9))
            shell.line(to: .init(x: 17.5, y: y))
        }
        shell.lineWidth = 1.65
        shell.lineJoinStyle = .round
        shell.stroke()
    }
}
