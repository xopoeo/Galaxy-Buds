import SwiftUI

@main
struct GalaxyBudsApp: App {
    @StateObject private var bluetooth = BluetoothMonitor()
    @StateObject private var updates = UpdateChecker()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            DashboardView(bluetooth: bluetooth, updates: updates)
                .environment(\.locale, Locale(identifier: "zh-Hans"))
                .task { updates.checkIfDue() }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { updates.checkIfDue() }
                }
        }
    }
}
