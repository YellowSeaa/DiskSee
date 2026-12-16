import SwiftUI
import DiskCore

private extension PanelPage {
    var title: String {
        switch self {
        case .dashboard: "DiskSee"
        case .history: "异常记录"
        case .settings: "设置"
        case .menuStyle: "菜单栏样式"
        case .timeRanges: "时间与记录"
        case .processTotals: "进程累计读写"
        }
    }

    var isSettingDetail: Bool { self == .menuStyle || self == .timeRanges }
}

struct Panel: View {
    @Bindable var monitor: Monitor
    var height: CGFloat = 594

    var body: some View {
        VStack(spacing: 12) {
            header
            switch monitor.page {
            case .dashboard:
                if height < 590 {
                    ScrollView { Dashboard(monitor: monitor) }.scrollIndicators(.hidden)
                } else {
                    Dashboard(monitor: monitor)
                }
            case .settings: SettingsView(monitor: monitor)
            case .menuStyle: MenuStyleView(monitor: monitor)
            case .history: HistoryView(monitor: monitor)
            case .timeRanges: TimeRangesView(monitor: monitor)
            case .processTotals: ProcessTotalsView(monitor: monitor)
            }
        }
        .padding(.horizontal, 14).padding(.top, 13).padding(.bottom, 10)
        .frame(width: 380, height: height, alignment: .top)
        .background(Palette.surface)
        .tint(Palette.accent)
    }

    private var header: some View {
        HStack(spacing: 8) {
            if monitor.page == .dashboard {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().interpolation(.high).frame(width: 35, height: 35)
                    .padding(.horizontal, -3)
                Text("DiskSee").font(.system(size: 17, weight: .bold, design: .rounded))
                status
            } else {
                IconButton(symbol: "chevron.left", title: monitor.page.isSettingDetail ? "返回设置" : "返回概览") {
                    monitor.page = monitor.page.isSettingDetail ? .settings : .dashboard
                }
                .keyboardShortcut(.leftArrow, modifiers: [.command])
                Text(monitor.page.title)
                    .font(.system(size: 16, weight: .semibold))
            }
            Spacer(minLength: 0)
            HStack(spacing: 3) {
                IconButton(symbol: monitor.pinned ? "pin.fill" : "pin",
                           title: monitor.pinned ? "取消固定" : "固定面板", selected: monitor.pinned) {
                    monitor.pinned.toggle()
                }
                IconButton(symbol: monitor.page == .history ? "bell.fill" : "bell",
                           title: "异常记录", selected: monitor.page == .history,
                           badge: monitor.unread || monitor.status.alert != nil) {
                    monitor.page = monitor.page == .history ? .dashboard : .history
                }
                IconButton(symbol: "gearshape", title: "设置", selected: monitor.page == .settings || monitor.page.isSettingDetail, size: 15) {
                    monitor.page = monitor.page == .settings ? .dashboard : .settings
                }.keyboardShortcut(",", modifiers: .command)
            }
        }
        .frame(height: 30)
        .padding(.horizontal, 2)
    }

    private var status: some View {
        let status = monitor.status
        let text = status.alert ?? (status.unavailable ? "读写不可用" : status.starting ? "采样中" : "监测中")
        let color = status.alert != nil || status.unavailable ? Palette.write : Palette.success
        return Button {
            monitor.page = .history
        } label: {
            HStack(spacing: 5) {
                StatusDot(color: color)
                Text(text).font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(color.opacity(0.095), in: Capsule())
        }
        .buttonStyle(.plain)
        .help(status.unavailable ? "系统没有返回磁盘计数。请确认已连接可监测的磁盘。" : "查看异常记录")
    }
}

private struct Dashboard: View {
    @Bindable var monitor: Monitor

    var body: some View {
        VStack(spacing: 10) {
            ThroughputCard(monitor: monitor)
            ProcessCard(monitor: monitor)
            HStack(spacing: 10) {
                CapacityTile(monitor: monitor)
                MemoryTile(monitor: monitor)
            }
            HStack(spacing: 7) {
                SummaryMenu(monitor: monitor)
                Spacer()
                IconButton(symbol: "power", title: "退出 DiskSee", size: 13) { NSApp.terminate(nil) }
            }
            .foregroundStyle(Palette.muted)
            .padding(.leading, 5)
            .frame(height: 23)
        }
    }
}

private struct SummaryMenu: View {
    let monitor: Monitor

    var body: some View {
        let mode = monitor.preferences.summary ?? .session
        let rates = mode == .peak ? monitor.chart.peaks : monitor.chart.totals
        let read = mode == .session ? monitor.totalRead : rates?.read
        let write = mode == .session ? monitor.totalWrite : rates?.write
        let observed = observedTime(monitor.chart.observed)
        let hint = mode == .session ? "从打开 DiskSee 起的读写总量" :
            "时段内已采集 \(observed)。总量按实际时间计算，峰值取最高采样速度。"
        return HStack(spacing: 9) {
            Menu {
                ForEach(SummaryMode.allCases, id: \.self) { option in
                    Button {
                        monitor.preferences.summary = option
                    } label: {
                        if mode == option { Label(option.rawValue, systemImage: "checkmark") }
                        else { Text(option.rawValue) }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(mode.rawValue).font(.system(size: 11, weight: .semibold))
                    Image(systemName: "ellipsis").font(.system(size: 9, weight: .bold)).accessibilityHidden(true)
                }
                .foregroundStyle(Palette.accent)
                .padding(.horizontal, 9).frame(height: 23)
                .background(Palette.accent.opacity(0.085), in: Capsule())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("统计方式，\(mode.rawValue)")
            .help("切换本次累计、时段总量和时段峰值。\(hint)")
            total("读", bytes: read, rate: mode == .peak, color: Palette.read)
            total("写", bytes: write, rate: mode == .peak, color: Palette.write)
        }
    }

    private func total(_ label: String, bytes: Double?, rate: Bool, color: Color) -> some View {
        HStack(spacing: 3) {
            Text(label).font(.system(size: 11, weight: .semibold)).foregroundStyle(color)
            Text(Quantity(bytes, rate: rate).text).numeric(size: 11).lineLimit(1)
        }
    }
}

private struct CapacityTile: View {
    let monitor: Monitor

    var body: some View {
        let space = monitor.capacity
        let fraction = space?.fraction ?? 0
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Image(systemName: "internaldrive").foregroundStyle(Palette.muted)
                Text("磁盘空间").fontWeight(.semibold)
                Spacer()
                Text(space == nil ? "—" : "\(Int((fraction * 100).rounded()))% 已用")
                    .numeric(size: 10.5).foregroundStyle(Palette.muted)
            }.font(.system(size: 12))
            GeometryReader { proxy in
                Capsule().fill(Color.primary.opacity(0.085))
                    .overlay(alignment: .leading) {
                        Capsule().fill(fraction > 0.95 ? Palette.writeLine : Palette.readLine)
                            .frame(width: proxy.size.width * fraction)
                    }
            }.frame(height: 6).padding(.vertical, 2)
            HStack(spacing: 4) {
                Text("剩余").font(.system(size: 11)).foregroundStyle(Palette.muted)
                Text(Quantity(space?.available).text).numeric(size: 13, weight: .semibold)
                Spacer(minLength: 0)
                Text("共 " + Quantity(space?.total).text).numeric(size: 10.5).foregroundStyle(Palette.muted)
            }.lineLimit(1).minimumScaleFactor(0.81)
        }
        .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 87).tile()
        .help("这里显示安装 macOS 的磁盘，共 \(Quantity(space?.total).text)。上方读写速度包含所有可监测的磁盘。")
    }
}

private struct MemoryTile: View {
    let monitor: Monitor

    var body: some View {
        let sample = monitor.memory
        let health = sample.pressure
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: "memorychip").foregroundStyle(Palette.muted)
                Text("内存压力").fontWeight(.semibold)
                Spacer(minLength: 2)
                StatusDot(color: health.color)
                Text(health.rawValue).font(.system(size: 11, weight: .medium)).foregroundStyle(health.color)
            }.font(.system(size: 12))
            HStack {
                Text("Swap")
                Spacer()
                Text(Quantity(sample.swapUsed).text).numeric(size: 12, weight: .semibold)
            }
            HStack {
                Text("换出")
                Spacer()
                Text(Quantity(sample.swapOut, rate: true).text).numeric(size: 11.5)
            }.foregroundStyle(Palette.muted)
        }
        .font(.system(size: 11.5))
        .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 87).tile()
        .help("Swap 是系统借用的磁盘空间。换出速度按内存页估算，和实际写入量可能不同。")
    }
}

private struct ProcessCard: View {
    @Bindable var monitor: Monitor

    var body: some View {
        let ranking = monitor.preferences.ranking
        let rows = monitor.processes[ranking] ?? []
        let growth = ranking == .growth
        let age = Int(monitor.growthSpan.rounded())
        let title = growth ? "内存净增" : "活跃进程"
        return VStack(spacing: 8) {
            HStack(spacing: 3) {
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                IconButton(symbol: "arrow.up.right", title: "打开活动监视器", size: 11) {
                    monitor.openMonitor?()
                }
                Spacer(minLength: 2)
                Button { monitor.page = .processTotals } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "clock").font(.system(size: 11.5, weight: .semibold))
                        Text("累计").font(.system(size: 11.5, weight: .semibold))
                    }
                    .padding(.horizontal, 8).frame(height: 25)
                    .background(Palette.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
                }
                .foregroundStyle(Palette.accent).buttonStyle(.plain).fixedSize()
                .accessibilityLabel("查看进程累计读写")
                .help("查看最近 24 小时或自选时段内各进程的累计读取量和写入量")
                .padding(.trailing, 4)
                Segments(values: [Ranking.write, .read, .memory, .growth],
                         selection: $monitor.preferences.ranking, width: 39) {
                    $0 == .growth ? "增长" : $0.rawValue
                }
                .help(growth ? "当前对比时长 \(observedTime(monitor.growthSpan))，显示净增至少 1 MB 的进程。" :
                      "写入和读取按近几秒均速排序。增长显示近 5 分钟内存净增至少 1 MB 的进程。")
            }
            if rows.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "leaf")
                    if monitor.chart.latest == nil || (growth && age == 0) {
                        Text("正在采样…")
                    } else {
                        Text(growth ? "暂无内存净增 1 MB 以上的进程" : "暂未检测到活跃进程")
                    }
                }
                .foregroundStyle(Palette.muted)
                .font(.system(size: 12))
                .frame(maxHeight: .infinity)
            } else {
                VStack(spacing: 1) {
                    ForEach(rows) { hit in
                        ProcessRow(hit: hit, maximum: rows.first?.value ?? 1)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 15)
        .frame(height: 153)
        .tile()
    }
}

private struct ProcessRow: View {
    let hit: ProcessHit
    let maximum: Double
    @State private var icon: NSImage?

    var body: some View {
        let tint = hit.ranking == .read ? Palette.readLine : hit.ranking == .write ? Palette.writeLine : Color.purple
        HStack(spacing: 8) {
            Group {
                if let icon {
                    Image(nsImage: icon).resizable().interpolation(.high)
                } else {
                    Image(systemName: "terminal.fill")
                        .symbolRenderingMode(.monochrome)
                        .foregroundStyle(Palette.muted)
                        .font(.system(size: 16))
                }
            }
            .frame(width: 21, height: 21)
            Text(hit.name).lineLimit(1).truncationMode(.middle)
                .font(.system(size: 12.5, weight: .medium))
            Spacer(minLength: 0)
            Capsule().fill(tint.opacity(0.12))
                .frame(width: 44, height: 5)
                .overlay(alignment: .leading) {
                    Capsule().fill(tint.opacity(0.85))
                        .frame(width: max(2, 44 * hit.value / max(1, maximum)), height: 5)
                }
            Text(hit.amount).numeric(size: 12, weight: .medium)
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(width: 82, alignment: .trailing)
        }
        .frame(height: 30)
        .onAppear { icon = NSRunningApplication(processIdentifier: hit.id)?.icon }
        .help("\(hit.name) · PID \(String(hit.id))\n右键可复制进程信息")
        .contentShape(Rectangle())
        .contextMenu {
            Text("\(hit.name) · PID \(String(hit.id))")
            Button("复制进程名称和 PID") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("\(hit.name) (\(hit.id))", forType: .string)
            }
        }
    }
}
