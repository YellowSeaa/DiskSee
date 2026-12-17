import SwiftUI
import DiskCore

struct HistoryView: View {
    @Bindable var monitor: Monitor
    @State private var confirming = false

    var body: some View {
        let events = monitor.incidents.filter { monitor.historyFilter == nil || $0.finding.metric == monitor.historyFilter }
        let active = monitor.active.filter { monitor.historyFilter == nil || $0.metric == monitor.historyFilter }
        return VStack(spacing: 12) {
            if !monitor.incidents.isEmpty || !monitor.active.isEmpty || monitor.historyFilter != nil {
                Segments(values: [nil, .read, .write, .operations, .swap], selection: $monitor.historyFilter,
                         width: 68, height: 29) { metric in
                    switch metric {
                    case nil: "全部"
                    case .operations: "频繁访问"
                    default: metric?.rawValue ?? ""
                    }
                }
                .onChange(of: monitor.historyFilter) { _, newValue in
                    if newValue != nil { monitor.selectedIncident = nil }
                }
            }
            if events.isEmpty, active.isEmpty, let filter = monitor.historyFilter {
                Spacer()
                VStack(spacing: 9) {
                    Image(systemName: "bell.slash").font(.system(size: 21))
                    Text("暂无「\(filter.rawValue)」提醒").font(.system(size: 13))
                    Button("显示全部记录") { monitor.historyFilter = nil }.buttonStyle(.link)
                }
                .foregroundStyle(Palette.muted)
                Spacer()
            } else if active.isEmpty, events.isEmpty {
                Spacer()
                VStack(spacing: 12) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 32, weight: .medium)).foregroundStyle(Palette.success)
                        .frame(width: 66, height: 66)
                        .background(Palette.success.opacity(0.1), in: Circle())
                    Text(monitor.preferences.rules.enabled.isEmpty ? "异常检测已关闭" : "还没有异常记录")
                        .font(.system(size: 15, weight: .semibold))
                    Text(monitor.preferences.rules.enabled.isEmpty ? "可在设置中开启需要关注的项目。" :
                         "检测到大量读写、频繁访问或 Swap 异常时，\n这里会显示时间、读写量和同期活跃进程。")
                        .font(.system(size: 12)).foregroundStyle(Palette.muted).lineSpacing(4)
                        .multilineTextAlignment(.center)
                    Button("查看检测设置") { monitor.page = .settings }.buttonStyle(.link)
                }
                Spacer()
                Spacer()
            } else {
                ScrollViewReader { scroll in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            if !active.isEmpty {
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack {
                                        Label("当前提醒", systemImage: "exclamationmark.circle.fill")
                                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.write)
                                        Spacer()
                                        Button("打开活动监视器 ↗") { monitor.openMonitor?() }
                                            .buttonStyle(.link).font(.system(size: 11.5))
                                    }
                                    ForEach(active, id: \.metric) { item in
                                        Text(item.detail).font(.system(size: 12.5)).fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading).padding(14)
                                .background(Palette.writeLine.opacity(0.1),
                                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            if !events.isEmpty {
                                HStack {
                                    Text("最近记录 · \(events.count)").font(.system(size: 13, weight: .semibold))
                                    Spacer()
                                    Button(monitor.historyFilter == nil ? "清空" : "清空此类") { confirming = true }
                                        .font(.system(size: 12)).buttonStyle(.plain).foregroundStyle(Palette.muted)
                                        .confirmationDialog(monitor.historyFilter.map { "清空「\($0.rawValue)」记录？" } ?? "清空所有异常记录？", isPresented: $confirming,
                                                            titleVisibility: .visible) {
                                            Button("清空记录", role: .destructive) { monitor.clearHistory() }
                                            Button("取消", role: .cancel) {}
                                        }
                                }.padding(.horizontal, 4)
                                ForEach(events) { event in
                                    incident(event).id(event.id)
                                }
                            }
                        }.padding(.bottom, 4)
                    }.scrollIndicators(.hidden)
                    .id(monitor.historyFilter)
                    .onChange(of: monitor.selectedIncident, initial: true) { _, id in
                        if let id {
                            withAnimation(.easeOut(duration: 0.18)) { scroll.scrollTo(id, anchor: .top) }
                        }
                    }
                }
            }
            Text("仅在本机保留最近 50 条记录。系统可能隐藏部分进程，活跃进程只供排查参考。")
                .font(.system(size: 11.5)).foregroundStyle(Palette.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineSpacing(2).padding(.horizontal, 4)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func incident(_ event: Incident) -> some View {
        let isOpen = monitor.selectedIncident == event.id
        return VStack(alignment: .leading, spacing: 11) {
            Button {
                monitor.selectedIncident = isOpen ? nil : event.id
            } label: {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        StatusDot(color: event.finding.metric == .read ? Palette.readLine : Palette.writeLine)
                        Text(event.finding.title).font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Text(event.date.formatted(.dateTime.month().day().hour().minute()))
                            .numeric(size: 11).foregroundStyle(Palette.muted)
                        Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.muted)
                    }
                    Text(event.finding.description(archived: true)).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                    if let process = event.process, process.hasValidAmount,
                       event.context != nil || process.ranking == .growth {
                        HStack(spacing: 5) {
                            Text("同期\(process.ranking.rawValue)较高")
                            Text(process.name).lineLimit(1).truncationMode(.middle)
                                .foregroundStyle(.primary).fontWeight(.medium)
                            Spacer(minLength: 0)
                            Text(process.amount).numeric(size: 11.5).fixedSize()
                        }.font(.system(size: 11.5)).foregroundStyle(Palette.muted)
                            .help("\(process.name) · PID \(String(process.id))")
                    } else {
                        Text("可见数据不足，无法定位相关进程")
                            .font(.system(size: 11.5)).foregroundStyle(Palette.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(isOpen ? "收起详情" : "查看触发前的读写情况")
            if isOpen {
                IncidentDetail(event: event, progress: monitor.progress(for: event))
            }
        }
        .padding(14).tile(13)
    }
}

struct IncidentDetail: View {
    let event: Incident
    let progress: AlertProgress?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            if let rates = event.context {
                HStack {
                    Text("平均读取 \(Quantity(rates.read, rate: true).text)").foregroundStyle(Palette.read)
                    Spacer()
                    Text("平均写入 \(Quantity(rates.write, rate: true).text)").foregroundStyle(Palette.write)
                }
                .font(.system(size: 11.5, weight: .medium))
            }
            if let trace = event.trace {
                ArchivedChart(id: event.id, trace: trace).equatable()
                    .frame(height: 92)
            }
            if let progress, progress.seconds >= 1 { FollowUpRow(progress: progress) }
            HStack(spacing: 5) {
                StatusDot(color: event.pressure.color)
                Text("当时内存压力\(event.pressure.rawValue)")
                Spacer()
                Text("Swap 占用 \(Quantity(event.swapUsed).text)")
            }
            Text(event.finding.metric.tip)
                .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Palette.muted)
        .font(.system(size: 11.5))
    }
}

private struct ArchivedChart: View, Equatable {
    let id: UUID
    let trace: Trace

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }

    var body: some View {
        TrafficChart(window: ActivityWindow(samples: trace.samples[...], seconds: trace.seconds), archived: true)
    }
}

private struct FollowUpRow: View {
    let progress: AlertProgress

    var body: some View {
        let count = progress.metric == .operations
        let amount = count ? "\(Int(progress.amount).formatted()) 次" : Quantity(progress.amount).text
        let peak = count ? "\(Int(progress.peak).formatted()) 次/秒" : Quantity(progress.peak, rate: true).text
        let label = switch progress.metric {
        case .read: "累计读取"
        case .write: "累计写入"
        case .operations: "读写次数"
        case .swap: "估算换出"
        }
        return HStack(spacing: 0) {
            stat("触发后监测", progress.elapsed)
            Divider().frame(height: 23)
            stat(label, amount)
            Divider().frame(height: 23)
            stat("采样峰值", peak)
        }
        .padding(.vertical, 8)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 9))
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Text(title).font(.system(size: 10.5))
            Text(value).numeric(size: 12, weight: .semibold).foregroundStyle(Color.primary)
                .lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
    }
}

private extension AlertProgress {
    var elapsed: String {
        let t = Int(seconds.rounded())
        if t >= 3600 { return "\(t / 3600) 时 \(t % 3600 / 60) 分" }
        if t >= 60 { return "\(t / 60) 分 \(t % 60) 秒" }
        return "\(t) 秒"
    }
}
