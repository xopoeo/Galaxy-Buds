import SwiftUI

@main
struct GalaxyBudsApp: App {
    @StateObject private var bluetooth = BluetoothMonitor()

    var body: some Scene {
        WindowGroup {
            DashboardView(bluetooth: bluetooth)
                .environment(\.locale, Locale(identifier: "zh-Hans"))
        }
    }
}
