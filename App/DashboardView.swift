import AVFoundation
import SwiftUI

/// 根视图：四个标签页。具体页面在 App/UI 下。
struct DashboardView: View {
    @ObservedObject var bluetooth: BluetoothMonitor
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            HomeView(bluetooth: bluetooth)
                .tabItem { Label("耳机", systemImage: "earbuds") }
            HistoryView(bluetooth: bluetooth)
                .tabItem { Label("历史", systemImage: "chart.xyaxis.line") }
            FinderView(bluetooth: bluetooth, finder: bluetooth.finder)
                .tabItem { Label("查找", systemImage: "location.magnifyingglass") }
            if bluetooth.showControls {
                SoundView(bluetooth: bluetooth)
                    .tabItem { Label("声音", systemImage: "slider.horizontal.3") }
                FeaturesView(bluetooth: bluetooth)
                    .tabItem { Label("功能", systemImage: "square.grid.2x2") }
            }
            MoreView(bluetooth: bluetooth)
                .tabItem { Label("更多", systemImage: "ellipsis.circle") }
        }
        .tint(Theme.accent)
        .preferredColorScheme(.dark)
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: RunLoop.main)) { _ in
            bluetooth.updateAudioRoute()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { bluetooth.resume() }
            if phase == .background { bluetooth.pause() }
        }
    }
}
