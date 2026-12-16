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
                    TimelineView(.periodic(from: .now, by: 30)) { tick in
                        hero(at: tick.date)
                    }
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
            .safeAreaInset(edge: .top, spacing: 0) {
                TimelineView(.periodic(from: .now, by: 30)) { _ in header }
            }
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
                    color: bluetooth.state == .poweredOn && bluetooth.audioRouted ? Theme.good : .secondary,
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
    private func remainingText(at now: Date) -> String? {
        guard !bluetooth.isCharging(.left), !bluetooth.isCharging(.right) else { return nil }
        let present = [BatteryPart.left, .right].filter { bluetooth.levels[$0] != nil }
        let estimates = present.compactMap { bluetooth.history.estimatedRemaining($0, now: now) }
        guard estimates.count == present.count else { return nil }
        guard let seconds = estimates.min() else { return nil }
        let minutes = Int(seconds / 60)
        let text = minutes >= 60 ? "\(minutes / 60) 小时 \(minutes % 60) 分钟" : "\(max(minutes, 1)) 分钟"
        return "预计还能使用约 \(text)"
    }

    private func hero(at now: Date) -> some View {
        let age = bluetooth.lastReading.map { now.timeIntervalSince($0) }
        let stale = age.map { $0 >= 900 || $0 < 0 || bluetooth.state != .poweredOn } ?? false
        let left = bluetooth.levels[.left]
        let right = bluetooth.levels[.right]
        return VStack(spacing: 18) {
            HStack(spacing: 6) {
                Image(systemName: stale ? "clock.badge.exclamationmark" : "clock")
                if let date = bluetooth.lastReading {
                    Text(stale ? "上次读数" : "最近更新")
                    Text(date, style: .relative)
                } else {
                    Text("等待电量广播")
                }
                Spacer(minLength: 0)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(stale ? Theme.warning : Color.secondary)
            .accessibilityElement(children: .combine)

            BudsImage(model: bluetooth.model, height: 110)
                .frame(maxWidth: .infinity)
                .background {
                    Ellipse().fill(RadialGradient(colors: [Theme.accent2.opacity(0.15), .clear],
                                                   center: .center, startRadius: 0, endRadius: 138))
                }
                .accessibilityHidden(true)

            let earbuds = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(alignment: .top, spacing: 18))
            earbuds {
                BatteryRing(title: "左耳", symbol: "earbuds", value: left,
                            source: bluetooth.batterySource[.left], tint: Theme.accent,
                            charging: !stale && bluetooth.isCharging(.left))
                BatteryRing(title: "右耳", symbol: "earbuds", value: right,
                            source: bluetooth.batterySource[.right], tint: Theme.accent2,
                            charging: !stale && bluetooth.isCharging(.right))
            }
            .opacity(stale ? 0.65 : 1)
            if stale {
                Label(bluetooth.state == .poweredOn ? "开盒后点右上角刷新电量。" : bluetooth.radioStatus,
                      systemImage: "arrow.clockwise")
                    .font(.footnote).foregroundStyle(Theme.warning)
            } else if left != nil || right != nil {
                VStack(spacing: 6) {
                    if let left, let right {
                        let gap = abs(left - right)
                        let lower = left < right ? "左耳" : "右耳"
                        Label(gap == 0 ? "双耳电量相同" : "\(lower)低 \(gap) 个百分点",
                              systemImage: "arrow.left.and.right")
                            .foregroundStyle(gap >= 15 ? Theme.warning : Color.secondary)
                    }
                    if let remaining = remainingText(at: now) {
                        Label(remaining, systemImage: "hourglass").foregroundStyle(Theme.accent2)
                    }
                }
                .font(.footnote.weight(.medium)).monospacedDigit()
            }
            CaseBatteryRow(value: bluetooth.levels[.chargingCase],
                           charging: !stale && bluetooth.isCharging(.chargingCase))
                .opacity(stale ? 0.65 : 1)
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
            if bluetooth.state == .poweredOn || bluetooth.lastReading == nil { Text(bluetooth.status) }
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
