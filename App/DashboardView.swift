import AVFoundation
import SwiftUI

/// 根视图：底部标签页。具体页面在 App/UI 下。
struct DashboardView: View {
    @ObservedObject var bluetooth: BluetoothMonitor
    @ObservedObject var updates: UpdateChecker
    @ObservedObject private var finder: FinderModel
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("screenMode") private var screenMode = "system"
    @State private var selection = Tab.home

    private enum Tab: Hashable {
        case home, history, place, sound, features, more
    }

    init(bluetooth: BluetoothMonitor, updates: UpdateChecker) {
        self.bluetooth = bluetooth
        self.updates = updates
        _finder = ObservedObject(wrappedValue: bluetooth.finder)
    }

    var body: some View {
        TabView(selection: $selection) {
            HomeView(bluetooth: bluetooth) { selection = .history }
                .tabItem { Label("耳机", systemImage: "earbuds") }
                .tag(Tab.home)
            HistoryView(bluetooth: bluetooth)
                .tabItem { Label("历史", systemImage: "chart.xyaxis.line") }
                .tag(Tab.history)
            if finder.recordLocation {
                FinderView(finder: finder)
                    .tabItem { Label("位置", systemImage: "mappin.and.ellipse") }
                    .tag(Tab.place)
            }
            if bluetooth.controlsVisible {
                SoundView(bluetooth: bluetooth)
                    .tabItem { Label("声音", systemImage: "slider.horizontal.3") }
                    .tag(Tab.sound)
                FeaturesView(bluetooth: bluetooth)
                    .tabItem { Label("功能", systemImage: "square.grid.2x2") }
                    .tag(Tab.features)
            }
            MoreView(bluetooth: bluetooth, updates: updates)
                .tabItem { Label("设置", systemImage: "gearshape") }
                .tag(Tab.more)
        }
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
