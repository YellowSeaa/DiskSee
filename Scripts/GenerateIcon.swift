import AppKit

// Use deterministic solid bands for the two gradients. Dithered gradients
// add noise at every pixel, making a tiny icon expensive to store as PNG.
func paint(_ path: NSBezierPath, colors: [NSColor], angle: CGFloat, in context: CGContext) {
    context.saveGState()
    defer { context.restoreGState() }
    path.addClip()
    let box = path.bounds
    let width = abs(box.width * cos(angle)) + abs(box.height * sin(angle))
    let height = hypot(box.width, box.height)
    context.translateBy(x: box.midX, y: box.midY)
    context.rotate(by: angle)
    context.setShouldAntialias(false)
    let steps = Int(ceil(width))
    for i in 0..<steps {
        let offset = CGFloat(i) / CGFloat(steps) * CGFloat(colors.count - 1)
        let index = Int(offset)
        let color = colors[index].blended(withFraction: offset - CGFloat(index), of: colors[index+1])!
        context.setFillColor(color.cgColor)
        context.fill(CGRect(x: CGFloat(i) - width / 2, y: -height / 2, width: 1, height: height))
    }
}

// Draw at each native icon size so the tiny menu-panel mark stays legible.
func makeIcon(_ pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                  isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    defer { NSGraphicsContext.restoreGraphicsState() }
    let context = NSGraphicsContext.current!.cgContext
    context.scaleBy(x: CGFloat(pixels)/1024, y: CGFloat(pixels)/1024)
    let square = NSBezierPath(roundedRect: NSRect(x: 96, y: 96, width: 832, height: 832),
                              xRadius: 192, yRadius: 192)
    context.saveGState()
    context.setShadow(offset: .init(width: 0, height: -18), blur: 27,
                      color: NSColor.black.withAlphaComponent(0.26).cgColor)
    NSColor.systemBlue.setFill()
    square.fill()
    context.restoreGState()
    paint(square, colors: [NSColor(srgbRed: 0.08, green: 0.84, blue: 0.82, alpha: 1),
                        NSColor(srgbRed: 0.01, green: 0.55, blue: 0.91, alpha: 1),
                        NSColor(srgbRed: 0.10, green: 0.28, blue: 0.79, alpha: 1)], angle: -65 * .pi / 180, in: context)
    context.saveGState()
    square.addClip()
    NSColor.white.withAlphaComponent(0.19).setStroke()
    square.lineWidth = 18
    square.stroke()
    context.restoreGState()

    let casePath = NSBezierPath(roundedRect: .init(x: 210, y: 258, width: 604, height: 506),
                                xRadius: 118, yRadius: 118)
    context.saveGState()
    context.setShadow(offset: .init(width: 0, height: -12), blur: 23,
                      color: NSColor(srgbRed: 0.01, green: 0.17, blue: 0.45, alpha: 0.36).cgColor)
    NSColor.white.setFill()
    casePath.fill()
    context.restoreGState()
    paint(casePath, colors: [NSColor(srgbRed: 0.82, green: 0.94, blue: 1, alpha: 1), .white],
          angle: .pi / 2, in: context)
    let wave = NSBezierPath()
    wave.move(to: CGPoint(x: 287, y: 507))
    for (x,y) in [(378,507),(451,646),(549,393),(620,535),(729,535)] {
        wave.line(to: CGPoint(x: x, y: y))
    }
    wave.lineCapStyle = .round
    wave.lineJoinStyle = .round
    wave.lineWidth = 51
    NSColor(srgbRed: 0.015, green: 0.47, blue: 0.85, alpha: 1).setStroke()
    wave.stroke()
    NSColor(srgbRed: 0.02, green: 0.73, blue: 0.65, alpha: 1).setFill()
    NSBezierPath(roundedRect: .init(x: 644, y: 326, width: 89, height: 34), xRadius: 17, yRadius: 17).fill()
    return bitmap.representation(using: .png, properties: [:])!
}

let directory = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16, 32, 128, 256, 512] {
    for scale in [1,2] {
        let name = "icon_\(size)x\(size)" + (scale == 1 ? "" : "@2x") + ".png"
        try makeIcon(size * scale).write(to: directory.appendingPathComponent(name))
    }
}
