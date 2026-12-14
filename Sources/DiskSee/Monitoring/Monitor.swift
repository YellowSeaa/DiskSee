import AppKit
import DiskCore
import Observation
import ServiceManagement
import UserNotifications

enum PanelPage { case dashboard, history, settings }
enum RangeChoice: Int, CaseIterable {
    case minute = 60, fiveMinutes = 300, hour = 3600

    var label: String {
        switch self {
        case .minute: "1 分钟"
        case .fiveMinutes: "5 分钟"
        case .hour: "1 小时"
        }
    }
}

struct Preferences: Codable, Sendable {
    var rules = Rules()
    var compact = false
    var notifications = false
    var range: RangeChoice.RawValue = 60
    var ranking: Ranking = .write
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
}

struct Update: Sendable {
    var sample: Sample?
    var capacity: Capacity?
    var detection = Detection()
    var incidents: [Incident] = []
    var processes: [Ranking: [ProcessHit]] = [:]
}

@Observable @MainActor
final class Monitor {
    private static let preferencesKey = "preferences.v1"
    private static let incidentsKey = "incidents.v1"
    private static let unreadKey = "unread.v1"
    @ObservationIgnored private let sampler = Sampler()
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var reset = false
    @ObservationIgnored var statusChanged: (() -> Void)?
    @ObservationIgnored var pinChanged: ((Bool) -> Void)?
    @ObservationIgnored var openMonitor: (() -> Void)?
    @ObservationIgnored var visible = false

    var selectedIncident: UUID?
    var page: PanelPage = .dashboard {
        didSet {
            if page == .history {
                if unread { unread = false }
            } else {
                selectedIncident = nil
            }
            if page == .settings { refreshSettings() }
        }
    }
    var pinned = false { didSet { pinChanged?(pinned) } }
    var preferences: Preferences {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(preferences), forKey: Self.preferencesKey)
            statusChanged?()
        }
    }
    var update = Update()
    var series = [Sample]()
    var totalRead = 0.0
    var totalWrite = 0.0
    var incidents: [Incident] {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(incidents), forKey: Self.incidentsKey)
        }
    }
    var unread: Bool {
        didSet {
            UserDefaults.standard.set(unread, forKey: Self.unreadKey)
            statusChanged?()
        }
    }
    var loginEnabled = false
    var loginMessage: String?
    var notificationMessage: String?
    var changingLogin = false

    init() {
        let defaults = UserDefaults.standard
        let decoder = JSONDecoder()
        preferences = defaults.data(forKey: Self.preferencesKey)
            .flatMap { try? decoder.decode(Preferences.self, from: $0) } ?? Preferences()
        incidents = defaults.data(forKey: Self.incidentsKey)
            .flatMap { try? decoder.decode([Incident].self, from: $0) } ?? []
        unread = defaults.bool(forKey: Self.unreadKey)
    }

    var range: RangeChoice {
        get { RangeChoice(rawValue: preferences.range) ?? .minute }
        set { preferences.range = newValue.rawValue }
    }

    var active: [Finding] {
        update.detection.active.filter { preferences.rules.enabled.contains($0.metric) }
    }

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                let reset = self.reset
                self.reset = false
                let result = await self.sampler.tick(rules: self.preferences.rules, visible: self.visible, reset: reset)
                self.apply(result)
                let interval = self.visible ? 1 : 2
                try? await Task.sleep(for: .seconds(interval), tolerance: .milliseconds(100))
            }
        }
    }

    func afterWake() { reset = true }

    private func apply(_ result: Update) {
        update = result
        if let sample = result.sample {
            series.append(sample)
            if let first = series.first, sample.time - first.time > 3600 {
                series.removeAll { sample.time - $0.time > 3600 }
            }
            if let disk = sample.disk {
                totalRead += disk.read * sample.duration
                totalWrite += disk.write * sample.duration
            }
        } else {
            series.removeAll(keepingCapacity: true)
        }
        if !result.incidents.isEmpty {
            var events = result.incidents.filter { preferences.rules.enabled.contains($0.finding.metric) }
            for i in events.indices {
                events[i].trace = Trace(samples: series, seconds: max(60, events[i].finding.seconds))
            }
            if !events.isEmpty {
                incidents = Array((events + incidents).prefix(50))
                unread = !(visible && page == .history)
                if preferences.notifications { notify(events) }
            }
        }
        statusChanged?()
    }

    func clearHistory() {
        selectedIncident = nil
        incidents = []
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
