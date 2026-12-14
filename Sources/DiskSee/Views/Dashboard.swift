import SwiftUI
import DiskCore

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
            case .history: HistoryView(monitor: monitor)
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
                IconButton(symbol: "chevron.left", title: "返回概览") { monitor.page = .dashboard }
                    .keyboardShortcut(.leftArrow, modifiers: [.command])
                Text(monitor.page == .settings ? "设置" : "异常记录")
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
                           badge: monitor.unread || !monitor.active.isEmpty) {
                    monitor.page = monitor.page == .history ? .dashboard : .history
                }
                IconButton(symbol: "gearshape", title: "设置", selected: monitor.page == .settings, size: 15) {
                    monitor.page = monitor.page == .settings ? .dashboard : .settings
                }.keyboardShortcut(",", modifiers: .command)
            }
        }
        .frame(height: 30)
        .padding(.horizontal, 2)
    }

    private var status: some View {
        let active = monitor.active.first
        let sample = monitor.update.sample
        let unavailable = sample != nil && sample?.disk == nil
        let text = active?.title ?? (unavailable ? "读写不可用" : sample == nil ? "采样中" : "监测中")
        let color = active != nil || unavailable ? Palette.write : Palette.success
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
        .help(unavailable ? "系统没有返回磁盘计数。请确认已连接可监测的磁盘。" : "查看异常记录")
    }
}

private struct Dashboard: View {
    @Bindable var monitor: Monitor

    var body: some View {
        VStack(spacing: 10) {
            ThroughputCard(monitor: monitor)
            ProcessCard(monitor: monitor)
            HStack(spacing: 10) {
                capacity
                memory
            }
            HStack(spacing: 7) {
                HStack(spacing: 7) {
                    Text("本次累计").font(.system(size: 11))
                    total("arrow.down", bytes: monitor.totalRead, color: Palette.read)
                    total("arrow.up", bytes: monitor.totalWrite, color: Palette.write)
                }
                .help("从打开 DiskSee 起，所有已统计磁盘的读写总量")
                Spacer()
                IconButton(symbol: "power", title: "退出 DiskSee", size: 13) { NSApp.terminate(nil) }
            }
            .foregroundStyle(Palette.muted)
            .padding(.leading, 5)
            .frame(height: 23)
        }
    }

    private func total(_ icon: String, bytes: Double, color: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 10, weight: .bold)).foregroundStyle(color)
            Text(Quantity(bytes).text).numeric(size: 11)
        }
    }

    private var capacity: some View {
        let space = monitor.update.capacity
        let fraction = space?.fraction ?? 0
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Image(systemName: "internaldrive").foregroundStyle(Palette.muted)
                Text("启动盘").fontWeight(.semibold)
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
                Text(Quantity(space?.available).text).numeric(size: 14, weight: .semibold)
                Text("可用").font(.system(size: 11)).foregroundStyle(Palette.muted)
            }
        }
        .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 87).tile()
        .help("启动盘总容量 \(Quantity(space?.total).text)，读写速度统计所有磁盘。")
    }

    private var memory: some View {
        let sample = monitor.update.sample
        let health = sample?.pressure ?? .unknown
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
                Text(Quantity(sample?.swapUsed).text).numeric(size: 12, weight: .semibold)
            }
            HStack {
                Text("换出")
                Spacer()
                Text(Quantity(sample?.swapOut, rate: true).text).numeric(size: 11.5)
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
        let rows = monitor.update.processes[ranking] ?? []
        return VStack(spacing: 8) {
            HStack(spacing: 3) {
                Text("活跃进程").font(.system(size: 13, weight: .semibold))
                IconButton(symbol: "arrow.up.right", title: "打开活动监视器", size: 11) {
                    monitor.openMonitor?()
                }
                Spacer()
                Segments(values: [Ranking.write, .read, .memory],
                         selection: $monitor.preferences.ranking, width: 43) { $0.rawValue }
            }
            .help("按近几秒平均读写速度或当前内存占用排序。系统可能隐藏部分进程。")
            if rows.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "leaf")
                    Text(monitor.series.isEmpty ? "正在采样…" : "暂未检测到活跃进程")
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
