import SwiftUI
import DiskCore

struct HistoryView: View {
    @Bindable var monitor: Monitor
    @State private var confirming = false

    var body: some View {
        VStack(spacing: 12) {
            if monitor.active.isEmpty, monitor.incidents.isEmpty {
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
                            if !monitor.active.isEmpty {
                                VStack(alignment: .leading, spacing: 5) {
                                    Label("当前提醒", systemImage: "exclamationmark.circle.fill")
                                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.write)
                                    ForEach(monitor.active, id: \.metric) { item in
                                        Text(item.detail).font(.system(size: 12.5)).fixedSize(horizontal: false, vertical: true)
                                    }
                                    Button("打开活动监视器 ↗") { monitor.openMonitor?() }
                                        .buttonStyle(.link).font(.system(size: 12))
                                }
                                .frame(maxWidth: .infinity, alignment: .leading).padding(14)
                                .background(Palette.writeLine.opacity(0.1),
                                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            if !monitor.incidents.isEmpty {
                                HStack {
                                    Text("最近记录").font(.system(size: 13, weight: .semibold))
                                    Spacer()
                                    Button("清空") { confirming = true }
                                        .font(.system(size: 12)).buttonStyle(.plain).foregroundStyle(Palette.muted)
                                        .confirmationDialog("清空所有异常记录？", isPresented: $confirming,
                                                            titleVisibility: .visible) {
                                            Button("清空记录", role: .destructive) { monitor.clearHistory() }
                                            Button("取消", role: .cancel) {}
                                        }
                                }.padding(.horizontal, 4)
                                ForEach(monitor.incidents) { event in
                                    incident(event).id(event.id)
                                }
                            }
                        }.padding(.bottom, 4)
                    }.scrollIndicators(.hidden)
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
                    Text(event.finding.detail).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                    if let process = event.process, event.context != nil || process.ranking == .growth {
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
                IncidentDetail(event: event)
            }
        }
        .padding(14).tile(13)
    }
}

struct IncidentDetail: View {
    let event: Incident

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
                TrafficChart(points: trace.samples[...], seconds: trace.seconds, selected: nil,
                             hover: .constant(nil), archived: true)
                    .frame(height: 92)
            }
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
