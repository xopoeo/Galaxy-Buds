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
                .foregroundStyle(.white)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(prominent ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Color.white.opacity(0.12)), in: Capsule())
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

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.10), lineWidth: 6)
                if let value, value > 0 {
                    let color = value < 15 ? Theme.batteryColor(value) : tint
                    Circle()
                        .trim(from: 0, to: CGFloat(value) / 100)
                        .stroke(AngularGradient(colors: [color.opacity(0.55), color, color], center: .center),
                                style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(reduceMotion ? nil : .smooth, value: value)
                }
                VStack(spacing: 2) {
                    Image(systemName: charging ? "bolt.fill" : symbol).font(.caption2)
                        .foregroundStyle(charging ? Theme.accent2 : .secondary)
                    Text(value.map { "\($0)%" } ?? "--")
                        .font(.system(.title3, design: .rounded, weight: .bold)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 6)
                        .contentTransition(.numericText())
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 98)
            VStack(spacing: 2) {
                Text(title).font(.footnote.weight(.medium))
                Text(value == nil ? "暂无读数" : (charging ? "充电中" : (source ?? " ")))
                    .font(.caption2).foregroundStyle(charging ? Theme.accent2 : .secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: 充电盒电量条

/// 充电盒单独一行：图标、名称、百分比和一条进度条。
struct CaseBatteryRow: View {
    let value: Int?
    var charging = false

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: charging ? "bolt.fill" : "earbuds.case")
                .font(.title3)
                .foregroundStyle(charging ? Theme.accent2 : .secondary)
                .frame(width: 44, height: 44)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("充电盒").font(.subheadline.weight(.medium))
                    if charging {
                        Text("充电中").font(.caption).foregroundStyle(Theme.accent2)
                    }
                    Spacer()
                    Text(value.map { "\($0)%" } ?? "暂无读数")
                        .font(value == nil ? .subheadline : .headline.bold())
                        .foregroundStyle(value == nil ? .secondary : .primary)
                        .monospacedDigit()
                }
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.10))
                        if let value, value > 0 {
                            Capsule().fill(Theme.batteryColor(value).gradient)
                                .frame(width: proxy.size.width * CGFloat(value) / 100)
                        }
                    }
                }
                .frame(height: 8)
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: 状态胶囊

struct StatusPill: View {
    let text: String
    var color: Color = Theme.accent2
    var busy = false

    var body: some View {
        HStack(spacing: 6) {
            if busy {
                ProgressView().controlSize(.mini)
            } else {
                Circle().fill(color).frame(width: 7, height: 7)
            }
            Text(text).font(.footnote.weight(.medium)).lineLimit(1)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Color.white.opacity(0.08), in: Capsule())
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
                    .fill(selected ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Color.white.opacity(0.07)))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Color.white.opacity(selected ? 0 : 0.08), lineWidth: 1)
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
                                Capsule().fill(selection == index ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Color.white.opacity(0.08)))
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
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
