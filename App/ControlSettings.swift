import Foundation

/// 最近一次从本应用发给耳机的设置。
/// 第一代 Buds FE 通过 BLE 不会回报当前状态，所以界面只能显示“上次发送的值”。
struct ControlSettings: Codable, Equatable {
    var noise: NoiseMode?
    var ancLevel = 1
    var ambientLevel = 1
    var equalizer = 0
    var balance = 16
    var sidetone = false
    var gaming = false
    var oneEarbud = false
    var pauseOnRemove = true
    var callsOnInsert = true
    var seamless = true
    var edgeVolume = false
    var holdPair = 0

    private static let key = "controlSettings"

    static func load() -> ControlSettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              let value = try? JSONDecoder().decode(ControlSettings.self, from: data) else { return ControlSettings() }
        return value
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }
}
