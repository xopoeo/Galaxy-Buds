import AppIntents
import Foundation

struct ReadBudsBattery: AppIntent {
    static var title: LocalizedStringResource = "查询耳机电量"
    static var description = IntentDescription("读取 Galaxy Buds 最近一次保存的电量和采样时间。")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let message: String
        if let reading = Reading.cached {
            let parts: [(String, Int?)] = [("左耳", reading.left), ("右耳", reading.right), ("充电盒", reading.box)]
            let values = parts.compactMap { name, level in level.map { "\(name) \($0)%" } }
            let time = reading.date.formatted(.dateTime.month().day().hour().minute())
            let prefix = Date().timeIntervalSince(reading.date) >= 900 ? "历史电量" : "最近电量"
            message = values.isEmpty ? "暂无读数，请开盒后打开应用刷新。" :
                "\(prefix)，\(time)，" + values.joined(separator: "，")
        } else {
            message = "暂无读数，请开盒后打开 Galaxy Buds 刷新。"
        }
        return .result(value: message, dialog: "\(message)")
    }
}

struct ReadEndurance: AppIntent {
    static var title: LocalizedStringResource = "查询预计续航"
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let text = WidgetMetrics.remaining(.standard, reading: Reading.cached)
        return .result(value: text, dialog: "\(text)")
    }
}

struct ReadUsage: AppIntent {
    static var title: LocalizedStringResource = "查询今日耳机连接时长"
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let text = "今日累计连接 · " + WidgetMetrics.usage(.standard)
        return .result(value: text, dialog: "\(text)")
    }
}

struct BudsShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ReadEndurance(), phrases: ["查询\(.applicationName)预计续航"], shortTitle: "查询预计续航", systemImageName: "hourglass")
        AppShortcut(intent: ReadUsage(), phrases: ["查询\(.applicationName)今日使用时长"], shortTitle: "查询今日连接时长", systemImageName: "clock")
        AppShortcut(intent: ReadBudsBattery(), phrases: [
            "查询\(.applicationName)电量",
            "\(.applicationName)还有多少电"
        ], shortTitle: "查询耳机电量", systemImageName: "earbuds")
    }
}
