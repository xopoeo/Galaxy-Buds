import AVFoundation
import SwiftUI

/// 根视图：底部标签页。具体页面在 App/UI 下。
struct DashboardView: View {
    @ObservedObject var bluetooth: BluetoothMonitor
    @ObservedObject var updates: UpdateChecker
    @ObservedObject private var finder: FinderModel
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("screenMode") private var screenMode = "system"
    @State private var selection = BudsPage.home
    @AppStorage("guided19") private var guided = false
    private var visible: [BudsPage] {
        PageLayout.shared.order.filter { page in
            if page == .place && !finder.recordLocation { return false }
            if (page == .sound || page == .features) && !bluetooth.controlsVisible { return false }
            return !PageLayout.shared.hidden.contains(page)
        }
    }

    @ViewBuilder private func page(_ tab: BudsPage) -> some View {
        switch tab {
        case .home: HomeView(bluetooth: bluetooth) { selection = .history }
        case .history: HistoryView(bluetooth: bluetooth)
        case .place: FinderView(finder: finder)
        case .tools: Toolbox(bt: bluetooth)
        case .sound: SoundView(bluetooth: bluetooth)
        case .features: FeaturesView(bluetooth: bluetooth)
        case .more: MoreView(bluetooth: bluetooth, updates: updates)
        }
    }

    init(bluetooth: BluetoothMonitor, updates: UpdateChecker) {
        self.bluetooth = bluetooth
        self.updates = updates
        _finder = ObservedObject(wrappedValue: bluetooth.finder)
    }

    var body: some View {
        TabView(selection: $selection) {
            ForEach(visible.contains(selection) ? visible : visible + [selection]) { tab in
                page(tab).tabItem { Label(tab.rawValue, systemImage: tab.icon) }.tag(tab)
            }
        }
        .sheet(isPresented: Binding(get: { !guided }, set: { if !$0 { guided = true } })) { GuideView() }
        .onChange(of: visible) { _, tabs in if !tabs.contains(selection) { selection = .home } }
        .onReceive(NotificationCenter.default.publisher(for: .showBudsHome)) { _ in
            selection = .home
        }
        .onOpenURL { url in
            guard url.scheme == "xopoeo-buds" else { return }
            switch url.host {
            case "home": selection = .home
            case "history": selection = .history
            case "place": selection = finder.recordLocation ? .place : .more
            default: break
            }
        }
        .tint(Theme.accent)
        .modifier(BoxOverlay(bt: bluetooth))
        .preferredColorScheme(screenMode == "system" ? nil : (screenMode == "light" ? .light : .dark))
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: RunLoop.main)) { _ in
            bluetooth.updateAudioRoute()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)) { _ in
            bluetooth.policyChanged()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            bluetooth.policyChanged()
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { bluetooth.resume() }
            if phase == .background { bluetooth.pause() }
        }
        // 切换到“耳机”页时立即读一次电量。
        .onChange(of: selection) { _, tab in
            if tab == .home { bluetooth.refreshOnShow() }
        }
    }
}
