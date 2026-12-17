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

    enum Failure: Error { case invalid, tooLarge }
    static let limit = 12 * 1024 * 1024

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
        guard endurance?.valid != false, version == 1, created <= now.addingTimeInterval(300),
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
