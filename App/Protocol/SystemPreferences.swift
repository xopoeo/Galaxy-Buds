import Foundation

/// Settings.bundle exposes individual switches. Retain the previous compound
/// values for backups and for a first launch after upgrading.
struct SystemPreferences {
    let defaults: UserDefaults
    init(_ defaults: UserDefaults = .standard) { self.defaults = defaults }

    private static let fullKeys: [(BatteryPart, String)] = [
        (.left, "fullLeft"), (.right, "fullRight"), (.chargingCase, "fullCase")
    ]

    private func flag(_ key: String, fallback: Bool) -> Bool {
        defaults.object(forKey: key) == nil ? fallback : defaults.bool(forKey: key)
    }

    var refresh: Int {
        guard defaults.object(forKey: "refreshInterval") != nil else { return 300 }
        let seconds = defaults.integer(forKey: "refreshInterval")
        return [0, 60, 300, 900, 1800].contains(seconds) ? seconds : 300
    }

    var threshold: Int {
        let value = defaults.integer(forKey: "alertThreshold")
        return [10, 15, 20, 30].contains(value) ? value : 20
    }

    var background: Bool { defaults.bool(forKey: "backgroundBattery") }
    var live: Bool { flag("liveActivityEnabled", fallback: true) }
    var alerts: Bool { defaults.bool(forKey: "alertsEnabled") }

    var energy: EnergyPolicy {
        var result = defaults.data(forKey: "energy17").flatMap {
            try? JSONDecoder().decode(EnergyPolicy.self, from: $0)
        } ?? EnergyPolicy()
        result.adaptive = flag("adaptiveRefresh", fallback: result.adaptive)
        result.followSystem = flag("followLowPower", fallback: result.followSystem)
        result.saver = flag("energySaver", fallback: result.saver)
        return result
    }

    var full: Set<BatteryPart> {
        let previous = defaults.stringArray(forKey: "fullParts") ?? BatteryPart.allCases.map(\.rawValue)
        return Set(Self.fullKeys.compactMap { part, key in
            flag(key, fallback: previous.contains(part.rawValue)) ? part : nil
        })
    }

    private func store(_ value: Bool, _ key: String) {
        if defaults.object(forKey: key) == nil || defaults.bool(forKey: key) != value {
            defaults.set(value, forKey: key)
        }
    }

    func save(_ policy: EnergyPolicy) {
        store(policy.adaptive, "adaptiveRefresh")
        store(policy.followSystem, "followLowPower")
        store(policy.saver, "energySaver")
        if let data = try? JSONEncoder().encode(policy) {
            let old = defaults.data(forKey: "energy17").flatMap { try? JSONDecoder().decode(EnergyPolicy.self, from: $0) }
            if policy != old { defaults.set(data, forKey: "energy17") }
        }
    }

    func save(_ parts: Set<BatteryPart>) {
        for (part, key) in Self.fullKeys { store(parts.contains(part), key) }
        let names = parts.map(\.rawValue).sorted()
        if defaults.stringArray(forKey: "fullParts") != names { defaults.set(names, forKey: "fullParts") }
    }
}
