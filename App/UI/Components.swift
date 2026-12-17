import SwiftUI

// MARK: 按钮

struct PillButtonStyle: ButtonStyle {
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        PillLabel(label: configuration.label, prominent: prominent, pressed: configuration.isPressed)
    }

    private struct PillLabel<Label: View>: View {
        let label: Label
        let prominent: Bool
        let pressed: Bool
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            label
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(prominent ? Color.white : Color.primary)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(prominent ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Color.primary.opacity(0.12)), in: Capsule())
                .opacity(enabled ? (pressed ? 0.7 : 1) : 0.4)
        }
    }
}

// MARK: 电量环

struct BatteryRing: View {
    let title: String
    let symbol: String
    let value: Int?
    var source: String?
    var tint = Theme.accent2
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var charging = false
    /// 手动刷新后等新结果：没有电量时显示“读取中”。
    var waiting = false
    private var ringStroke: StrokeStyle {
        if ring == "ticks" { return StrokeStyle(lineWidth: 8, lineCap: .butt, dash: [3, 2]) }
        return StrokeStyle(lineWidth: ring == "fine" ? 3 : 7, lineCap: .round)
    }
    var saving = false
    @AppStorage("ring18") private var ring = "classic"

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.10), style: ringStroke)
                if let value, value > 0 {
                    let color = value <= 15 ? Theme.danger : (value <= 30 ? Theme.warning : (value >= 80 ? Theme.good : tint))
                    Circle()
                        .trim(from: 0, to: CGFloat(value) / 100)
                        .stroke(AngularGradient(colors: [color.opacity(0.55), color, color], center: .center),
                                style: ringStroke)
                        .rotationEffect(.degrees(-90))
                        .animation(reduceMotion || saving ? nil : .smooth, value: value)
                        .modifier(ChargingPulse(enabled: charging && !reduceMotion && !saving))
                    if charging && !reduceMotion && !saving {
                        Circle().trim(from: 0, to: 0.09)
                            .stroke(.white.opacity(0.8), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .modifier(ChargeSweep())
                            .mask(Circle().trim(from: 0, to: CGFloat(value)/100).stroke(lineWidth: 9).rotationEffect(.degrees(-90)))
                    }
                }
                if let value {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text("\(value)").font(.system(.title2, design: .rounded, weight: .bold))
                        Text("%").font(.caption.bold()).foregroundStyle(.secondary)
                    }
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
                    .padding(.horizontal, 8)
                    .contentTransition(.numericText())
                } else {
                    Text("—").font(.title3.weight(.medium)).foregroundStyle(.secondary)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 90)
            HStack(spacing: 4) {
                Image(systemName: charging ? "bolt.fill" : symbol)
                    .font(.caption2).foregroundStyle(charging ? Theme.good : Color.secondary)
                    .accessibilityHidden(true)
                Text(title).font(.footnote.weight(.medium))
            }
            if charging || source != nil || (value == nil && !waiting) {
                Text(charging ? "充电中" : (source ?? "暂无读数"))
                    .font(.caption2).foregroundStyle(charging ? Theme.good : Color.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: 选项

/// 带图标的大块选项，用于噪声模式和均衡器预设。
struct OptionTile: View {
    let title: String
    let symbol: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.title2)
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(selected ? Color.white : Color.primary)
            .frame(maxWidth: .infinity, minHeight: 78)
            .background {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(selected ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Color.primary.opacity(0.07)))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Color.primary.opacity(selected ? 0 : 0.08), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// 一行内的几个分段选项（强度等）。
struct ChoiceBar: View {
    let title: String
    let options: [String]
    let selection: Int
    let action: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                ForEach(options.indices, id: \.self) { index in
                    Button { action(index) } label: {
                        Text(options[index])
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(selection == index ? Color.white : Color.primary)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background {
                                Capsule().fill(selection == index ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Color.primary.opacity(0.08)))
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: 开关行

struct ToggleRow: View {
    let title: String
    var subtitle: String?
    let symbol: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.accent2)
                .frame(width: 34, height: 34)
                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn).labelsHidden().tint(Theme.accent)
        }
        .padding(.vertical, 4)
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            .textCase(nil).padding(.horizontal, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: 控制状态卡片

/// 显示控制通道是否可用，以及不可用的具体原因。所有需要发送命令的页面都放一张。
struct ControlStatusCard: View {
    @ObservedObject var bluetooth: BluetoothMonitor

    var body: some View {
        if bluetooth.canControl {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.good)
                Text(bluetooth.controlMessage ?? "控制通道已就绪。耳机不会回报状态，界面显示的是上次发送的值。")
                    .font(.footnote).foregroundStyle(.secondary)
            }.card(padding: 14)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Label("控制暂不可用", systemImage: "lock.fill")
                    .font(.headline).foregroundStyle(Theme.warning)
                Text(bluetooth.controlMessage ?? bluetooth.controlUnavailableReason)
                    .font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button {
                        bluetooth.probeControlChannel()
                    } label: {
                        HStack(spacing: 6) {
                            if bluetooth.probing { ProgressView().controlSize(.small).tint(.white) }
                            Text(bluetooth.probing ? "探测中…" : "检测控制通道")
                        }
                    }
                    .buttonStyle(PillButtonStyle(prominent: true))
                    .disabled(bluetooth.state != .poweredOn || bluetooth.probing || bluetooth.reading)
                }
            }.card()
        }
    }
}

private struct ChargingPulse: ViewModifier {
    let enabled: Bool
    @State private var bright = false
    func body(content: Content) -> some View {
        content.opacity(enabled && bright ? 0.60 : 1)
            .task(id: enabled) {
                bright = false
                guard enabled, !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
                for _ in 0..<4 {
                    guard !Task.isCancelled else { return }
                    withAnimation(.easeInOut(duration: 0.8)) { bright.toggle() }
                    do { try await Task.sleep(nanoseconds: 800_000_000) } catch { return }
                }
            }
    }
}

private struct ChargeSweep: ViewModifier {
    @State private var turn = false
    func body(content: Content) -> some View {
        content.rotationEffect(.degrees(turn ? 360 : 0)).opacity(turn ? 0 : 1)
            .onAppear {
                withAnimation(.linear(duration: 1.4).repeatCount(2, autoreverses: false)) { turn = true }
            }
    }
}
