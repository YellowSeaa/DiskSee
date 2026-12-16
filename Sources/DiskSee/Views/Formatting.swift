import DiskCore
import Foundation

struct Quantity: Sendable {
    let number: String
    let unit: String
    var text: String { unit.isEmpty ? number : "\(number) \(unit)" }

    init(_ bytes: Double?, rate: Bool = false) {
        guard let bytes, bytes.isFinite else {
            number = "—"
            unit = ""
            return
        }
        let options = ["B", "KB", "MB", "GB", "TB", "PB"]
        var scaled = max(bytes, 0)
        var index = 0
        while scaled >= 999.5, index < options.count - 1 {
            index += 1
            scaled /= 1000
        }
        if bytes == 0, rate { index = 1 }
        let digits = index == 0 || scaled >= 99.95 || scaled == 0 ? 0 : scaled < 9.995 ? 2 : 1
        number = String(format: "%.*f", digits, scaled)
        unit = options[index] + (rate ? "/s" : "")
    }

    static func menu(_ bytes: Double?) -> String {
        guard let bytes, bytes.isFinite, bytes >= 0 else { return "—" }
        if bytes < 1 { return "0K" }
        var scaled = bytes
        for unit in ["B", "K", "M", "G", "T", "P"] {
            if scaled < 999.5 {
                return String(format: scaled < 9.95 && unit != "B" ? "%.1f" : "%.0f", scaled) + unit
            }
            scaled /= 1000
        }
        return "999P"
    }
}

extension Finding {
    var title: String {
        switch metric {
        case .operations: "磁盘访问频繁"
        case .swap: reason == .growth ? "Swap 增长较快" : "内存频繁换出"
        case .read, .write:
            switch reason {
            case .aboveBaseline: "\(metric.rawValue)速度突增"
            case .amount: "\(metric.rawValue)量较大"
            default: "持续高速\(metric.rawValue)"
            }
        }
    }

    var detail: String { description(archived: false) }

    func description(archived: Bool) -> String {
        let when = archived ? "触发前" : "近"
        let speed = Quantity(value, rate: true).text
        switch reason {
        case .growth:
            return "\(when) 5 分钟内，Swap 占用增加了 \(Quantity(value).text)"
        case .amount:
            return "\(when) 5 分钟内累计\(metric.rawValue) \(Quantity(value).text)"
        case .aboveBaseline:
            return "\(when) 20 秒平均 \(speed)，此前为 \(Quantity(baseline, rate: true).text)"
        case .sustained:
            if metric == .operations { return "\(when) 20 秒平均每秒 \(Int(value)) 次读写" }
            let verb = metric == .swap ? "换出约" : metric.rawValue
            return "\(when) 20 秒平均\(verb) \(speed)"
        }
    }
}

extension ProcessHit {
    var amount: String {
        let isIO = ranking != .memory && ranking != .growth
        let prefix = ranking == .growth ? "+" : ""
        return prefix + Quantity(value, rate: isIO).text
    }
}

extension Metric {
    var tip: String {
        switch self {
        case .read: "备份、搜索文件和打开大型项目都会增加读取量。请先看看这些任务是否在运行。"
        case .write: "拷贝、下载或同步文件都会增加写入量。如果已经结束，请留意写入速度是否回落。"
        case .operations: "索引和同步大量小文件会让读写次数升高，即使每次传输的数据很少。"
        case .swap: "打开活动监视器的「内存」页，留意占用持续上涨的应用。仅凭 Swap 无法判断是否发生内存泄漏。"
        }
    }
}

func observedTime(_ duration: TimeInterval) -> String {
    let seconds = max(0, Int(duration.rounded()))
    if seconds < 60 { return "\(seconds) 秒" }
    let minutes = seconds / 60
    if minutes < 60 { return "\(minutes) 分" + (seconds % 60 == 0 ? "钟" : " \(seconds % 60) 秒") }
    return "\(minutes / 60) 小时" + (minutes % 60 == 0 ? "" : " \(minutes % 60) 分")
}
