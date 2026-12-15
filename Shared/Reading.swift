import Foundation

struct Reading: Codable {
    let date: Date
    let left: Int?
    let right: Int?
    let box: Int?

    static let group = "group.io.github.xopoeo.galaxybuds"
    static var defaults: UserDefaults? {
        guard FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil else { return nil }
        return UserDefaults(suiteName: group)
    }

    static var latest: Reading? {
        guard let data = defaults?.data(forKey: "reading") else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        Self.defaults?.set(data, forKey: "reading")
    }
}
