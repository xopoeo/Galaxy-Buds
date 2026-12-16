import CoreBluetooth
import SwiftUI
import UIKit

extension BluetoothMonitor {
    /// 把一个布尔设置包装成开关绑定：切换时发送命令，写入成功后才记住新值。
    func flag(_ keyPath: WritableKeyPath<ControlSettings, Bool>,
              _ make: @escaping (Bool) -> BudsCommand) -> Binding<Bool> {
        Binding(
            get: { self.settings[keyPath: keyPath] },
            set: { value in self.send(make(value)) { $0[keyPath: keyPath] = value } }
        )
    }
}

struct HomeView: View {
    @ObservedObject var bluetooth: BluetoothMonitor
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var textSize

    /// 当前型号支持的噪声模式，未识别时用最常见的三种。
    private var noiseModes: [NoiseMode] {
        let supported = bluetooth.model.noiseModes
        return [NoiseMode.anc, .off, .ambient, .adaptive].filter { supported.contains($0) }
    }

    /// 档位标签：2 档“低 高”，3 档“弱 中 强”，其他用数字。
    private static func levelOptions(_ count: Int) -> [String] {
        switch count {
        case 2: return ["低", "高"]
        case 3: return ["弱", "中", "强"]
        default: return (1...max(count, 1)).map(String.init)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    hero
                    if bluetooth.controlsVisible {
                        noiseCard
                        ControlStatusCard(bluetooth: bluetooth)
                    }
                    footer
                }
                .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 24)
                .frame(maxWidth: 580).frame(maxWidth: .infinity)
            }
            // 顶部栏固定，内容在它下面滚动。
            .safeAreaInset(edge: .top, spacing: 0) { header }
            .screen()
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    // MARK: 顶部（固定）

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(bluetooth.displayName).font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.6)
                StatusPill(
                    text: bluetooth.state == .poweredOn ? bluetooth.connectionSummary : bluetooth.radioStatus,
                    color: bluetooth.levels.isEmpty ? .secondary : Theme.good,
                    busy: bluetooth.scanning || bluetooth.reading
                )
            }
            Spacer()
            Button(action: bluetooth.refresh) {
                Image(systemName: "arrow.clockwise").font(.headline).frame(width: 42, height: 42)
                    .background(Color.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(bluetooth.state != .poweredOn || bluetooth.reading || bluetooth.link == .closing)
            .accessibilityLabel("刷新电量")
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider().overlay(Color.white.opacity(0.06)) }
    }

    // MARK: 电量

    /// 两只耳机中较短的预计续航。任意一只在充电或数据不足时不显示。
    private var remainingText: String? {
        guard !bluetooth.isCharging(.left), !bluetooth.isCharging(.right) else { return nil }
        let estimates = [BatteryPart.left, .right].compactMap { bluetooth.history.estimatedRemaining($0, now: Date()) }
        guard let seconds = estimates.min() else { return nil }
        let minutes = Int(seconds / 60)
        let text = minutes >= 60 ? "\(minutes / 60) 小时 \(minutes % 60) 分钟" : "\(max(minutes, 1)) 分钟"
        return "预计还能使用约 \(text)"
    }

    private var hero: some View {
        VStack(spacing: 14) {
            // 按型号外形画的耳机插图。
            BudsArt(style: bluetooth.model.style, size: 62)
                .accessibilityHidden(true)
            // 左右耳机并排，充电盒单独放在下面一行。
            let earbuds = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(alignment: .top, spacing: 30))
            earbuds {
                BatteryRing(title: "左耳", symbol: "earbuds", value: bluetooth.levels[.left],
                            source: bluetooth.batterySource[.left], charging: bluetooth.isCharging(.left))
                BatteryRing(title: "右耳", symbol: "earbuds", value: bluetooth.levels[.right],
                            source: bluetooth.batterySource[.right], charging: bluetooth.isCharging(.right))
            }
            .padding(.horizontal, 12)
            if let remaining = remainingText {
                Label(remaining, systemImage: "clock")
                    .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
            }
            CaseBatteryRow(value: bluetooth.levels[.chargingCase], charging: bluetooth.isCharging(.chargingCase))
        }.card()
    }

    // MARK: 噪声控制

    private var noiseCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("噪声控制").font(.headline)
                Spacer()
                if let mode = bluetooth.settings.noise {
                    Text("上次设置：\(mode.zhTitle)").font(.caption).foregroundStyle(.secondary)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: noiseModes.count > 3 ? 2 : max(noiseModes.count, 1)),
                      spacing: 10) {
                ForEach(noiseModes) { mode in
                    OptionTile(title: mode.zhTitle, symbol: mode.zhSymbol, selected: bluetooth.settings.noise == mode) {
                        bluetooth.send(.noise(mode)) { $0.noise = mode }
                    }
                }
            }
            let model = bluetooth.model
            if bluetooth.settings.noise == .anc, model.has(.ancLevel), model.ancLevels > 1 {
                ChoiceBar(title: "降噪强度", options: Self.levelOptions(model.ancLevels), selection: bluetooth.settings.ancLevel) { level in
                    bluetooth.send(.ancLevel(level, levels: model.ancLevels)) { $0.ancLevel = level }
                }
            } else if bluetooth.settings.noise == .ambient, model.has(.ambientLevel), model.ambientLevels > 1 {
                ChoiceBar(title: "环境音量", options: Self.levelOptions(model.ambientLevels), selection: bluetooth.settings.ambientLevel) { level in
                    bluetooth.send(.ambientLevel(level, levels: model.ambientLevels)) { $0.ambientLevel = level }
                }
            }
        }
        .card()
        .disabled(!bluetooth.canControl)
        .opacity(bluetooth.canControl ? 1 : 0.55)
    }

    // MARK: 底部

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let date = bluetooth.lastReading {
                Text("电量读取于 \(date.formatted(.dateTime.hour().minute().second()))")
            }
            Text(bluetooth.status)
            if bluetooth.state == .unauthorized {
                Button("打开系统设置") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }.buttonStyle(PillButtonStyle(prominent: true))
            }
        }
        .font(.footnote).foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6)
    }
}
