import AppIntents
import Foundation

extension Notification.Name {
    static let showBudsHome = Notification.Name("io.github.xopoeo.galaxybuds.openHome")
}

@available(iOS 18.0, *)
enum BudsDestination: String, AppEnum {
    case battery
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "耳机页面"
    static var caseDisplayRepresentations: [BudsDestination: DisplayRepresentation] = [
        .battery: "耳机电量"
    ]
}

@available(iOS 18.0, *)
struct OpenBudsIntent: OpenIntent {
    static var title: LocalizedStringResource = "打开耳机电量"
    static var openAppWhenRun: Bool = true
    @Parameter(title: "页面") var target: BudsDestination

    init() {}
    init(target: BudsDestination) { self.target = target }

    @MainActor
    func perform() async throws -> some IntentResult {
        // Cold launches already default to Home. Route a running app there too.
        NotificationCenter.default.post(name: .showBudsHome, object: nil)
        return .result()
    }
}
