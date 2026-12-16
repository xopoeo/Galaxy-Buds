import Foundation

struct BatterySample: Codable, Equatable {
    let date: Date
    let left: Int?
    let right: Int?
    let box: Int?
    var sessionStart: Date? = nil

    func level(_ part: BatteryPart) -> Int? {
        switch part {
        case .left: return left
        case .right: return right
        case .chargingCase: return box
        }
    }

    func sameLevels(as other: BatterySample) -> Bool {
        left == other.left && right == other.right && box == other.box
    }
}

/// 电量历史记录。只在电量变化或隔了一段时间后才追加，保留 14 天。
struct BatteryHistory: Codable, Equatable {
    static let retention: TimeInterval = 14 * 24 * 3600
    /// 电量没变时，隔多久追加一条，用来在曲线上延续水平线。
    static let refreshInterval: TimeInterval = 900
    /// 电量变化但距离上一条不足这个间隔时，替换上一条而不是追加。
    static let minInterval: TimeInterval = 60

    private(set) var samples: [BatterySample] = []

    @discardableResult
    mutating func add(_ sample: BatterySample) -> Bool {
        guard sample.left != nil || sample.right != nil || sample.box != nil else { return false }
        if let last = samples.last, sample.sessionStart == last.sessionStart {
            let elapsed = sample.date.timeIntervalSince(last.date)
            if sample.sameLevels(as: last) {
                guard elapsed >= Self.refreshInterval else { return false }
            } else if elapsed < Self.minInterval {
                samples[samples.count - 1] = sample
                return true
            }
        }
        samples.append(sample)
        let cutoff = sample.date.addingTimeInterval(-Self.retention)
        if let first = samples.first, first.date < cutoff {
            samples.removeAll { $0.date < cutoff }
        }
        return true
    }

    mutating func clear() { samples.removeAll() }

    /// 某部分在 `since` 之后的 (时间, 电量) 点。
    func points(_ part: BatteryPart, since: Date) -> [(date: Date, level: Int)] {
        samples.compactMap { sample in
            guard sample.date >= since, let level = sample.level(part) else { return nil }
            return (sample.date, level)
        }
    }

    /// 只导出原始采样，缺失的电量留空，时间使用 UTC。
    static func csv(_ rows: [BatterySample]) -> Data {
        let format = ISO8601DateFormatter()
        var text = "\u{FEFF}时间(UTC),左耳(%),右耳(%),充电盒(%)\r\n"
        for row in rows {
            let fields = [row.left, row.right, row.box].map { $0.map { String($0) } ?? "" }
            text += ([format.string(from: row.date)] + fields).joined(separator: ",") + "\r\n"
        }
        return Data(text.utf8)
    }

    /// 按最近一段持续下降的趋势估算剩余使用时间（秒）。
    /// 数据不足、最近没有读数或正在上升（充电）时返回 nil。
    func estimatedRemaining(_ part: BatteryPart, now: Date) -> TimeInterval? {
        let points = self.points(part, since: now.addingTimeInterval(-6 * 3600))
        guard let last = points.last, last.level > 0, now.timeIntervalSince(last.date) < 1800 else { return nil }
        var start = points.count - 1
        while start > 0, points[start - 1].level >= points[start].level { start -= 1 }
        let first = points[start]
        let drop = first.level - last.level
        let span = last.date.timeIntervalSince(first.date)
        guard drop >= 2, span >= 1200 else { return nil }
        return Double(last.level) / (Double(drop) / span)
    }
}
