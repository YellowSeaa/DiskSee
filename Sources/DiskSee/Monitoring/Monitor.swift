import AppKit
import DiskCore
import Observation
import ServiceManagement
import UserNotifications

enum PanelPage { case dashboard, history, settings, menuStyle, timeRanges, processTotals }

enum SummaryMode: String, Codable, CaseIterable, Sendable {
    case session = "本次累计", range = "时段总量", peak = "时段峰值"
}

struct Preferences: Codable, Sendable {
    var rules = Rules()
    // Preserve the 1.0/1.1 icon-only choice. Keep the legacy key in sync for downgrades.
    private(set) var compact = false
    private var appearance: MenuStyle?
    var menu: MenuStyle {
        get { appearance ?? MenuStyle(layout: compact ? .icon : .stacked) }
        set {
            compact = newValue.layout == .icon
            appearance = newValue
        }
    }
    var notifications = false
    var range: RangeChoice.RawValue = 60
    var chartRanges: [Int]?
    var saveHistory: Bool?
    var ranking: Ranking = .write
    var summary: SummaryMode? // Optional for preferences saved by 1.0.
}

struct Incident: Identifiable, Codable, Sendable {
    var id = UUID()
    var date = Date()
    let finding: Finding
    var process: ProcessHit?
    var pressure: Pressure
    var swapUsed: Double?
    var context: Rates?
    var trace: Trace?
    var progress: AlertProgress?
}

struct MemoryReadout: Equatable {
    var pressure: Pressure = .unknown
    var swapUsed: Double?
    var swapOut: Double?
}

struct MonitorStatus: Equatable {
    var starting = true
    var unavailable = false
    var alert: String?
}

struct Update: Sendable {
    var sample: Sample?
    var capacity: Capacity?
    var detection = Detection()
    var incidents: [Incident] = []
    var processes: [Ranking: [ProcessHit]]?
    var growthSpan: Double = 0
    var wallTime: Double?
    var processInterval: ProcessInterval?
}

@Observable @MainActor
final class Monitor {
    private static let preferencesKey = "preferences.v1"
    private static let incidentsKey = "incidents.v1"
    private static let unreadKey = "unread.v1"
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let sampler = Sampler()
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var reset = false
    @ObservationIgnored var statusChanged: (() -> Void)?
    @ObservationIgnored var pinChanged: ((Bool) -> Void)?
    @ObservationIgnored var openMonitor: (() -> Void)?
    @ObservationIgnored var visible = false {
        didSet {
            if visible { refreshDashboard() }
            updateReport()
        }
    }
    @ObservationIgnored var series = SampleHistory(retention: ProcessHistory.retention)
    @ObservationIgnored var processHistory = ProcessHistory()
    @ObservationIgnored var activityStart: Double?
    @ObservationIgnored let archive: UsageArchive?
    @ObservationIgnored var saved = ArchiveCursor()
    @ObservationIgnored var reportTask: Task<Void, Never>?
    var storageMessage: String?
    var report: ProcessReport?
    var processPeriod = ProcessPeriod.recent(.day) {
        didSet { if oldValue != processPeriod { report = nil; updateReport() } }
    }
    @ObservationIgnored var chartDate = Date()
    var chart = ActivityWindow()
    var markers: [ChartMarker] = []
    var historyFilter: Metric? {
        didSet { if historyFilter == nil && page == .history && unread { unread = false } }
    }
    private var tracker = AlertTracker()

    func progress(for event: Incident) -> AlertProgress? {
        if let live = tracker.ongoing[event.finding.metric], live.id == event.id { return live }
        return event.progress
    }
    var processes: [Ranking: [ProcessHit]] = [:]
    var growthSpan = 0.0
    private var findings: [Finding] = []
    private(set) var status = MonitorStatus()
    private(set) var menuDisplay = MenuDisplay(style: MenuStyle(), rates: nil, capacity: nil)
    private(set) var capacity: Capacity?
    private(set) var memory = MemoryReadout()
    private var dashboard: Bool { visible && page == .dashboard }

    var selectedIncident: UUID?
    var page: PanelPage = .dashboard {
        didSet {
            if page != oldValue {
                if dashboard { refreshDashboard() }
                updateReport()
            }
            if page == .history {
                if unread { unread = false }
            } else {
                selectedIncident = nil
                historyFilter = nil
            }
            if page == .settings { refreshSettings() }
        }
    }
    var pinned = false { didSet { pinChanged?(pinned) } }
    var preferences: Preferences {
        didSet {
            defaults.set(try? JSONEncoder().encode(preferences), forKey: Self.preferencesKey)
            if oldValue.range != preferences.range || oldValue.chartRanges != preferences.chartRanges {
                refreshChart()
                if case .recent(let range) = processPeriod, !reportRanges.contains(range) {
                    processPeriod = .recent(.day)
                }
            }
            if oldValue.saveHistory != preferences.saveHistory { changeStorage() }
            if oldValue.rules != preferences.rules { refreshStatus() }
            if oldValue.menu != preferences.menu || oldValue.rules != preferences.rules {
                refreshMenu()
            }
        }
    }
    // A new sample should not invalidate every tile, toolbar and menu.
    @ObservationIgnored var update = Update() {
        didSet {
            if findings != update.detection.active { findings = update.detection.active }
            refreshStatus()
            if capacity != update.capacity { capacity = update.capacity }
            let sample = update.sample
            let next = MemoryReadout(pressure: sample?.pressure ?? .unknown,
                                     swapUsed: sample?.swapUsed, swapOut: sample?.swapOut)
            if memory != next { memory = next }
            if let rows = update.processes {
                if processes != rows { processes = rows }
                growthSpan = update.growthSpan
            }
        }
    }
    var totalRead = 0.0
    var totalWrite = 0.0
    var incidents: [Incident] {
        didSet {
            defaults.set(try? JSONEncoder().encode(incidents), forKey: Self.incidentsKey)
        }
    }
    var unread: Bool {
        didSet {
            defaults.set(unread, forKey: Self.unreadKey)
            refreshMenu()
        }
    }
    var loginEnabled = false
    var loginMessage: String?
    var notificationMessage: String?
    var changingLogin = false

    init(defaults: UserDefaults = .standard, archive: UsageArchive? = nil) {
        self.defaults = defaults
        self.archive = archive
        let decoder = JSONDecoder()
        preferences = defaults.data(forKey: Self.preferencesKey)
            .flatMap { try? decoder.decode(Preferences.self, from: $0) } ?? Preferences()
        incidents = defaults.data(forKey: Self.incidentsKey)
            .flatMap { try? decoder.decode([Incident].self, from: $0) } ?? []
        unread = defaults.bool(forKey: Self.unreadKey)
        refreshMenu()
    }

    func refreshMenu() {
        let image = MenuDisplay(style: preferences.menu, rates: update.sample?.disk,
                                capacity: capacity, samples: series.samples,
                                badge: unread || status.alert != nil || status.unavailable)
        if image != menuDisplay { menuDisplay = image }
        statusChanged?()
    }

    var range: RangeChoice {
        get {
            let options = preferences.shortcuts
            return options.first { $0.rawValue == preferences.range } ?? options[0]
        }
        set { preferences.range = newValue.rawValue }
    }

    var active: [Finding] {
        findings.filter { preferences.rules.enabled.contains($0.metric) }
    }

    private func refreshStatus() {
        let next = MonitorStatus(starting: update.sample == nil,
                                 unavailable: update.sample != nil && update.sample?.disk == nil,
                                 alert: active.first?.title)
        if status != next { status = next }
    }

    func showIncident(_ id: UUID?) {
        historyFilter = nil
        selectedIncident = id
        page = .history
    }

    private func refreshDashboard() {
        guard dashboard else { return }
        refreshChart()
        guard loop != nil else { return }
        // Reuse existing snapshots immediately, even between two background ticks.
        Task {
            let result = await sampler.rankings()
            guard dashboard else { return }
            processes = result.rows
            growthSpan = result.span
        }
    }

    func refreshChart() {
        guard dashboard else { return }
        guard loop == nil || update.sample != nil else {
            chart = ActivityWindow()
            markers = []
            return
        }
        let elapsed = (series.samples.last?.time ?? 0) - (series.samples.first?.time ?? 0)
        let step = elapsed < 60 ? 10.0 : elapsed < 300 ? 60.0 : elapsed < 3600 ? 120.0 : 600.0
        let seconds = min(Double(range.rawValue), max(step, ceil(elapsed / step) * step))
        chart = series.window(seconds: seconds)
        let available = elapsed + (series.samples.first?.duration ?? 0)
        let start = chartDate.addingTimeInterval(-min(available, seconds))
        let events = incidents.compactMap { event in
            event.date >= start ? (event.id, event.date, event.finding) : nil
        }
        if !events.isEmpty || !markers.isEmpty {
            markers = ChartMarker.layout(events: events, endingAt: chartDate, seconds: seconds, available: available)
        }
    }

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            await self?.restoreActivity()
            while !Task.isCancelled {
                guard let self else { break }
                let reset = self.reset
                self.reset = false
                let result = await self.sampler.tick(rules: self.preferences.rules, dashboard: self.dashboard, reset: reset)
                self.apply(result)
                let interval = self.dashboard ? 1 : 2
                try? await Task.sleep(for: .seconds(interval), tolerance: .milliseconds(100))
            }
        }
    }

    func afterWake() { reset = true }

    func apply(_ result: Update) {
        update = result
        let time = result.wallTime ?? result.sample?.time ?? Date().timeIntervalSince1970
        if let sample = result.sample {
            if let start = activityStart, time - sample.duration < start {
                if time > start {
                    series.append(Sample(time: time, duration: time - start, disk: sample.disk))
                }
            } else {
                series.append(sample)
            }
            chartDate = result.wallTime.map(Date.init(timeIntervalSince1970:)) ?? Date()
            if let disk = sample.disk {
                totalRead += disk.read * sample.duration
                totalWrite += disk.write * sample.duration
            }
        } else {
            series.prune(at: time)
            processHistory.prune(at: time)
            activityStart = nil
            processes = [:]
            growthSpan = 0
        }
        if let interval = result.processInterval {
            if time - interval.duration >= (activityStart ?? -.infinity) - 0.001 {
                processHistory.append(interval, endingAt: time)
            }
            // An interval overlapping the user's clear action may include old I/O.
            if let start = activityStart, time >= start { activityStart = nil }
            if visible, page == .processTotals { updateReport() }
        }
        checkpoint(at: time)
        if !tracker.ongoing.isEmpty {
            saveProgress(tracker.advance(result.sample, active: active))
        }
        if !result.incidents.isEmpty {
            var events = result.incidents.filter { preferences.rules.enabled.contains($0.finding.metric) }
            for i in events.indices {
                tracker.start(id: events[i].id, metric: events[i].finding.metric)
                events[i].trace = Trace(samples: series.samples, seconds: max(60, events[i].finding.seconds))
            }
            if !events.isEmpty {
                incidents = Array((events + incidents).prefix(50))
                let hidden = events.contains { historyFilter != nil && historyFilter != $0.finding.metric }
                if !unread && (!visible || page != .history || hidden) { unread = true }
                if preferences.notifications { notify(events) }
            }
        }
        refreshChart()
        refreshMenu()
    }

    // Leave running values in memory. Write only at the start and end of an incident.
    private func saveProgress(_ finished: [AlertProgress]) {
        guard !finished.isEmpty else { return }
        var records = incidents
        var changed = false
        for total in finished {
            if let i = records.firstIndex(where: { $0.id == total.id }) {
                records[i].progress = total
                changed = true
            }
        }
        if changed { incidents = records }
    }

    func finishTracking() {
        saveProgress(tracker.advance(nil, active: []))
        checkpoint(at: Date().timeIntervalSince1970, force: true)
        archive?.finish()
    }

    func clearHistory() {
        tracker.discard(historyFilter)
        selectedIncident = nil
        if let historyFilter { incidents.removeAll { $0.finding.metric == historyFilter } }
        else { incidents = [] }
        historyFilter = nil
        unread = false
    }

    // Older SDKs don't mark UNNotificationSettings as Sendable. Only the
    // authorization decision needs to cross back to the main actor.
    private nonisolated static func notificationsDenied() async -> Bool {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus == .denied
    }

    func refreshSettings() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let status = SMAppService.mainApp.status
        loginEnabled = status == .enabled || status == .requiresApproval
        loginMessage = status == .requiresApproval ? "请在系统设置的「登录项与扩展」里允许 DiskSee。" : nil
        if preferences.notifications {
            Task {
                if await Self.notificationsDenied(), preferences.notifications {
                    preferences.notifications = false
                    notificationMessage = "请在系统设置的「通知」里允许 DiskSee。"
                }
            }
        }
    }

    func changeLogin(_ enable: Bool) {
        guard !changingLogin else { return }
        guard Bundle.main.bundleIdentifier != nil else {
            loginMessage = "请打开打包好的 DiskSee.app 设置登录项。"
            return
        }
        changingLogin = true
        Task {
            defer { changingLogin = false }
            do {
                if enable { try SMAppService.mainApp.register() }
                else { try await SMAppService.mainApp.unregister() }
                refreshSettings()
            } catch {
                loginMessage = "无法更改。请确认 DiskSee 在「应用程序」文件夹中，再到系统设置检查登录项。"
            }
        }
    }

    func changeNotifications(_ enabled: Bool) {
        notificationMessage = nil
        guard enabled else { preferences.notifications = false; return }
        guard Bundle.main.bundleIdentifier != nil else {
            notificationMessage = "请打开打包好的 DiskSee.app 以使用通知。"
            return
        }
        Task {
            do {
                let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                preferences.notifications = granted
                if !granted { notificationMessage = "请在系统设置的「通知」里允许 DiskSee。" }
            } catch {
                notificationMessage = "暂时无法启用通知。请检查系统设置。"
            }
        }
    }

    private func notify(_ events: [Incident]) {
        guard let first = events.first, Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = events.map { $0.finding.title }.joined(separator: " · ")
        content.body = first.finding.detail
        if let process = first.process { content.body += "\n同期\(process.ranking.rawValue)较高  \(process.name) · \(process.amount)" }
        content.sound = .default
        content.threadIdentifier = "DiskSee"
        let request = UNNotificationRequest(identifier: first.id.uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { [weak self] error in
            if error != nil {
                Task { @MainActor in self?.notificationMessage = "系统通知发送失败，请检查通知设置。" }
            }
        }
    }
}
