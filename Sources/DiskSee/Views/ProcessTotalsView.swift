import DiskCore
import SwiftUI

enum ProcessSort: String, CaseIterable {
    case total = "读写合计", read = "读取", write = "写入"

    func bytes(_ row: ProcessUsage) -> Double {
        switch self {
        case .total: row.total
        case .read: row.read
        case .write: row.write
        }
    }
}

/// Filter before grouping so a PID search still identifies a single instance.
struct UsageList {
    struct Row: Identifiable {
        enum ID: Hashable { case name(String), instance(ProcessIdentity) }
        let id: ID
        var item: ProcessUsage
        var count = 1
        var subtitle: String {
            count > 1 ? "\(count) 个进程" : "PID \(item.id.pid)"
        }
    }

    let rows: [Row]
    var read = 0.0
    var write = 0.0
    var peak = 1.0
    var count = 0

    init(_ items: [ProcessUsage], search: String, grouped: Bool, sort: ProcessSort) {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        var filtered = [Row]()
        var indices = [String: Int]()
        for item in items where query.isEmpty || item.name.localizedCaseInsensitiveContains(query)
            || String(item.id.pid).contains(query) {
            read += item.read
            write += item.write
            count += 1
            if grouped, let i = indices[item.name] {
                filtered[i].item.read += item.read
                filtered[i].item.write += item.write
                filtered[i].count += 1
            } else {
                if grouped { indices[item.name] = filtered.count }
                filtered.append(Row(id: grouped ? .name(item.name) : .instance(item.id), item: item))
            }
        }
        for row in filtered { peak = max(peak, row.item.read, row.item.write) }
        rows = filtered.sorted {
            let a = sort.bytes($0.item), b = sort.bytes($1.item)
            if a != b { return a > b }
            if $0.item.name != $1.item.name { return $0.item.name < $1.item.name }
            if $0.item.id.pid != $1.item.id.pid { return $0.item.id.pid < $1.item.id.pid }
            return $0.item.id.start < $1.item.id.start
        }
    }
}

struct ProcessTotalsView: View {
    let monitor: Monitor
    @State private var search = ""
    @State private var grouped = false
    @State private var sort = ProcessSort.write

    private var range: Binding<RangeChoice?> {
        Binding {
            if case .recent(let value) = monitor.processPeriod { return value }
            return nil
        } set: { choice in
            if let choice {
                monitor.processPeriod = .recent(choice)
            } else if case .recent = monitor.processPeriod {
                let end = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970 / 60) * 60)
                monitor.processPeriod = .custom(start: end.addingTimeInterval(-3600), end: end)
            }
        }
    }

    var body: some View {
        let report = monitor.report
        let list = UsageList(report?.rows ?? [], search: search, grouped: grouped, sort: sort)
        let values = monitor.reportRanges.map(Optional.some) + [nil]
        return VStack(spacing: 10) {
            Segments(values: values, selection: range, width: 348 / CGFloat(values.count), height: 30) {
                $0?.label ?? "自选"
            }
            if case .custom(let start, let end) = monitor.processPeriod {
                DateFields(monitor: monitor, start: start, end: end)
            }
            summary(list, report: report)
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Palette.muted)
                    TextField("搜索进程名称或 PID", text: $search)
                        .textFieldStyle(.plain)
                    if !search.isEmpty {
                        Button { search = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.muted)
                        }.buttonStyle(.plain).accessibilityLabel("清空搜索")
                    }
                }
                .padding(.horizontal, 11).frame(height: 31).tile(10)
                Toggle("合并同名", isOn: $grouped)
                    .toggleStyle(.switch).controlSize(.mini)
                    .help("合并进程名相同的记录，不同名称的辅助进程仍单独显示。")
            }
            .font(.system(size: 12))
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    sortButton(.total)
                    Spacer(minLength: 1)
                    sortButton(.read).frame(width: 80, alignment: .trailing)
                    sortButton(.write).frame(width: 80, alignment: .trailing)
                }
                .frame(height: 35).padding(.horizontal, 13)
                Divider()
                if list.rows.isEmpty {
                    empty(report)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(list.rows) { row in
                                UsageRow(row: row, maximum: list.peak)
                            }
                        }
                    }
                    .id(ListPosition(sort: sort, group: grouped, query: search))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .tile()
            Text(report?.excludedInvalidIO == true
                 ? "已跳过异常计数，所选时段的累计量可能偏低。"
                 : "仅统计可见进程，含已退出的进程。时段边界按分钟估算。")
                .font(.system(size: 11)).foregroundStyle(Palette.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 3).fixedSize(horizontal: false, vertical: true)
        }
    }

    private struct ListPosition: Hashable {
        let sort: ProcessSort
        let group: Bool
        let query: String
    }

    private func sortButton(_ key: ProcessSort) -> some View {
        let color = key == .read ? Palette.read : key == .write ? Palette.write : Palette.accent
        return Button { sort = key } label: {
            HStack(spacing: 4) {
                Text(key == .total ? "进程 · 合计" : key.rawValue)
                if sort == key { Image(systemName: "line.3.horizontal.decrease").font(.system(size: 10, weight: .bold)) }
            }
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(sort == key ? color : Palette.muted)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("按\(key.rawValue)从高到低排序")
        .accessibilityAddTraits(sort == key ? [.isSelected] : [])
        .help("按\(key.rawValue)从高到低排序")
    }

    private func summary(_ list: UsageList, report: ProcessReport?) -> some View {
        let available = (report?.observed ?? 0) > 0
        return VStack(spacing: 11) {
            HStack(spacing: 0) {
                amount("累计读取", bytes: available ? list.read : nil, tint: Palette.read)
                Divider().frame(height: 38)
                amount("累计写入", bytes: available ? list.write : nil, tint: Palette.write)
                    .padding(.leading, 20)
            }
            HStack(spacing: 4) {
                Image(systemName: "clock")
                Text(report.map { "已记录 " + observedTime($0.observed) } ?? "正在汇总…")
                Spacer()
                Text("\(search.isEmpty ? "" : "匹配 ")\(list.count) 个进程")
            }
            .font(.system(size: 11)).foregroundStyle(Palette.muted)
        }
        .padding(.horizontal, 16).padding(.vertical, 12).tile()
        .help("按所选时间和搜索结果计算。电脑休眠、DiskSee 退出或系统未提供数据的时间不计入。")
    }

    private func amount(_ title: String, bytes: Double?, tint: Color) -> some View {
        let q = Quantity(bytes)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                StatusDot(color: tint)
                Text(title).font(.system(size: 11.5, weight: .semibold))
            }.foregroundStyle(tint)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(q.number).numeric(size: 23, weight: .semibold)
                Text(q.unit).numeric(size: 12).foregroundStyle(Palette.muted)
            }
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func empty(_ report: ProcessReport?) -> some View {
        VStack(spacing: 7) {
            Image(systemName: search.isEmpty ? "clock" : "magnifyingglass").font(.system(size: 21))
            if report == nil {
                Text("正在汇总…")
            } else if !search.isEmpty {
                Text("没有匹配的进程")
            } else if report?.observed == 0 {
                Text(range.wrappedValue == nil ? "所选时段没有记录" : "正在等待首个进程样本…")
            } else {
                Text("这个时段没有可见的进程读写")
            }
        }
        .font(.system(size: 12)).foregroundStyle(Palette.muted)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct DateFields: View {
    let monitor: Monitor
    let start: Date
    let end: Date

    var body: some View {
        let now = max(Date(), end)
        let lower = min(now.addingTimeInterval(-86400), start)
        return HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 4) {
                Text("自选时段").fontWeight(.semibold)
                Text("最近 24 小时内").foregroundStyle(Palette.muted).font(.system(size: 11))
            }
            Spacer(minLength: 2)
            VStack(spacing: 6) {
                DatePicker("开始", selection: Binding(get: { start }, set: {
                    monitor.processPeriod = .custom(start: $0, end: end)
                }), in: lower...end.addingTimeInterval(-60), displayedComponents: [.date, .hourAndMinute])
                DatePicker("结束", selection: Binding(get: { end }, set: {
                    monitor.processPeriod = .custom(start: start, end: $0)
                }), in: start.addingTimeInterval(60)...now, displayedComponents: [.date, .hourAndMinute])
            }
        }
        .datePickerStyle(.field).controlSize(.small)
        .font(.system(size: 12)).padding(.horizontal, 13).padding(.vertical, 9).tile(12)
    }
}

private struct UsageRow: View {
    let row: UsageList.Row
    let maximum: Double

    var body: some View {
        let item = row.item
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name).font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1).truncationMode(.middle)
                Text("\(row.subtitle) · \(Quantity(item.total).text)")
                    .numeric(size: 10).foregroundStyle(Palette.muted)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            amount(item.read, tint: Palette.readLine)
            amount(item.write, tint: Palette.writeLine)
        }
        .frame(height: 46)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.stroke).frame(height: 0.5) }
        .contentShape(Rectangle())
        .help("\(item.name) · \(row.subtitle)\n读取 \(Quantity(item.read).text) · 写入 \(Quantity(item.write).text)")
        .contextMenu {
            Button("复制进程和累计读写量") {
                let text = "\(item.name) · \(row.subtitle)  读取 \(Quantity(item.read).text)  写入 \(Quantity(item.write).text)"
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
        }
        .padding(.horizontal, 13)
    }

    private func amount(_ bytes: Double, tint: Color) -> some View {
        VStack(alignment: .trailing, spacing: 6) {
            Text(Quantity(bytes).text).numeric(size: 12, weight: .medium).lineLimit(1)
            Capsule().fill(tint.opacity(0.12)).frame(width: 66, height: 3)
                .overlay(alignment: .leading) {
                    Capsule().fill(tint).frame(width: bytes > 0 ? max(2, 66 * bytes / maximum) : 0, height: 3)
                }
        }
        .frame(width: 80, alignment: .trailing)
    }
}
