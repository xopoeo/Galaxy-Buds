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

    private let noiseModes: [NoiseMode] = [.anc, .off, .ambient]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    header
                    hero
                    if bluetooth.showControls {
                        noiseCard
                        ControlStatusCard(bluetooth: bluetooth)
                    }
                    footer
                }
                .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 28)
                .frame(maxWidth: 580).frame(maxWidth: .infinity)
            }
            .screen()
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    // MARK: 顶部

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Galaxy Buds FE").font(.largeTitle.bold())
                StatusPill(
                    text: bluetooth.state == .poweredOn ? bluetooth.connectionSummary : bluetooth.radioStatus,
                    color: bluetooth.levels.isEmpty ? .secondary : Theme.good,
                    busy: bluetooth.scanning || bluetooth.reading
                )
            }
            Spacer()
            Button(action: bluetooth.refresh) {
                Image(systemName: "arrow.clockwise").font(.headline).frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.10), in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(bluetooth.state != .poweredOn || bluetooth.reading || bluetooth.link == .closing)
            .accessibilityLabel("刷新电量")
        }
        .padding(.top, 12)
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
        VStack(spacing: 20) {
            ZStack {
                Circle().fill(Theme.accent.opacity(0.35)).frame(width: 180, height: 180).blur(radius: 50)
                Image("BudsFE")
                    .resizable().scaledToFit()
                    .frame(maxWidth: 230, maxHeight: 140)
                    .accessibilityHidden(true)
            }
            let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(spacing: 10))
            if let remaining = remainingText {
                Label(remaining, systemImage: "clock")
                    .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
            }
            layout {
                BatteryRing(title: "左耳", symbol: "earbuds", value: bluetooth.levels[.left],
                            source: bluetooth.batterySource[.left], charging: bluetooth.isCharging(.left))
                BatteryRing(title: "右耳", symbol: "earbuds", value: bluetooth.levels[.right],
                            source: bluetooth.batterySource[.right], charging: bluetooth.isCharging(.right))
                BatteryRing(title: "充电盒", symbol: "earbuds.case", value: bluetooth.levels[.chargingCase],
                            source: bluetooth.batterySource[.chargingCase], charging: bluetooth.isCharging(.chargingCase))
            }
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
            HStack(spacing: 10) {
                ForEach(noiseModes) { mode in
                    OptionTile(title: mode.zhTitle, symbol: mode.zhSymbol, selected: bluetooth.settings.noise == mode) {
                        bluetooth.send(.noise(mode)) { $0.noise = mode }
                    }
                }
            }
            if bluetooth.settings.noise == .anc {
                ChoiceBar(title: "降噪强度", options: ["低", "高"], selection: bluetooth.settings.ancLevel) { level in
                    bluetooth.send(.ancLevel(level)) { $0.ancLevel = level }
                }
            } else if bluetooth.settings.noise == .ambient {
                ChoiceBar(title: "环境音量", options: ["弱", "中", "强"], selection: bluetooth.settings.ambientLevel) { level in
                    bluetooth.send(.ambientLevel(level)) { $0.ambientLevel = level }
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
                Text("电量读取于 \(date.formatted(.dateTime.hour().minute()))")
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
