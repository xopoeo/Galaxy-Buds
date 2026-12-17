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
    @State private var detail: BatteryPart?
    @AppStorage("dynamic19") private var dynamic = true
    private var backdrop: Color {
        guard dynamic, !bluetooth.saving, screenMode != "oled", Wallpaper.shared.image == nil,
              let level = [bluetooth.levels[.left], bluetooth.levels[.right]].compactMap({ $0 }).min() else { return .clear }
        return (level <= 20 ? Theme.warning : (level >= 75 ? Theme.good : Theme.accent2)).opacity(0.09)
    }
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
            VStack(spacing: 0) {
                TimelineView(.periodic(from: .now, by: 30)) { _ in header }
                dashboardScroll
            }
            .background(backdrop.ignoresSafeArea())
            .screen(home: true)
            .sheet(item: $detail) { part in
                NavigationStack {
                    BatteryDetail(bt: bluetooth, part: part)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { detail = nil } } }
                }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
            }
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

    private var dashboardScroll: some View {
        ScrollView {
            VStack(spacing: 14) {
                if tabletop {
                    TimelineView(.periodic(from: .now, by: 60)) { tick in
                        HStack(spacing: 24) {
                            BudsImage(model: bluetooth.displayModel, height: 116)
                            VStack(spacing: 12) {
                                HStack {
                                    ForEach(BatteryPart.allCases) { part in
                                        BatteryRing(title: part.rawValue, symbol: part.icon, value: bluetooth.levels[part],
                                            charging: bluetooth.isCharging(part), waiting: bluetooth.awaitingFresh, saving: bluetooth.saving)
                                            .contentShape(Rectangle()).onTapGesture { detail = part }
                                            .accessibilityAddTraits(.isButton)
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
            .padding(.horizontal, 18).padding(.top, 4).padding(.bottom, 24)
            .frame(maxWidth: tabletop ? 850 : 580).frame(maxWidth: .infinity)
        }
        .coordinateSpace(name: "homePull")
        .refreshable {
            guard !bluetooth.refreshing, !bluetooth.finding else { return }
            bluetooth.manualRefresh()
            for _ in 0..<50 {
                guard bluetooth.refreshing && !Task.isCancelled else { break }
                do { try await Task.sleep(for: .milliseconds(250)) } catch { break }
            }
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
        let status = bluetooth.state == .poweredOn ? bluetooth.connectionSummary : bluetooth.radioStatus
        let connected = bluetooth.state == .poweredOn && bluetooth.audioRouted
        let busy = bluetooth.refreshing || bluetooth.reading
        let title = Text(bluetooth.localName)
            .font(.system(.headline, design: .rounded, weight: .bold))
            .lineLimit(1)
        let connection = HStack(spacing: 5) {
            Circle().fill(connected ? Theme.good : Color.secondary).frame(width: 6, height: 6)
            Text(status).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
        }

        return HStack(spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    title
                    connection
                }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 2) {
                    title
                    connection
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if bluetooth.saving {
                Image(systemName: "leaf.fill").font(.footnote)
                    .foregroundStyle(Theme.good).accessibilityLabel("节能中")
            }
            Button(action: bluetooth.manualRefresh) {
                ZStack {
                    Circle().fill(Color.primary.opacity(0.08)).frame(width: 32, height: 32)
                    if busy {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise").font(.subheadline.weight(.semibold))
                    }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(bluetooth.state != .poweredOn || bluetooth.reading || bluetooth.link == .closing)
            .accessibilityLabel(busy ? "正在刷新电量" : "刷新电量")
        }
        .padding(.leading, 18).padding(.trailing, 12)
        .frame(maxWidth: tabletop ? 850 : 580)
        .frame(maxWidth: .infinity)
    }

    // MARK: 电量

    private func hero(at now: Date) -> some View {
        let age = bluetooth.lastReading.map { now.timeIntervalSince($0) }
        // 手动刷新等待新结果时不算“过期”，避免同时显示“上次读数”。
        let stale = !bluetooth.awaitingFresh
            && (age.map { $0 >= 900 || $0 < 0 || bluetooth.state != .poweredOn } ?? false)
        let left = bluetooth.levels[.left]
        let right = bluetooth.levels[.right]
        let allowPull = !reduce && !bluetooth.saving && (simple || HomeLayout.shared.order.first == .levels)
        let waiting = bluetooth.awaitingFresh || (bluetooth.refreshing && bluetooth.levels.isEmpty)
        let active = BatteryPart.allCases.filter { bluetooth.levels[$0] != nil && bluetooth.isCharging($0) }
        let snapshot = StageReading(levels: bluetooth.levels, charging: Set(active), waiting: waiting, stale: stale)
        return VStack(spacing: 12) {
            let line = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
            line {
                Label(snapshot.status, systemImage: active.isEmpty || stale ? "earbuds" : "bolt.fill").font(.headline)
                if !textSize.isAccessibilitySize { Spacer(minLength: 0) }
                Group {
                    if waiting {
                        Text("正在读取…")
                    } else if bluetooth.levels.isEmpty {
                        Text("暂未读到电量")
                    } else if let date = bluetooth.lastReading {
                        HStack(spacing: 4) {
                            Image(systemName: stale ? "clock.badge.exclamationmark" : "clock")
                            Text(stale ? "上次读取" : "更新于")
                            Text(date.formatted(date: Calendar.current.isDate(date, inSameDayAs: now) ? .omitted : .abbreviated,
                                                time: .shortened)).monospacedDigit()
                        }
                    }
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(stale ? Theme.warning : Color.secondary)
                .accessibilityElement(children: .combine)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            BatteryStage(model: bluetooth.displayModel, reading: snapshot, saving: bluetooth.saving, compact: simple,
                         pull: allowPull, reveal: reveal) { detail = $0 }
            if bluetooth.levels.isEmpty && !waiting {
                Button("重新读取", action: bluetooth.manualRefresh)
                    .buttonStyle(.bordered).disabled(bluetooth.state != .poweredOn)
            }
            if !waiting {
                if stale || bluetooth.levels.isEmpty {
                    Label(bluetooth.state == .poweredOn ? "打开充电盒，轻点右上角刷新" : bluetooth.radioStatus,
                          systemImage: "info.circle")
                        .font(.footnote).foregroundStyle(stale ? Theme.warning : Color.secondary)
                } else {
                    if let left, let right, abs(left - right) >= 15 {
                        let lower = left < right ? "左耳" : "右耳"
                        let other = left < right ? "右耳" : "左耳"
                        let tip = bluetooth.audioRouted ? "，可先用\(other)" : ""
                        Label("\(lower)低 \(abs(left - right)) 个百分点\(tip)", systemImage: "arrow.left.and.right")
                            .font(.footnote.weight(.medium)).foregroundStyle(Theme.warning)
                    }
                    if simple || HomeLayout.shared.hidden.contains(.power) { estimates(now) }
                }
            }
        }.card(padding: 16)
    }

    @ViewBuilder private func estimates(_ now: Date) -> some View {
        let parts = BatteryPart.allCases.filter { bluetooth.forecast($0, now: now) != nil }
        if !parts.isEmpty {
            VStack(spacing: 6) {
                ForEach(parts) { part in
                    if let value = bluetooth.forecast(part, now: now) {
                        let action = bluetooth.isCharging(part) ? "充满" : "用尽"
                        LabeledContent(part.rawValue, value: "预计 \(value.clock(at: now)) \(action)")
                    }
                }
            }.font(.caption).monospacedDigit().foregroundStyle(.secondary)
        }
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
            if bluetooth.state == .poweredOn && !bluetooth.refreshing && (bluetooth.levels.isEmpty || bluetooth.link != .idle || bluetooth.probing) {
                Text(bluetooth.status)
            }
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
