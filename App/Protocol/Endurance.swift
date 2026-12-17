import Foundation

struct EnduranceDay: Codable, Equatable, Identifiable {
    let day: Date
    let left: Bool
    let seconds: Double
    let drop: Int
    var id: String { "\(day.timeIntervalSince1970)-\(left)" }
    var valid: Bool {
        seconds.isFinite && (1200...90000).contains(seconds) && (2...10000).contains(drop)
    }
    var hours: Double { seconds / 36 / Double(drop) }
}

struct EnduranceLog: Codable, Equatable {
    private(set) var days: [EnduranceDay] = []
    var valid: Bool {
        days.count <= 1460 && days.allSatisfy(\.valid) && Set(days.map(\.id)).count == days.count
    }

    mutating func merge(_ recent: [DischargeDay]) {
        var index = Dictionary(uniqueKeysWithValues: days.map { ($0.id, $0) })
        for row in recent {
            let entry = EnduranceDay(day: row.day, left: row.part == .left, seconds: row.seconds, drop: row.drop)
            guard entry.valid, entry.seconds >= (index[entry.id]?.seconds ?? 0) else { continue }
            index[entry.id] = entry
        }
        days = Array(index.values.sorted { $0.day == $1.day ? $0.left && !$1.left : $0.day < $1.day }.suffix(1460))
    }

    static func hours(_ rows: [EnduranceDay]) -> Double? {
        let drop = rows.reduce(0) { $0 + $1.drop }
        guard drop > 0 else { return nil }
        return rows.reduce(0.0) { $0 + $1.seconds } / 36 / Double(drop)
    }
}

struct TripPlan {
    let available: Int
    let shortfall: Int
    let topUp: Int?
    let exceedsFull: Bool

    init?(hours: Int, levels: [BatteryPart: Int], rates: [BatteryPart: Double],
          charging: [BatteryPart: Double]) {
        guard (1...8).contains(hours) else { return nil }
        var minutes = Int.max
        var required = 0.0
        var known = true
        var tooLong = false
        for part in [BatteryPart.left, .right] {
            guard let value = levels[part], let rate = rates[part], (2...100).contains(rate) else { return nil }
            minutes = min(minutes, Int(Double(value) * 60 / rate))
            let need = rate * Double(hours)
            if need > 100 { tooLong = true }
            if need > Double(value) {
                if let speed = charging[part], (5...400).contains(speed) {
                    required = max(required, (need - Double(value)) * 60 / speed)
                } else { known = false }
            }
        }
        available = minutes
        shortfall = max(0, hours * 60 - minutes)
        topUp = known && !tooLong && required > 0 ? Int(ceil(required)) : nil
        exceedsFull = tooLong
    }
}

struct CaseLearning {
    var ratios: [Double] = []
    var stalled: BatteryPart?

    init(samples: [BatterySample]) {
        var start: BatterySample?
        var previous: BatterySample?
        var count = 0
        var observed: [Double] = []
        var suspect: BatteryPart?
        func finish() {
            defer { count = 0; start = nil; previous = nil }
            guard count >= 3, let first = start, let last = previous,
                  let a = first.left, let b = first.right, let c = first.box,
                  let x = last.left, let y = last.right, let z = last.box else { return }
            let seconds = last.date.timeIntervalSince(first.date)
            let spent = c - z
            let gains = (x - a, y - b)
            guard seconds >= 600, spent >= 2 else { return }
            if gains.0 >= 10 && gains.1 == 0 && b < 90 { suspect = .right }
            if gains.1 >= 10 && gains.0 == 0 && a < 90 { suspect = .left }
            if spent >= 5 && min(gains.0, gains.1) >= 5 {
                let ratio = Double(gains.0 + gains.1) / (2 * Double(spent))
                if (0.2...8).contains(ratio) { observed.append(ratio) }
            }
        }
        for row in samples {
            guard row.sessionStart == nil, let left = row.left, let right = row.right, let box = row.box else {
                finish(); suspect = nil; continue
            }
            if let old = previous {
                let gap = row.date.timeIntervalSince(old.date)
                if gap > 1200 || gap <= 0 || left < (old.left ?? 0) || right < (old.right ?? 0) || box > (old.box ?? 100) {
                    finish()
                }
            }
            if start == nil { start = row }
            previous = row
            count += 1
            suspect = nil
        }
        finish()
        ratios = Array(observed.suffix(12))
        stalled = suspect
    }

    func refills(box: Int) -> Double? {
        let sorted = ratios.sorted()
        guard sorted.count >= 2, (0...100).contains(box) else { return nil }
        return Double(box) * (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 200
    }
}
