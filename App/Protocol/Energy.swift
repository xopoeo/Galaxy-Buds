import Foundation

struct EnergyPolicy: Codable, Equatable {
    var adaptive = true
    var saver = false
    var followSystem = true
    var night = false
    var start = 23
    var end = 7
    var habit = false
    var forgotten = false

    func quiet(_ hour: Int) -> Bool {
        guard night, start != end else { return false }
        return start < end ? (start..<end).contains(hour) : hour >= start || hour < end
    }

    func interval(base: Int, level: Int?, misses: Int) -> Int {
        guard adaptive, base > 0 else { return base }
        if misses > 0 { return min(1800, base * (1 << min(4, misses))) }
        guard let level else { return base }
        if level >= 70 { return min(1800, base * 2) }
        if level <= 20 { return max(60, base / 2) }
        return base
    }
}

struct RadioDay: Codable {
    let day: Date
    var scans = 0
    var active: Double = 0
    var passive: Double = 0
    var callbacks = 0
    var frames = 0
    var applied = 0
    var busy: [Date] = []
    var summary: String {
        let ratio = frames == 0 ? "—" : "\(100 * (frames - applied) / frames)%"
        return "前台扫描 \(scans) 次 · \(Int(active)) 秒\n后台监听 \(Int(passive)) 秒\n蓝牙回调 \(callbacks) 次\n后台电量帧 \(frames) · 处理 \(applied) · 过滤 \(ratio)"
    }
}

struct DrainWindow: Identifiable {
    let start: Date
    let end: Date
    let drop: Int
    let part: BatteryPart
    var id: String { "\(start.timeIntervalSince1970)-\(part.rawValue)" }
}

extension BatteryHistory {
    func windows() -> [DrainWindow] {
        var rows = [DrainWindow]()
        for (a,b) in zip(samples, samples.dropFirst()) {
            guard (60...1200).contains(b.date.timeIntervalSince(a.date)), a.sessionStart == b.sessionStart else { continue }
            for part in BatteryPart.allCases {
                guard let x = a.level(part), let y = b.level(part), x > y else { continue }
                rows.append(DrainWindow(start: a.date, end: b.date, drop: x-y, part: part))
            }
        }
        return rows
    }
}

extension UsageLog {
    // Require observations on three distinct days near the same hour.
    func usualHour(now: Date, calendar: Calendar = .current) -> Int? {
        var days = [Int: Set<Date>]()
        for s in sessions where s.duration >= 600 && s.start < now && now.timeIntervalSince(s.start) <= 14 * 86400 {
            days[calendar.component(.hour, from: s.start), default: []].insert(calendar.startOfDay(for: s.start))
        }
        return days.keys.filter { (days[$0]?.count ?? 0) >= 3 }.sorted {
            let a = days[$0]?.count ?? 0, b = days[$1]?.count ?? 0
            return a == b ? $0 < $1 : a > b
        }.first
    }
}
