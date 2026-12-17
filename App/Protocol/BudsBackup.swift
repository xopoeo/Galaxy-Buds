import Foundation

struct BudsBackup: Codable {
    let version: Int
    let created: Date
    let history: BatteryHistory
    let usage: UsageLog
    let palette: String
    let threshold: Int
    let breakMinutes: Int
    let refreshInterval: Int
    let fullParts: [String]
    var endurance: EnduranceLog? = nil
    var extras: BackupExtras? = nil

    enum Failure: Error { case invalid, tooLarge }
    static let limit = 48 * 1024 * 1024

    func encoded() throws -> Data {
        try validate(now: Date())
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(self)
        guard bytes.count <= Self.limit else { throw Failure.tooLarge }
        return bytes
    }

    static func read(_ data: Data, now: Date = Date()) throws -> Self {
        guard data.count <= limit else { throw Failure.tooLarge }
        let file = try JSONDecoder().decode(Self.self, from: data)
        try file.validate(now: now)
        return file
    }

    private func validate(now: Date) throws {
        try extras?.validate()
        guard endurance?.valid != false, (version == 1 && extras == nil) || (version == 2 && extras != nil), created <= now.addingTimeInterval(300),
              history.samples.count <= 25000, usage.sessions.count <= 30000,
              [10, 15, 20, 30].contains(threshold), [30, 45, 60, 90].contains(breakMinutes),
              [0, 60, 300, 900, 1800].contains(refreshInterval),
              fullParts.count <= 3, fullParts.allSatisfy({ BatteryPart(rawValue: $0) != nil }),
              ["冰川蓝", "极光紫", "薄荷绿"].contains(palette) else { throw Failure.invalid }
        var last = Date(timeIntervalSince1970: 0)
        for sample in history.samples {
            let values = [sample.left, sample.right, sample.box].compactMap { $0 }
            guard !values.isEmpty, values.allSatisfy({ (0...100).contains($0) }),
                  sample.date >= last, sample.date <= created,
                  (sample.sessionStart ?? sample.date) <= sample.date else { throw Failure.invalid }
            last = sample.date
        }
        last = Date(timeIntervalSince1970: 0)
        for item in usage.sessions {
            guard !item.isOpen, item.start >= last, item.start <= item.lastSeen,
                  item.lastSeen <= item.finish, item.finish <= created else { throw Failure.invalid }
            for drain in [item.leftDrain, item.rightDrain].compactMap({ $0 }) {
                guard (0...100).contains(drain.level ?? 0), (0...100000).contains(drain.used ?? 0),
                      let date = drain.date, date >= item.start, date <= item.finish else { throw Failure.invalid }
            }
            last = item.finish
        }
    }
}

struct BackupExtras: Codable {
    static let flags = ["simple17","desk17","tripExpanded","glass18","popup18","dynamic19",
                        "showControls","contactAlerts","imbalanceAlerts","alertsEnabled","breakEnabled",
                        "liveActivityEnabled","backgroundBattery"]
    static let options = [BudsModel.overrideKey: BudsModel.all.map(\.id),
                          "screenMode":["system","light","dark","oled"], "shell18":["原色","海蓝","浅紫","薄荷"],
                          "ring18":["classic","fine","ticks"], "widgetLayout19":["电量","续航","使用时长"],
                          "widgetStyle19":["彩色","纯黑","通透"]]
    static let lists = ["tabs19","hidden19","dashboardOrder","dashboardHidden"]
    let strings: [String:String]
    let bools: [String:Bool]
    let order: [String:[String]]
    let hours: Int
    let shade: Double
    let energy: EnergyPolicy
    let scenes: [String:String]
    let radio: [RadioDay]
    let photo: Data?
    let trials: [Data]?
    let controls: Data
    let alternateIcon: Bool
    let cleaningInterval: Int

    func validate() throws {
        guard (1...60).contains(cleaningInterval), (1...8).contains(hours), (0.35...0.9).contains(shade),
              (0...23).contains(energy.start), (0...23).contains(energy.end),
              scenes.count <= 30000, scenes.allSatisfy({ $0.key.count <= 48 && $0.value.count <= 40 }),
              radio.count <= 30, radio.allSatisfy({ r in
                (0...604800).contains(r.active) && (0...604800).contains(r.passive) &&
                r.busy.count <= 24 && [r.scans,r.callbacks,r.frames,r.applied].allSatisfy { (0...1000000000).contains($0) } &&
                r.applied <= r.frames
              }),
              (photo?.count ?? 0) <= 8*1024*1024, controls.count <= 8192,
              bools.keys.allSatisfy({ Self.flags.contains($0) }), order.keys.allSatisfy({ Self.lists.contains($0) }),
              order.values.allSatisfy({ $0.count <= 20 && $0.allSatisfy { $0.count <= 32 } }),
              (trials?.count ?? 0) <= 12 else { throw BudsBackup.Failure.invalid }
        for (key,value) in strings {
            if key == "customAccent20" && (value.isEmpty || (value.count == 6 && UInt32(value, radix: 16) != nil)) { continue }
            if key == "lowText18" && value.count <= 96 { continue }
            if key == "nickname18" && value.count <= 24 { continue }
            guard Self.options[key]?.contains(value) == true else { throw BudsBackup.Failure.invalid }
        }
        for data in trials ?? [] { _ = try LabReport.read(data) }
    }
}
