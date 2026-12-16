import SwiftUI
import DiskCore

struct SettingsView: View {
    @Bindable var monitor: Monitor

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Button { monitor.page = .menuStyle } label: {
                    HStack(spacing: 9) {
                        Text("菜单栏样式").font(.system(size: 13, weight: .semibold))
                        Spacer()
                        MenuThumbnail(display: .example(monitor.preferences.menu))
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Palette.muted)
                    }
                    .padding(.horizontal, 15).frame(height: 48).tile()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(monitor.preferences.menu.layout.title)
                .help("选择菜单栏布局、磁盘图标和读写标记")
                Button { monitor.page = .timeRanges } label: {
                    HStack(spacing: 8) {
                        Text("时间与记录").font(.system(size: 13, weight: .semibold))
                        Spacer(minLength: 4)
                        Text(monitor.preferences.shortcuts.map(\.label).joined(separator: " · "))
                            .font(.system(size: 11.5)).foregroundStyle(Palette.muted)
                            .lineLimit(1).minimumScaleFactor(0.85)
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Palette.muted)
                    }
                    .padding(.horizontal, 15).frame(height: 46).tile()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("自定义三个快捷时段，管理最近 24 小时的本机记录")
                VStack(spacing: 10) {
                    HStack {
                        Text("检测灵敏度").font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Segments(values: Sensitivity.allCases, selection: $monitor.preferences.rules.sensitivity,
                                 width: 48) { $0.rawValue }
                    }
                    Divider()
                    ForEach(Metric.allCases, id: \.self) { metric in
                        let binding = Binding<Bool>(
                            get: { monitor.preferences.rules.enabled.contains(metric) },
                            set: { enabled in
                                if enabled { monitor.preferences.rules.enabled.insert(metric) }
                                else { monitor.preferences.rules.enabled.remove(metric) }
                            })
                        setting(title(metric), detail: description(metric), isOn: binding)
                    }
                    Text("还会和前几分钟比较，留意突然变快的读写。同一类提醒至少间隔 10 分钟。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 15).padding(.vertical, 13).tile()
                VStack(spacing: 10) {
                    setting("发送系统通知", detail: monitor.notificationMessage,
                            isOn: Binding(get: { monitor.preferences.notifications },
                                          set: { monitor.changeNotifications($0) }))
                    Divider()
                    setting("登录时启动", detail: monitor.loginMessage,
                            isOn: Binding(get: { monitor.loginEnabled }, set: { monitor.changeLogin($0) }))
                        .disabled(monitor.changingLogin)
                }
                .padding(.horizontal, 15).padding(.vertical, 13).tile()
                HStack {
                    Text("DiskSee " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")).numeric(size: 11)
                    Spacer()
                    Button("退出 DiskSee") { NSApp.terminate(nil) }.buttonStyle(.plain)
                }
                .font(.system(size: 12)).foregroundStyle(Palette.muted)
                .padding(.horizontal, 6).padding(.vertical, 2)
            }.padding(.bottom, 4)
        }.scrollIndicators(.hidden)
    }

    private func title(_ metric: Metric) -> String {
        switch metric {
        case .read: "大量读取"
        case .write: "大量写入"
        case .operations: "频繁读写"
        case .swap: "Swap 异常"
        }
    }

    private func description(_ metric: Metric) -> String {
        let rules = monitor.preferences.rules
        let speed = Int(rules.sustained(metric) / MB)
        switch metric {
        case .read, .write:
            return "20 秒平均 \(speed) MB/s，或 5 分钟达 \(Int(rules.amount(metric) / GB)) GB"
        case .operations:
            return "20 秒内平均每秒 \(Int(rules.sustained(metric))) 次操作"
        case .swap:
            return "持续换出 \(speed) MB/s，或 5 分钟增长 \(Int(rules.amount(metric) / MB)) MB"
        }
    }

    private func setting(_ title: String, detail: String? = nil, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .medium))
                if let detail {
                    Text(detail).font(.system(size: 11.5)).foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch).controlSize(.small)
        .accessibilityLabel(title)
        .accessibilityHint(detail ?? "")
    }
}
