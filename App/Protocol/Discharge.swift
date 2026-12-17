import Foundation

struct DischargeDay: Identifiable {
    let day: Date
    let part: BatteryPart
    var seconds: TimeInterval = 0
    var drop = 0
    var id: String { "\(day.timeIntervalSince1970)-\(part.rawValue)" }
    var rate: Double { seconds > 0 ? Double(drop) * 3600 / seconds : 0 }
}

extension BatteryHistory {
    /// Split on midnight, missing readings, charging or a gap over 20 minutes.
    /// Aggregate drops and time before dividing so short runs don't dominate.
    func dischargeDays(now: Date, calendar: Calendar = .current) -> [DischargeDay] {
        let today = calendar.startOfDay(for: now)
        guard let cutoff = calendar.date(byAdding: .day, value: -13, to: today) else { return [] }
        var output: [DischargeDay] = []
        for part in [BatteryPart.left, .right] {
            var first: (Date, Int)?
            var previous: (Date, Int)?
            var day: DischargeDay?
            func finishRun() {
                if let start = first, let end = previous {
                    let elapsed = end.0.timeIntervalSince(start.0)
                    let drop = start.1 - end.1
                    if elapsed >= 1200 && drop >= 2 {
                        day?.seconds += elapsed
                        day?.drop += drop
                    }
                }
                first = nil
                previous = nil
            }
            var lastSession: Date?
            for sample in samples where sample.date >= cutoff && sample.date <= now {
                if sample.sessionStart != lastSession { finishRun() }
                lastSession = sample.sessionStart
                let date = calendar.startOfDay(for: sample.date)
                if day?.day != date {
                    finishRun()
                    if let day, day.seconds > 0 { output.append(day) }
                    day = DischargeDay(day: date, part: part)
                }
                guard let level = sample.level(part) else { finishRun(); continue }
                if let last = previous {
                    let gap = sample.date.timeIntervalSince(last.0)
                    if gap <= 0 || gap > 1200 || level > last.1 { finishRun() }
                }
                if first == nil { first = (sample.date, level) }
                previous = (sample.date, level)
            }
            finishRun()
            if let day, day.seconds > 0 { output.append(day) }
        }
        return output
    }
}

struct FullChargeGate {
    private var notified = Set<BatteryPart>()
    private var previous: [BatteryPart: Int] = [:]

    mutating func reachedFull(_ part: BatteryPart, level: Int, charging: Bool) -> Bool {
        let old = previous.updateValue(level, forKey: part)
        if level < 95 { notified.remove(part) }
        guard level == 100, charging || (old ?? 100) < 100 else { return false }
        return notified.insert(part).inserted
    }
}
