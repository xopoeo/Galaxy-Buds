import Foundation
import UserNotifications

/// 电量历史的磁盘存储。
enum BatteryHistoryStore {
    private static var url: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("battery-history.json")
    }

    static func replace(_ history: BatteryHistory) throws {
        try JSONEncoder().encode(history).write(to: url, options: .atomic)
    }

    static func load() -> BatteryHistory {
        guard let data = try? Data(contentsOf: url),
              let history = try? JSONDecoder().decode(BatteryHistory.self, from: data) else { return BatteryHistory() }
        return history
    }

    static func save(_ history: BatteryHistory) {
        guard let data = try? JSONEncoder().encode(history) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

/// 使用记录的磁盘存储。
enum UsageStore {
    private static var url: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("usage-log.json")
    }

    static func replace(_ usage: UsageLog) throws {
        try JSONEncoder().encode(usage).write(to: url, options: .atomic)
    }

    static func load() -> UsageLog {
        guard let data = try? Data(contentsOf: url),
              let log = try? JSONDecoder().decode(UsageLog.self, from: data) else { return UsageLog() }
        return log
    }

    static func save(_ log: UsageLog) {
        guard let data = try? JSONEncoder().encode(log) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

/// 低电量和充满提醒。只在应用运行并收到新电量时才会触发。
final class BatteryAlerts {
    private final class Delegate: NSObject, UNUserNotificationCenterDelegate {
        /// 应用在前台时也显示横幅。
        func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
            completionHandler([.banner, .sound])
        }
    }

    private static let delegate = Delegate()
    private var lowNotified: Set<BatteryPart> = []
    private var fullGate = FullChargeGate()
    private static let restID = "buds-listening-break"

    init() {
        UNUserNotificationCenter.current().delegate = Self.delegate
    }

    func requestAuthorization(completion: @escaping (Bool) -> Void) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            DispatchQueue.main.async { completion(granted) }
        }
    }

    func resetLow() { lowNotified.removeAll() }

    func reset() {
        resetLow()
        fullGate = FullChargeGate()
    }

    func scheduleBreak(minutes: Int?, report: @escaping (String) -> Void) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.restID])
        guard let minutes else { return }
        let content = UNMutableNotificationContent()
        content.title = "听歌休息提醒"
        content.body = "耳机连接计时已满 \(minutes) 分钟，休息一下吧。"
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(minutes * 60), repeats: false)
        center.add(UNNotificationRequest(identifier: Self.restID, content: content, trigger: trigger)) { error in
            let text = error.map { "安排失败：\($0.localizedDescription)" } ?? "已安排 \(minutes) 分钟后提醒"
            DispatchQueue.main.async { report(text) }
        }
    }

    func evaluate(levels: [BatteryPart: Int], isCharging: (BatteryPart) -> Bool, threshold: Int,
                  fullParts: Set<BatteryPart>,
                  log: (String) -> Void) {
        for part in BatteryPart.allCases {
            guard let level = levels[part] else { continue }
            let charging = isCharging(part)

            if level <= threshold, !charging {
                if lowNotified.insert(part).inserted {
                    post(title: "\(part.rawValue)电量低", body: LowMessage.render(UserDefaults.standard.string(forKey: "lowText18") ?? "", part: part, level: level), id: "low-\(part.rawValue)")
                    log("低电量提醒：\(part.rawValue) \(level)%")
                }
            } else if level > threshold + 5 || charging {
                lowNotified.remove(part)
            }

            if fullGate.reachedFull(part, level: level, charging: charging), fullParts.contains(part) {
                post(title: "\(part.rawValue)已充满", body: "\(part.rawValue)电量 100%。", id: "full-\(part.rawValue)")
                log("充满提醒：\(part.rawValue)")
            }
        }
    }

    func checkContact(_ part: BatteryPart) {
        post(title: "请检查\(part.rawValue)充电接触", body: "另一侧电量持续上升，\(part.rawValue)没有变化。请确认两耳都已放好。", id: "buds-contact")
    }

    func imbalance(_ part: BatteryPart) {
        post(title: "左右耳耗电差异较大", body: "\(part.rawValue)耗电较快，可检查佩戴和通话使用情况。", id: "buds-drain")
    }

    private func post(title: String, body: String, id: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
