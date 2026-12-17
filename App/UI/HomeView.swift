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
    let openHistory: () -> Void
    @AppStorage("screenMode") private var screenMode = "system"
    @AppStorage("simple17") private var simple = false
    @AppStorage("desk17") private var desk = true
    @Environment(\.verticalSizeClass) private var vertical
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var reveal = 0
    private var tabletop: Bool { desk && vertical == .compact && !textSize.isAccessibilitySize }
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
                    if tabletop {
                        TimelineView(.periodic(from: .now, by: 60)) { tick in
                            HStack(spacing: 24) {
                                BudsImage(model: bluetooth.model, height: 116)
                                VStack(spacing: 12) {
                                    HStack {
                                        ForEach(BatteryPart.allCases) { part in
                                            BatteryRing(title: part.rawValue, symbol: part.icon, value: bluetooth.levels[part],
                                                charging: bluetooth.isCharging(part), waiting: bluetooth.awaitingFresh, saving: bluetooth.saving)
                                        }
                                    }
                                    if let date = bluetooth.lastReading {
                                        Text("上次读取 " + date.formatted(date: .omitted, time: .shortened)).font(.caption)
                                    }
                                    estimates(tick.date)
                                }
                            }.card()
                        }
                    } else if simple {
                        TimelineView(.periodic(from: .now, by: 60)) { tick in hero(at: tick.date) }
                    } else {
                        if !bluetooth.audioRouted, let ear = bluetooth.caseLearning.stalled,
                           let date = bluetooth.lastReading, Date().timeIntervalSince(date) < 900,
                           !bluetooth.awaitingFresh, bluetooth.state == .poweredOn {
                            Label("请检查\(ear.rawValue)是否放好。另一侧正在补电，这一侧未见上升。", systemImage: "exclamationmark.triangle")
                                .font(.footnote).foregroundStyle(Theme.warning).card()
                        }
                        TimelineView(.periodic(from: .now, by: 30)) { tick in
                            VStack(spacing: 14) {
                                ForEach(HomeLayout.shared.order.filter { !HomeLayout.shared.hidden.contains($0) }) { block in
                                    module(block, now: tick.date)
                                }
                            }
                        }
                        footer
                    }
                }
                .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 24)
                .frame(maxWidth: tabletop ? 850 : 580).frame(maxWidth: .infinity)
            }
            // 顶部栏固定，内容在它下面滚动。
            .safeAreaInset(edge: .top, spacing: 0) {
                TimelineView(.periodic(from: .now, by: 30)) { _ in header }
            }
            .screen(home: true)
            .onChange(of: bluetooth.lastReading) { old, new in
                guard !reduce, !bluetooth.saving, let new,
                      new.timeIntervalSince(old ?? .distantPast) >= 300 else { return }
                reveal += 1
            }
            .sensoryFeedback(.success, trigger: bluetooth.awaitingFresh) { old, new in
                old && !new && !bluetooth.levels.isEmpty
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    @ViewBuilder private func module(_ block: HomeBlock, now: Date) -> some View {
        switch block {
        case .levels: hero(at: now)
        case .power:
            if bluetooth.audioRouted || BatteryPart.allCases.contains(where: { bluetooth.isCharging($0) }) {
                PowerDashboard(bluetooth: bluetooth, now: now)
            }
        case .trip: TripCard(bluetooth: bluetooth, now: now)
        case .recent: RecentPowerChart(history: bluetooth.history, openHistory: openHistory, now: now)
        case .controls:
            if bluetooth.controlsVisible {
                noiseCard
                ControlStatusCard(bluetooth: bluetooth)
            }
        }
    }

    // MARK: 顶部（固定）

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(bluetooth.localName).font(.system(.largeTitle, design: .rounded, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
                StatusPill(
                    text: bluetooth.state == .poweredOn ? bluetooth.connectionSummary : bluetooth.radioStatus,
                    color: bluetooth.state == .poweredOn && bluetooth.audioRouted ? Theme.good : .secondary,
                    busy: bluetooth.refreshing || bluetooth.reading
                )
            }
            Spacer()
            if bluetooth.saving { Image(systemName: "leaf.fill").foregroundStyle(Theme.good).accessibilityLabel("节能中") }
            Button(action: bluetooth.manualRefresh) {
                Image(systemName: "arrow.clockwise").font(.headline).frame(width: 42, height: 42)
                    .background(Color.primary.opacity(0.10), in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(bluetooth.state != .poweredOn || bluetooth.reading || bluetooth.link == .closing)
            .accessibilityLabel("刷新电量")
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background { if screenMode == "oled" { Color.black } else { Rectangle().fill(.bar) } }
        .overlay(alignment: .bottom) { Divider().overlay(Color.white.opacity(0.06)) }
    }

    // MARK: 电量

    private func hero(at now: Date) -> some View {
        let age = bluetooth.lastReading.map { now.timeIntervalSince($0) }
        // 手动刷新等待新结果时不算“过期”，避免同时显示“上次读数”。
        let stale = !bluetooth.awaitingFresh
            && (age.map { $0 >= 900 || $0 < 0 || bluetooth.state != .poweredOn } ?? false)
        let left = bluetooth.levels[.left]
        let right = bluetooth.levels[.right]
        return VStack(spacing: 18) {
            HStack(spacing: 6) {
                Image(systemName: stale ? "clock.badge.exclamationmark" : "clock")
                if bluetooth.awaitingFresh {
                    Text("正在读取新的电量…")
                } else if let date = bluetooth.lastReading {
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

            BudsImage(model: bluetooth.model, height: 108)
                .phaseAnimator([false, true], trigger: reveal) { image, lifted in
                    image.scaleEffect(lifted ? 1.07 : 1).offset(y: lifted ? -8 : 0)
                } animation: { _ in .easeInOut(duration: 0.42) }
                .frame(maxWidth: .infinity)
                .background {
                    Ellipse().fill(RadialGradient(colors: [Theme.accent2.opacity(screenMode == "oled" ? 0 : 0.15), .clear],
                                                   center: .center, startRadius: 0, endRadius: 138))
                }
                .accessibilityHidden(true)

            let earbuds = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
            earbuds {
                ForEach(BatteryPart.allCases) { part in
                    BatteryRing(title: part.rawValue, symbol: part.icon, value: bluetooth.levels[part],
                                source: stale ? "上次读数" : nil,
                                tint: part == .left ? Theme.accent : (part == .right ? Theme.accent2 : Theme.good),
                                charging: !stale && bluetooth.isCharging(part),
                                waiting: bluetooth.awaitingFresh, saving: bluetooth.saving)
                }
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
                        if gap >= 15, bluetooth.audioRouted {
                            Text(left < right ? "单耳使用时建议先用右耳，让左耳补电" : "单耳使用时建议先用左耳，让右耳补电")
                                .foregroundStyle(Theme.accent)
                        }
                        Label(gap == 0 ? "双耳电量相同" : "\(lower)低 \(gap) 个百分点",
                              systemImage: "arrow.left.and.right")
                            .foregroundStyle(gap >= 15 ? Theme.warning : Color.secondary)
                    }
                }
                .font(.footnote.weight(.medium)).monospacedDigit()
            }
            if !stale { estimates(now) }
        }.card()
        .overlay(LinearGradient(colors: [Theme.accent.opacity(0.13), Theme.accent2.opacity(0.03)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing)
            .opacity(screenMode == "oled" ? 0 : 1).clipShape(RoundedRectangle(cornerRadius: 26)).allowsHitTesting(false))
    }

    private func estimates(_ now: Date) -> some View {
        let parts = BatteryPart.allCases.compactMap { part -> String? in
            guard let value = bluetooth.forecast(part, now: now) else { return nil }
            let time = value.finish.formatted(date: .omitted, time: .shortened)
            let action = bluetooth.isCharging(part) ? "充满" : "用尽"
            return "\(part.rawValue)约 \(time) \(action)"
        }
        return Text(parts.joined(separator: "  ·  ")).font(.caption).foregroundStyle(.secondary)
            .frame(height: parts.isEmpty ? 0 : nil)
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
