import SwiftUI

struct FeaturesView: View {
    @ObservedObject var bluetooth: BluetoothMonitor
    @State private var confirmingFind = false
    @State private var finding = false

    private let holdPairs = BudsModel.detect(modelNumber: "SM-R400").touchHoldNoiseModePairs

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ControlStatusCard(bluetooth: bluetooth)
                    wearingCard
                    touchCard
                    connectionCard
                    findCard
                }
                .padding(.horizontal, 18).padding(.bottom, 28)
                .frame(maxWidth: 580).frame(maxWidth: .infinity)
            }
            .screen()
            .navigationTitle("功能")
            .alert("查找耳机", isPresented: $confirmingFind) {
                Button("取消", role: .cancel) {}
                Button("开始查找") {
                    if bluetooth.send(.find(true)) { finding = true }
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
                ChoiceBar(title: "长按耳机时切换", options: BudsCommand.holdPairTitles,
                          selection: bluetooth.settings.holdPair) { index in
                    guard holdPairs.indices.contains(index) else { return }
                    bluetooth.send(.touchHoldNoiseModes(holdPairs[index])) { $0.holdPair = index }
                }
            }
            ToggleRow(title: "边缘双击调音量", subtitle: "双击耳机边缘调节音量", symbol: "hand.tap",
                      isOn: bluetooth.flag(\.edgeVolume, BudsCommand.edgeVolume))
        }
        .card().gated(bluetooth.canControl)
    }

    private var connectionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("连接").font(.headline)
            ToggleRow(title: "无缝切换", subtitle: "在你的三星设备之间自动切换", symbol: "arrow.left.arrow.right",
                      isOn: bluetooth.flag(\.seamless, BudsCommand.seamless))
            Divider().overlay(Color.white.opacity(0.08))
            ToggleRow(title: "单耳降噪", subtitle: "只戴一只耳机时仍启用降噪", symbol: "ear",
                      isOn: bluetooth.flag(\.oneEarbud, BudsCommand.ancOneEarbud))
        }
        .card().gated(bluetooth.canControl)
    }

    private var findCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("查找耳机").font(.headline)
            Text("让耳机发出提示音，帮你在附近找到它。").font(.footnote).foregroundStyle(.secondary)
            HStack {
                if finding {
                    Button("停止查找") {
                        if bluetooth.send(.find(false)) { finding = false }
                    }.buttonStyle(PillButtonStyle(prominent: true))
                } else {
                    Button("开始查找") { confirmingFind = true }
                        .buttonStyle(PillButtonStyle(prominent: true))
                }
            }
        }
        .card().gated(bluetooth.canControl || finding)
    }
}

extension View {
    /// 控制通道不可用时把整块内容置灰并禁用。
    func gated(_ enabled: Bool) -> some View {
        self.disabled(!enabled).opacity(enabled ? 1 : 0.55)
    }
}
