import SwiftUI

private enum TimeUnit: String, CaseIterable { case minutes = "分钟", hours = "小时" }

private struct RangeInput: Equatable {
    var text: String
    var unit: TimeUnit

    init(_ range: RangeChoice) {
        unit = range.minutes.isMultiple(of: 60) ? .hours : .minutes
        text = String(range.minutes / (unit == .hours ? 60 : 1))
    }

    var choice: RangeChoice? {
        guard let value = Int(text), (1...1440).contains(value) else { return nil }
        return RangeChoice(rawValue: value * (unit == .hours ? 3600 : 60))
    }
}

struct TimeRangesView: View {
    let monitor: Monitor
    @State private var inputs: [RangeInput]
    @State private var confirming = false
    @State private var cleared = false

    init(monitor: Monitor) {
        self.monitor = monitor
        _inputs = State(initialValue: monitor.preferences.shortcuts.map(RangeInput.init))
    }

    private var choices: [RangeChoice] { inputs.compactMap(\.choice) }

    private var validation: String? {
        if choices.count != 3 { return "请输入 1–1440 分钟或 1–24 小时的整数。" }
        if Set(choices).count != 3 { return "请为三个按钮选择不同的时长。" }
        return nil
    }

    private func apply() {
        guard validation == nil, choices != monitor.preferences.shortcuts else { return }
        monitor.preferences.setShortcuts(choices)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 11) {
                VStack(alignment: .leading, spacing: 13) {
                    HStack {
                        Text("快捷时段").font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Button("恢复默认") {
                            inputs = RangeChoice.defaults.map(RangeInput.init)
                            apply()
                        }
                        .buttonStyle(.link)
                        .disabled(inputs == RangeChoice.defaults.map(RangeInput.init)
                                  && monitor.preferences.shortcuts == RangeChoice.defaults)
                    }
                    Text("设置曲线下方的三个按钮。进程累计页也能用这些时段，另有 24 小时和自选起止时间。")
                        .font(.system(size: 11.5)).foregroundStyle(Palette.muted)
                        .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 7) {
                        Text("快速填入").foregroundStyle(Palette.muted)
                        Spacer()
                        preset("日常", minutes: [1, 5, 60])
                        preset("半天", minutes: [10, 60, 720])
                        preset("全天", minutes: [5, 60, 1440])
                    }
                    ForEach(inputs.indices, id: \.self) { index in
                        editor(at: index)
                    }
                    Divider()
                    HStack(spacing: 6) {
                        if let validation {
                            Text(validation).foregroundStyle(Palette.write)
                        } else {
                            Text(choices.map(\.label).joined(separator: "  ·  "))
                                .foregroundStyle(Palette.muted).lineLimit(1).minimumScaleFactor(0.85)
                        }
                        Spacer(minLength: 0)
                        Button(choices == monitor.preferences.shortcuts ? "已应用" : "应用") { apply() }
                            .buttonStyle(.borderedProminent).controlSize(.regular)
                            .disabled(validation != nil || choices == monitor.preferences.shortcuts)
                    }
                    .frame(minHeight: 26)
                }
                .padding(16).tile()
                VStack(alignment: .leading, spacing: 11) {
                    Toggle(isOn: Binding(get: { monitor.preferences.saveHistory != false },
                                         set: { monitor.preferences.saveHistory = $0 })) {
                        Text("退出后保留记录").font(.system(size: 13, weight: .medium))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .toggleStyle(.switch).controlSize(.small)
                    Text(monitor.preferences.saveHistory == false
                         ? "仅在本次运行期间保留最近 24 小时的曲线和进程读写。已关闭本地保存。"
                         : "仅在本机保存最近 24 小时的曲线、进程名、PID 和读写量。关闭后会删除已保存的副本，退出时清空内存中的记录。")
                        .font(.system(size: 11.5)).foregroundStyle(Palette.muted)
                        .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    if let message = monitor.storageMessage {
                        Text(message).foregroundStyle(Palette.write)
                    }
                    Divider()
                    HStack {
                        Button("清空曲线和进程累计", role: .destructive) { confirming = true }
                            .buttonStyle(.plain).foregroundStyle(.red)
                            .confirmationDialog("清空曲线和进程累计？", isPresented: $confirming,
                                                titleVisibility: .visible) {
                                Button("清空记录", role: .destructive) {
                                    monitor.clearActivity()
                                    cleared = true
                                }
                                Button("取消", role: .cancel) {}
                            } message: {
                                Text("将删除本地保存和内存中的曲线、进程累计。异常记录和本次累计量会保留。")
                            }
                        Spacer()
                        if cleared { Text("已重新开始记录").foregroundStyle(Palette.muted) }
                    }
                }
                .padding(16).tile()
            }
            .font(.system(size: 12)).padding(.bottom, 5)
        }
        .scrollIndicators(.hidden)
    }

    private func preset(_ title: String, minutes: [Int]) -> some View {
        let options = minutes.compactMap { RangeChoice(rawValue: $0 * 60) }
        let selected = choices == options
        return Button {
            inputs = options.map(RangeInput.init)
        } label: {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .frame(width: 56, height: 25)
                .foregroundStyle(selected ? Palette.accent : Palette.muted)
                .background(selected ? Palette.accent.opacity(0.1) : Palette.surface,
                            in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .help(options.map(\.label).joined(separator: " · "))
    }

    private func editor(at index: Int) -> some View {
        let label = ["左侧", "中间", "右侧"][index]
        let input = $inputs[index]
        return HStack(spacing: 9) {
            Text(label).font(.system(size: 12.5, weight: .medium))
            Spacer(minLength: 5)
            TextField("时长", text: input.text)
                .multilineTextAlignment(.trailing)
                .textFieldStyle(.plain).numeric(size: 14, weight: .semibold)
                .padding(.horizontal, 11)
                .frame(width: 76, height: 31)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel("\(label)时长")
                .onSubmit { apply() }
            Stepper("\(label)时长", value: Binding(
                get: { max(1, min(inputs[index].unit == .hours ? 24 : 1440, Int(inputs[index].text) ?? 1)) },
                set: { inputs[index].text = String($0) }
            ), in: 1...(inputs[index].unit == .hours ? 24 : 1440))
            .labelsHidden().controlSize(.small)
            Segments(values: TimeUnit.allCases, selection: input.unit, width: 52, height: 30) { $0.rawValue }
        }
    }
}
