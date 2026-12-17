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
    monitor.visible = true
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
    let fixtures = (0...60).map { index in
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
    for sample in fixtures { monitor.series.append(sample) }
    monitor.refreshChart()
    let processes = [ProcessHit(id: 100001, name: "Photos", ranking: .write, value: 3.2 * MB),
                     ProcessHit(id: 100002, name: "fileproviderd", ranking: .write, value: 1.3 * MB),
                     ProcessHit(id: 100003, name: "Safari", ranking: .write, value: 572_000)]
    monitor.update = Update(sample: fixtures.last, capacity: Capacity(total: 1_000 * GB, available: 318 * GB),
                            processes: [.write: processes])
    monitor.totalRead = 5.12 * GB
    monitor.totalWrite = 1.43 * GB
    capture("dashboard")
    capture("dashboard-dark", dark: true)
    capture("settings", .settings)
    monitor.preferences.setShortcuts([.fiveMinutes, .hour, .day])
    capture("time-ranges", .timeRanges)
    capture("time-ranges-dark", .timeRanges, dark: true)
    monitor.preferences.setShortcuts(RangeChoice.defaults)
    monitor.range = .minute
    let usage: [(String, Double, Double)] = [
        ("Photos", 18.2, 12.4), ("fileproviderd", 3.1, 8.54), ("Safari", 4.72, 2.93),
        ("mdworker", 6.27, 1.1), ("backupd", 12.8, 0.932), ("Preview", 1.75, 0.57),
        ("Mail", 0.42, 0.301), ("mdworker", 0.91, 0.127), ("Notes", 0.25, 0.087)
    ]
    let items = usage.enumerated().map { index, value in
        ProcessUsage(id: ProcessIdentity(pid: Int32(1480 + 129 * index), start: 1),
                     name: value.0, read: value.1 * GB, write: value.2 * GB)
    }
    monitor.page = .processTotals
    monitor.report = ProcessReport(rows: items, observed: 19 * 3600 + 23 * 60)
    capture("process-totals", .processTotals)
    capture("process-totals-dark", .processTotals, dark: true)
    monitor.report = ProcessReport(rows: items, observed: 19 * 3600, excludedInvalidIO: true)
    capture("process-excluded", .processTotals)
    let now = Date()
    monitor.processPeriod = .custom(start: now.addingTimeInterval(-7200), end: now)
    monitor.report = ProcessReport(rows: items, observed: 7080)
    capture("process-custom", .processTotals)
    monitor.processPeriod = .recent(.day)
    monitor.report = ProcessReport()
    capture("process-empty", .processTotals)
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
    let recording = fixtures.map { item in
        guard item.time > 40 else { return item }
        let wave = sin(item.time * .pi / 5)
        let rates = Rates(read: MB * (1 + wave), write: MB * (82 + wave * 13))
        return Sample(time: item.time, duration: 1, disk: rates)
    }
    monitor.incidents[0].trace = Trace(samples: recording, seconds: 60)
    var progress = AlertProgress(id: monitor.incidents[0].id, metric: .write)
    for i in 1...165 {
        progress.record(Sample(time: Double(i), duration: 1,
            disk: Rates(read: 0, write: (i == 20 ? 138 : 57) * MB)))
    }
    monitor.incidents[0].progress = progress
    capture("history", .history)
    capture("history-dark", .history, dark: true)
    monitor.update.detection = Detection()
    monitor.incidents = Array(monitor.incidents.prefix(2))
    monitor.historyFilter = .write
    monitor.selectedIncident = monitor.incidents.first?.id
    monitor.update.detection = Detection(active: [Finding(.write, .amount, 11.1 * GB)])
    capture("history-expanded", .history, dark: true)
    monitor.chartDate = date.addingTimeInterval(18)
    monitor.series.reset()
    for sample in recording { monitor.series.append(sample) }
    for sample in fixtures.suffix(18) {
        monitor.series.append(Sample(time: sample.time + 18, duration: 1, disk: sample.disk))
    }
    capture("active")
    monitor.update.detection = Detection()
    monitor.update.processes = [.growth: [
        ProcessHit(id: 100001, name: "Photos", ranking: .growth, value: 471 * MB),
        ProcessHit(id: 100002, name: "fileproviderd", ranking: .growth, value: 163 * MB),
        ProcessHit(id: 100003, name: "Safari", ranking: .growth, value: 64 * MB)
    ]]
    monitor.update.growthSpan = 78
    monitor.preferences.ranking = .growth
    monitor.preferences.summary = .peak
    monitor.refreshChart()
    capture("growth", dark: true)
    monitor.historyFilter = .read
    capture("filtered-empty", .history)
    monitor.historyFilter = nil
    monitor.preferences.menu = MenuStyle()
    monitor.refreshMenu()
    capture("menu-style", .menuStyle)
    monitor.preferences.menu = MenuStyle(layout: .inline, symbol: .stack, labels: .latin, colored: true)
    capture("menu-style-dark", .menuStyle, dark: true)
    monitor.preferences.menu = MenuStyle(layout: .activity, symbol: .platter, colored: true)
    monitor.unread = true
    capture("menu-style-activity", .menuStyle, dark: true)
}
#endif
