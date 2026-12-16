import Foundation

struct Reading: Codable {
    let date: Date
    let left: Int?
    let right: Int?
    let box: Int?
    var leftCharging: Bool?
    var rightCharging: Bool?
    var boxCharging: Bool?

    static var group: String {
        let original = "group.io.github.xopoeo.galaxybuds"
        // Prefer the host app's mapping so both processes use the same container.
        for bundle in [containingApp, Bundle.main].compactMap({ $0 }) {
            let declared = bundle.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
            if let mapped = declared.first(where: { $0.hasPrefix("group.") }) {
                return mapped
            }
        }
        return original
    }

    private static var containingApp: Bundle? {
        let url = Bundle.main.bundleURL
        guard url.pathExtension == "appex" else { return nil }
        return Bundle(url: url.deletingLastPathComponent().deletingLastPathComponent())
    }
    static var defaults: UserDefaults? {
        guard FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil else { return nil }
        return UserDefaults(suiteName: group)
    }

    static var latest: Reading? {
        guard let data = defaults?.data(forKey: "reading") else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    static var cached: Reading? {
        guard let data = UserDefaults.standard.data(forKey: "reading") else { return latest }
        return (try? JSONDecoder().decode(Self.self, from: data)) ?? latest
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: "reading")
        Self.defaults?.set(data, forKey: "reading")
    }
}
