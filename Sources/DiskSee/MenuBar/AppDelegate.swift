import SwiftUI
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, UNUserNotificationCenterDelegate {
    let monitor = Monitor()
    private let popover = NSPopover()
    private var item: NSStatusItem!
    private let readout = StatusReadout()
    private var previousLabel: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if CommandLine.arguments.contains("--render") {
            renderPreviews()
            NSApp.terminate(nil)
            return
        }
        #endif
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "DiskSee"
        if let button = item.button {
            button.target = self
            button.action = #selector(clicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageOnly
            button.setAccessibilityLabel("DiskSee 磁盘监测")
        }
        popover.behavior = .transient
        popover.delegate = self
        monitor.statusChanged = { [weak self] in self?.refreshStatus() }
        monitor.pinChanged = { [weak self] pinned in
            self?.popover.behavior = pinned ? .applicationDefined : .transient
        }
        monitor.openMonitor = { [weak self] in self?.activityMonitor() }
        if Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().delegate = self
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(woke),
                                                        name: NSWorkspace.didWakeNotification, object: nil)
        refreshStatus()
        monitor.start()
        if CommandLine.arguments.contains("--show") { show(.dashboard) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor.finishTracking()
    }

    @objc private func woke() { monitor.afterWake() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if item != nil { show(.dashboard) }
        return false
    }

    func popoverDidClose(_ notification: Notification) {
        monitor.visible = false
        popover.contentViewController = nil
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            let menu = NSMenu()
            menu.addItem(withTitle: "打开活动监视器", action: #selector(activityMonitor), keyEquivalent: "").target = self
            menu.addItem(withTitle: "异常记录", action: #selector(history), keyEquivalent: "").target = self
            menu.addItem(withTitle: "设置…", action: #selector(settings), keyEquivalent: ",").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "退出 DiskSee", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY + 3), in: sender)
        } else if popover.isShown {
            popover.performClose(nil)
        } else {
            show(.dashboard)
        }
    }

    @objc private func activityMonitor() {
        if !monitor.pinned { popover.performClose(nil) }
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor")
            ?? URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    @objc private func settings() { show(.settings) }
    @objc private func history() { show(.history) }

    private func show(_ page: PanelPage) {
        guard let button = item?.button else { return }
        monitor.page = page
        guard !popover.isShown else { return }
        let available = button.window?.screen?.visibleFrame.height ?? 720
        let height = max(380, min(594, available - 32))
        monitor.visible = true
        let root = Panel(monitor: monitor, height: height)
        popover.contentViewController = NSHostingController(rootView: root)
        popover.contentSize = NSSize(width: 380, height: height)
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    private func refreshStatus() {
        guard let button = item?.button else { return }
        let sample = monitor.update.sample
        let rates = sample?.disk
        let read = Quantity.menu(rates?.read)
        let write = Quantity.menu(rates?.write)
        let warning = !monitor.active.isEmpty || (sample != nil && rates == nil)
        let badge = warning || monitor.unread
        let compact = monitor.preferences.compact
        let label = (compact ? "compact" : "\(read) \(write)") + (badge ? "!" : "")
        if previousLabel != label {
            readout.update(item: item, read: read, write: write, compact: compact, badge: badge)
            previousLabel = label
        }
        let info = "读取 \(Quantity(rates?.read, rate: true).text)   写入 \(Quantity(rates?.write, rate: true).text)"
        let detail = monitor.active.first?.detail ?? (monitor.unread ? "有新的异常记录" : "点击查看详情，右键打开菜单")
        button.toolTip = "DiskSee  ·  \(info)\n\(detail)"
        button.setAccessibilityValue(info)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse) async {
        let identifier = UUID(uuidString: response.notification.request.identifier)
        await MainActor.run {
            self.monitor.showIncident(identifier)
            self.show(.history)
        }
    }
}
