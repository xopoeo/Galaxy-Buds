import Foundation

struct Reading: Codable {
    let date: Date
    let left: Int?
    let right: Int?
    let box: Int?

    static var group: String {
        let original = "group.io.github.xopoeo.galaxybuds"
        let declared = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
        if declared.count == 1, let mapped = declared.first, mapped.hasPrefix("group.") { return mapped }
        return original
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
