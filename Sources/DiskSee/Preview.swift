#if DEBUG
import AppKit
import SwiftUI
import DiskCore

// Offline fixtures exercise the same native views without creating disk load or sending a notification.
@MainActor
func renderPreviews() {
    let directory = URL(fileURLWithPath: ".build/previews")
    try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let monitor = Monitor()
    monitor.preferences = Preferences()
    monitor.incidents = []
    monitor.unread = false
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 594),
                          styleMask: [.borderless], backing: .buffered, defer: false)
    func capture(_ name: String, _ page: PanelPage = .dashboard, dark: Bool = false) {
        monitor.page = page
        let view = NSHostingView(rootView: Panel(monitor: monitor)
            .environment(\.colorScheme, dark ? .dark : .light)
            .environment(\.locale, Locale(identifier: "zh_CN")))
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 760, pixelsHigh: 1188,
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try! bitmap.representation(using: .png, properties: [:])!
            .write(to: directory.appendingPathComponent("\(name).png"))
    }
    capture("starting")
    monitor.series = (0...60).map { index in
        let x = Double(index)
        func pulse(_ location: Double, _ width: Double) -> Double {
            exp(-pow((x - location) / width, 2))
        }
        let r = 0.9 + 24 * pulse(9, 2) + 12 * pulse(16, 2) + 34 * pulse(23, 5)
            + 19 * pulse(36, 3) + 5 * pulse(44, 2) + 34 * pulse(54, 4) + 12 * pulse(60, 2)
        let w = 0.6 + 13 * pulse(4, 2) + 10 * pulse(18, 4) + 21 * pulse(29, 2)
            + 7 * pulse(37, 4) + 17 * pulse(42, 3) + 10 * pulse(57, 4)
        let rates = Rates(read: r * MB * (1 + 0.17 * sin(x * 2.4)),
                          write: w * MB * (1 + 0.14 * cos(x * 1.5)), operations: 915)
        return Sample(time: x, duration: 1, disk: rates, swapOut: 0, swapUsed: 1.57 * GB, pressure: .normal)
    }
    let processes = [ProcessHit(id: 100001, name: "Photos", ranking: .write, value: 3.2 * MB),
                     ProcessHit(id: 100002, name: "fileproviderd", ranking: .write, value: 1.3 * MB),
                     ProcessHit(id: 100003, name: "Safari", ranking: .write, value: 572_000)]
    monitor.update = Update(sample: monitor.series.last, capacity: Capacity(total: 1_000 * GB, available: 318 * GB),
                            processes: [.write: processes])
    monitor.totalRead = 5.12 * GB
    monitor.totalWrite = 1.43 * GB
    capture("dashboard")
    capture("dashboard-dark", dark: true)
    capture("settings", .settings)
    capture("empty", .history)
    // Keep documentation timestamps stable when regenerating the same examples.
    let date = Calendar(identifier: .gregorian).date(from:
        DateComponents(year: 2026, month: 12, day: 14, hour: 10, minute: 15))!
    let write = Finding(.write, .sustained, 82 * MB)
    monitor.update.detection = Detection(active: [write])
    monitor.incidents = [
        Incident(date: date, finding: write, process: .init(id: 123, name: "backupd", ranking: .write, value: 73 * MB),
                 pressure: .normal, swapUsed: 3 * GB, context: Rates(read: MB, write: 82 * MB)),
        Incident(date: date.addingTimeInterval(-1856), finding: Finding(.swap, .growth, 812 * MB),
                 process: .init(id: 456, name: "Example Helper (Renderer)", ranking: .growth, value: 1.5 * GB),
                 pressure: .warning, swapUsed: 6.5 * GB),
        Incident(date: date.addingTimeInterval(-7300),
                 finding: Finding(.read, .aboveBaseline, 44 * MB, baseline: 1.2 * MB),
                 process: .init(id: 789, name: "mdworker", ranking: .read, value: 25 * MB),
                 pressure: .normal, swapUsed: 2 * GB, context: Rates(read: 44 * MB, write: 2 * MB))
    ]
    let recording = monitor.series.map { item in
        guard item.time > 40 else { return item }
        let wave = sin(item.time * .pi / 5)
        let rates = Rates(read: MB * (1 + wave), write: MB * (82 + wave * 13))
        return Sample(time: item.time, duration: 1, disk: rates)
    }
    monitor.incidents[0].trace = Trace(samples: recording, seconds: 60)
    capture("history", .history)
    capture("history-dark", .history, dark: true)
    monitor.update.detection = Detection()
    monitor.incidents = Array(monitor.incidents.prefix(2))
    monitor.selectedIncident = monitor.incidents.first?.id
    capture("history-expanded", .history, dark: true)
    monitor.update.detection = Detection(active: [write])
    capture("active")
    for compact in [true, false] {
        let image = StatusImage.draw(read: "8.3M", write: "126K", compact: compact, badge: false)
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 240, pixelsHigh: 88,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = NSSize(width: 60, height: 22)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor.white.setFill()
        NSRect(origin: .zero, size: bitmap.size).fill()
        image.draw(at: NSPoint(x: 5, y: 0), from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        try! bitmap.representation(using: .png, properties: [:])!
            .write(to: directory.appendingPathComponent(compact ? "compact.png" : "rates.png"))
    }
}
#endif
