import DiskCore
import Foundation

enum MenuLayout: String, CaseIterable, Codable, Sendable {
    case stacked, inline, read, write, combined, activity, capacity, icon

    var title: String {
        switch self {
        case .stacked: "双行读写"
        case .inline: "横排读写"
        case .read: "只看读取"
        case .write: "只看写入"
        case .combined: "读写合计"
        case .activity: "活动图"
        case .capacity: "磁盘占用"
        case .icon: "仅图标"
        }
    }

    var hint: String {
        switch self {
        case .stacked: "上读下写。K、M、G 分别表示 KB/s、MB/s、GB/s。"
        case .inline: "左侧是读取，右侧是写入。用较大的字号横向显示。"
        case .read: "仅显示读取速度。其他检测仍按原设置运行。"
        case .write: "仅显示写入速度。其他检测仍按原设置运行。"
        case .combined: "I/O 是当前读取速度和写入速度之和。"
        case .activity: "最近 30 秒，上方是读取，下方是写入。两行共用同一刻度。"
        case .capacity: "显示安装 macOS 的磁盘用了多少空间。点开面板可查看剩余容量。"
        case .icon: "仅显示磁盘图标。把指针移到图标上可查看实时速度。"
        }
    }
}

enum DiskSymbol: String, CaseIterable, Codable, Sendable {
    case drive, platter, stack

    var title: String {
        switch self {
        case .drive: "硬盘"
        case .platter: "盘片"
        case .stack: "叠盘"
        }
    }
}

enum RateLabels: String, CaseIterable, Codable, Sendable {
    case chinese, latin

    var read: String { self == .chinese ? "读" : "R" }
    var write: String { self == .chinese ? "写" : "W" }
}

struct MenuStyle: Codable, Equatable, Sendable {
    var layout: MenuLayout = .stacked
    var symbol: DiskSymbol = .drive
    var labels: RateLabels = .chinese
    var colored = false

    func withLayout(_ layout: MenuLayout) -> Self {
        var result = self
        result.layout = layout
        return result
    }
}

extension MenuStyle {
    // An unfamiliar option from a newer version must not reset alert preferences.
    init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        layout = (try? values.decode(MenuLayout.self, forKey: .layout)) ?? .stacked
        symbol = (try? values.decode(DiskSymbol.self, forKey: .symbol)) ?? .drive
        labels = (try? values.decode(RateLabels.self, forKey: .labels)) ?? .chinese
        colored = (try? values.decode(Bool.self, forKey: .colored)) ?? false
    }
}

/// Only store data the selected layout actually draws. Identical displays
/// don't need a new layer or bitmap, even as other counters change.
struct MenuDisplay: Equatable, Sendable {
    enum Value: Equatable, Sendable {
        case pair(String, String)
        case single(String)
        case history([Column])
        case used(Int?)
        case icon
    }

    struct Column: Equatable, Sendable {
        let read: Int
        let write: Int
    }

    let style: MenuStyle
    let value: Value
    let badge: Bool

    init(style: MenuStyle, rates: Rates?, capacity: Capacity?, samples: ArraySlice<Sample> = [], badge: Bool = false) {
        self.style = style
        self.badge = badge
        switch style.layout {
        case .stacked, .inline:
            value = .pair(Quantity.menu(rates?.read), Quantity.menu(rates?.write))
        case .read:
            value = .single(Quantity.menu(rates?.read))
        case .write:
            value = .single(Quantity.menu(rates?.write))
        case .combined:
            value = .single(Quantity.menu(rates.map { $0.read + $0.write }))
        case .activity:
            value = .history(rates == nil ? [] : Self.history(samples))
        case .capacity:
            value = .used(capacity.map { Int(($0.fraction * 100).rounded()) })
        case .icon:
            value = .icon
        }
    }

    // One 2-second column per existing background tick. Weight by elapsed
    // time so opening the popover doesn't double the scrolling speed.
    static let columnCount = 15

    private static func history(_ samples: ArraySlice<Sample>) -> [Column] {
        guard let end = samples.last?.time else { return [] }
        let start = end - Double(columnCount * 2)
        var bins = Array(repeating: (read: 0.0, write: 0.0, time: 0.0), count: columnCount)
        for item in samples.reversed() {
            if item.time <= start { break }
            guard let rates = item.disk else { continue }
            let left = max(0, item.time - item.duration - start)
            let right = item.time - start
            let from = Int(left / 2)
            let to = min(columnCount, Int(ceil(right / 2)))
            guard from < to else { continue }
            for i in from..<to {
                let dt = min(right, Double(i + 1) * 2) - max(left, Double(i) * 2)
                bins[i].read += rates.read * dt
                bins[i].write += rates.write * dt
                bins[i].time += dt
            }
        }
        var peak = 1.0
        for i in bins.indices where bins[i].time > 0 {
            bins[i].read /= bins[i].time
            bins[i].write /= bins[i].time
            peak = max(peak, bins[i].read, bins[i].write)
        }
        func height(_ rate: Double) -> Int {
            rate > 0 ? max(1, Int((rate / peak * 8).rounded())) : 0
        }
        return bins.map { Column(read: height($0.read), write: height($0.write)) }
    }
}
