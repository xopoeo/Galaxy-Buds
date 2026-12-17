import Foundation

struct BudsEvent: Identifiable {
    let date: Date
    let title: String
    let icon: String
    var id: String { "\(date.timeIntervalSince1970)-\(title)" }

    static func timeline(_ usage: UsageLog, _ history: BatteryHistory) -> [BudsEvent] {
        var rows: [BudsEvent] = []
        for s in usage.sessions.suffix(150) {
            rows.append(Self(date: s.start, title: "音频连接", icon: "earbuds"))
            if let end = s.end { rows.append(Self(date: end, title: "连接记录结束", icon: "pause.circle")) }
        }
        let recent = history.samples.suffix(301)
        for (a,b) in zip(recent,recent.dropFirst()) {
            for part in BatteryPart.allCases {
                guard let x = a.level(part), let y = b.level(part), x != y else { continue }
                let charging = y > x && b.date.timeIntervalSince(a.date) <= 1200
                let suffix = charging ? " · 疑似补电" : ""
                rows.append(Self(date: b.date, title: "\(part.rawValue) \(x)% → \(y)%\(suffix)",
                                 icon: charging ? "bolt.fill" : "battery.50percent"))
            }
        }
        return Array(rows.sorted { $0.date > $1.date }.prefix(300))
    }
}

extension UsageLog {
    func suggestion(at now: Date, labels: [String:String], calendar: Calendar = .current) -> String? {
        let hour = calendar.component(.hour, from: now)
        var votes = [String:Int]()
        for row in sessions where row.start < now && row.duration >= 600 {
            let d = abs(calendar.component(.hour, from: row.start) - hour)
            if min(d,24-d) <= 1, let label = labels[String(row.start.timeIntervalSince1970)] {
                votes[label, default: 0] += 1
            }
        }
        guard let best = votes.max(by: { $0.value < $1.value }), best.value >= 3,
              best.value * 2 > votes.values.reduce(0,+) else { return nil }
        return best.key
    }
}

extension BatteryHistory {
    func chargeNotes(_ part: BatteryPart) -> [String] {
        var notes = [String]()
        let rows = samples.suffix(500)
        var slow = false, leak = false
        for (a,b) in zip(rows,rows.dropFirst()) {
            let gap = b.date.timeIntervalSince(a.date)
            guard (600...1200).contains(gap), a.sessionStart == nil, b.sessionStart == nil,
                  let x = a.level(part), let y = b.level(part), let c = a.box, let z = b.box else { continue }
            if part != .chargingCase && c > z {
                slow = slow || (x < 80 && y > x && y - x <= 2)
                leak = leak || x-y >= 5
            }
        }
        if slow { notes.append("曾出现盒电量下降、耳机在 10–20 分钟内只上升 1–2 个百分点的记录。可检查充电接触。") }
        if leak { notes.append("未记录音频连接时，曾出现盒电量与耳机电量同时下降，耳机下降至少 5 个百分点。无法确认耳机是否在盒内。") }
        return notes
    }
}
