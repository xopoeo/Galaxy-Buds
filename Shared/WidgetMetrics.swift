import Foundation

enum WidgetMetrics {
    static let layout = "widgetLayout19"
    static let style = "widgetStyle19"
    static func publish(_ key: String, value: String) {
        Reading.defaults?.set(value, forKey: key)
    }

    static func storeUsage(_ seconds: Double, at now: Date) {
        for prefs in [UserDefaults.standard,Reading.defaults].compactMap({ $0 }) {
            prefs.set(now, forKey: "usageDate19")
            prefs.set(Int(seconds/60), forKey: "usageMinutes19")
        }
    }
    static func usage(_ prefs: UserDefaults?) -> String {
        guard let date = prefs?.object(forKey: "usageDate19") as? Date, Calendar.current.isDateInToday(date) else { return "暂无今日记录" }
        let m = prefs?.integer(forKey: "usageMinutes19") ?? 0
        return "\(m/60) 小时 \(m%60) 分钟"
    }
    static func storeEnd(_ end: Date?) {
        for prefs in [UserDefaults.standard,Reading.defaults].compactMap({ $0 }) {
            if (prefs.object(forKey: "finish19") as? Date) != end { prefs.set(end, forKey: "finish19") }
        }
    }
    static func remaining(_ prefs: UserDefaults?, reading: Reading?) -> String {
        guard let reading, (0..<900).contains(Date().timeIntervalSince(reading.date)),
              let date = prefs?.object(forKey: "finish19") as? Date, date.timeIntervalSinceNow > 0 else { return "暂无有效估算" }
        return "约可用至 " + date.formatted(date: .omitted, time: .shortened)
    }
}
