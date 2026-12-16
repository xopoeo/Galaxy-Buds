import SwiftUI

/// 耳机设置。每一项是否出现，取决于自动识别出的型号支持哪些功能。
struct FeaturesView: View {
    @ObservedObject var bluetooth: BluetoothMonitor
    @State private var confirmingRing = false
    @State private var ringing = false

    private var model: BudsModel { bluetooth.model }
    private var holdPairs: [Set<NoiseMode>] { model.touchHoldNoiseModePairs }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    PageTitle(text: "功能")
                    ControlStatusCard(bluetooth: bluetooth)
                    if model.has(.inEarDetection) { wearingCard }
                    if !holdPairs.isEmpty || model.has(.edgeVolume) { touchCard }
                    if model.has(.seamless) || model.has(.ancOneEarbud) { connectionCard }
                    if model.has(.findMyBuds) { ringCard }
                }
                .padding(.horizontal, 18).padding(.bottom, 28)
                .frame(maxWidth: 580).frame(maxWidth: .infinity)
            }
            .screen()
            .toolbar(.hidden, for: .navigationBar)
            .alert("让耳机响铃", isPresented: $confirmingRing) {
                Button("取消", role: .cancel) {}
                Button("开始响铃") {
                    if bluetooth.send(.find(true)) { ringing = true }
                }
            } message: {
                Text("耳机会发出很大的提示音。请先把耳机从耳朵上取下。")
            }
        }
    }

    private var wearingCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("佩戴检测").font(.headline)
            ToggleRow(title: "摘下后暂停播放", subtitle: "取下任意一只耳机时暂停", symbol: "pause.circle",
                      isOn: bluetooth.flag(\.pauseOnRemove, BudsCommand.pauseMediaOnRemove))
            Divider().overlay(Color.white.opacity(0.08))
            ToggleRow(title: "戴上后接听通话", subtitle: "来电时戴上耳机直接转到耳机", symbol: "phone.arrow.down.left",
                      isOn: bluetooth.flag(\.callsOnInsert, BudsCommand.inEarCalls))
        }
        .card().gated(bluetooth.canControl)
    }

    private var touchCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("触控").font(.headline)
            if !holdPairs.isEmpty {
                ChoiceBar(title: "长按耳机时切换", options: holdPairs.map(BudsCommand.pairTitle),
                          selection: bluetooth.settings.holdPair) { index in
                    guard holdPairs.indices.contains(index) else { return }
                    bluetooth.send(.touchHoldNoiseModes(holdPairs[index])) { $0.holdPair = index }
                }
            }
            if model.has(.edgeVolume) {
                ToggleRow(title: "边缘双击调音量", subtitle: "双击耳机边缘调节音量", symbol: "hand.tap",
                          isOn: bluetooth.flag(\.edgeVolume, BudsCommand.edgeVolume))
            }
        }
        .card().gated(bluetooth.canControl)
    }

    private var connectionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("连接").font(.headline)
            if model.has(.seamless) {
                ToggleRow(title: "无缝切换", subtitle: "在你的三星设备之间自动切换", symbol: "arrow.left.arrow.right",
                          isOn: bluetooth.flag(\.seamless, BudsCommand.seamless))
            }
            if model.has(.seamless), model.has(.ancOneEarbud) {
                Divider().overlay(Color.white.opacity(0.08))
            }
            if model.has(.ancOneEarbud) {
                ToggleRow(title: "单耳降噪", subtitle: "只戴一只耳机时仍启用降噪", symbol: "ear",
                          isOn: bluetooth.flag(\.oneEarbud) { BudsCommand.ancOneEarbud($0, padded: model.paddedAncOneEarbud) })
            }
        }
        .card().gated(bluetooth.canControl)
    }

    private var ringCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("让耳机响铃").font(.headline)
            Text("让耳机发出提示音，帮你在附近找到它。").font(.footnote).foregroundStyle(.secondary)
            HStack {
                if ringing {
                    Button("停止响铃") {
                        if bluetooth.send(.find(false)) { ringing = false }
                    }.buttonStyle(PillButtonStyle(prominent: true))
                } else {
                    Button("开始响铃") { confirmingRing = true }
                        .buttonStyle(PillButtonStyle(prominent: true))
                }
            }
        }
        .card().gated(bluetooth.canControl || ringing)
    }
}

extension View {
    /// 控制通道不可用时把整块内容置灰并禁用。
    func gated(_ enabled: Bool) -> some View {
        self.disabled(!enabled).opacity(enabled ? 1 : 0.55)
    }
}
