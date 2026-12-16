import SwiftUI

struct SoundView: View {
    @ObservedObject var bluetooth: BluetoothMonitor
    @State private var balance = 16.0

    private let presetSymbols = ["circle.grid.2x2", "speaker.wave.3", "moon.stars", "bolt", "sparkles", "waveform"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    PageTitle(text: "声音")
                    ControlStatusCard(bluetooth: bluetooth)
                    if bluetooth.model.has(.equalizer) { equalizerCard }
                    if bluetooth.model.has(.balance) { balanceCard }
                    if bluetooth.model.has(.sidetone) || bluetooth.model.has(.gamingMode) { togglesCard }
                }
                .padding(.horizontal, 18).padding(.bottom, 28)
                .frame(maxWidth: 580).frame(maxWidth: .infinity)
            }
            .screen()
            .toolbar(.hidden, for: .navigationBar)
            .onAppear { balance = Double(bluetooth.settings.balance) }
        }
    }

    private var equalizerCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("均衡器").font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach(BudsCommand.equalizerPresets.indices, id: \.self) { index in
                    OptionTile(title: BudsCommand.equalizerPresets[index], symbol: presetSymbols[index],
                               selected: bluetooth.settings.equalizer == index) {
                        bluetooth.send(.equalizer(index)) { $0.equalizer = index }
                    }
                }
            }
        }
        .card()
        .disabled(!bluetooth.canControl)
        .opacity(bluetooth.canControl ? 1 : 0.55)
    }

    private var balanceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("左右平衡").font(.headline)
                Spacer()
                Button("居中") {
                    balance = 16
                    commitBalance()
                }
                .buttonStyle(PillButtonStyle())
            }
            HStack(spacing: 12) {
                Text("左").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                Slider(value: $balance, in: 0...32, step: 1) { editing in
                    if !editing { commitBalance() }
                }
                .tint(Theme.accent)
                Text("右").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            }
        }
        .card()
        .disabled(!bluetooth.canControl)
        .opacity(bluetooth.canControl ? 1 : 0.55)
    }

    private func commitBalance() {
        let value = Int(balance)
        guard value != bluetooth.settings.balance else { return }
        bluetooth.send(.balance(value)) { $0.balance = value }
    }

    private var togglesCard: some View {
        VStack(spacing: 8) {
            if bluetooth.model.has(.sidetone) {
                ToggleRow(title: "通话时环境音", subtitle: "通话时能听到自己的声音", symbol: "phone.arrow.up.right",
                          isOn: bluetooth.flag(\.sidetone, BudsCommand.sidetone))
            }
            if bluetooth.model.has(.sidetone), bluetooth.model.has(.gamingMode) {
                Divider().overlay(Color.white.opacity(0.08))
            }
            if bluetooth.model.has(.gamingMode) {
                ToggleRow(title: "游戏模式", subtitle: "降低音频延迟", symbol: "gamecontroller",
                          isOn: bluetooth.flag(\.gaming, BudsCommand.gamingMode))
            }
        }
        .card()
        .disabled(!bluetooth.canControl)
        .opacity(bluetooth.canControl ? 1 : 0.55)
    }
}
