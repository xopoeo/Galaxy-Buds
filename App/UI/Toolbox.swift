import SwiftUI
import UserNotifications
import Observation

enum BudsPage: String, CaseIterable, Identifiable {
    case home = "耳机", history = "历史", tools = "工具", place = "位置", sound = "声音", features = "功能", more = "设置"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .home: return "earbuds"
        case .history: return "chart.xyaxis.line"
        case .tools: return "wrench.and.screwdriver"
        case .place: return "mappin.and.ellipse"
        case .sound: return "slider.horizontal.3"
        case .features: return "square.grid.2x2"
        case .more: return "gearshape"
        }
    }
}

@Observable final class PageLayout {
    static let shared = PageLayout()
    var order = BudsPage.allCases {
        didSet { UserDefaults.standard.set(order.map(\.rawValue), forKey: "tabs19") }
    }
    var hidden = Set<BudsPage>() {
        didSet { UserDefaults.standard.set(hidden.map(\.rawValue), forKey: "hidden19") }
    }
    init() { reload() }
    func reload() {
        var tabs: [BudsPage] = []
        for value in UserDefaults.standard.stringArray(forKey: "tabs19") ?? [] {
            if let page = BudsPage(rawValue: value), !tabs.contains(page) { tabs.append(page) }
        }
        order = tabs + BudsPage.allCases.filter { !tabs.contains($0) }
        hidden = Set((UserDefaults.standard.stringArray(forKey: "hidden19") ?? []).compactMap(BudsPage.init(rawValue:))).subtracting([.home,.more])
    }
}

struct PageEditor: View {
    let layout = PageLayout.shared
    var body: some View {
        List {
            Section {
                ForEach(layout.order) { tab in
                    HStack {
                        Button {
                            if layout.hidden.contains(tab) { layout.hidden.remove(tab) }
                            else { layout.hidden.insert(tab) }
                        } label: {
                            Image(systemName: layout.hidden.contains(tab) ? "eye.slash" : "eye")
                        }.buttonStyle(.borderless).disabled(tab == .home || tab == .more)
                        Label(tab.rawValue, systemImage: tab.icon)
                    }
                }.onMove { layout.order.move(fromOffsets: $0, toOffset: $1) }
            } footer: { Text("拖动排序，点眼睛隐藏。位置及控制相关页面只在可用时显示。") }
            Button("恢复默认") { layout.order = BudsPage.allCases; layout.hidden = [] }
        }.environment(\.editMode,.constant(.active)).navigationTitle("底部导航")
    }
}

struct GuideView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section("01  配对与读取") {
                    Label("先在 iPhone 设置的蓝牙页面连接耳机。", systemImage: "earbuds")
                    Text("允许应用使用蓝牙，打开充电盒后下拉刷新。仅看到一只耳机时，也可点电量环查看详情。")
                }
                Section("02  权限由你选择") {
                    Text("位置仅用于记录上次发现地点。通知用于提醒。麦克风只在主动录音测试时使用。")
                }
                Section("03  快捷查看") {
                    Text("长按桌面，选择编辑、添加小组件，搜索「耳机电量」。iOS 18 起也可长按控制中心添加同名入口。")
                    Text("侧载需保留扩展和可用的 App Group 才能共享桌面读数。可在设置中开启实时活动。")
                }
                Section("04  找不到耳机？") {
                    Text("读到过电量后进入工具页，启动近距离查找。合盖或停止广播时可能没有信号。")
                }
                Button("开始使用") { dismiss() }.frame(maxWidth: .infinity)
            }.navigationTitle("欢迎使用 Galaxy Buds")
        }
    }
}

struct Toolbox: View {
    @ObservedObject var bt: BluetoothMonitor
    @State private var guide = false
    var body: some View {
        NavigationStack {
            List {
                Section("查找与测试") {
                    NavigationLink { RadarView(bt: bt, signal: bt.radar) } label: { Label("近距离查找", systemImage: "dot.radiowaves.left.and.right") }
                    NavigationLink { AudioTools() } label: { Label("声道、麦克风与延迟", systemImage: "waveform") }
                    NavigationLink { SpatialBuds() } label: { Label("旋转查看耳机", systemImage: "cube") }
                }
                Section("使用助手") {
                    NavigationLink { HealthCenter(bt: bt) } label: { Label("电池健康中心", systemImage: "battery.75percent") }
                    NavigationLink { EventHistory(rows: BudsEvent.timeline(bt.usage, bt.history)) } label: { Label("状态时间线", systemImage: "clock.arrow.circlepath") }
                    NavigationLink { RoutineView(bt: bt) } label: { Label("场景、充电与睡眠提醒", systemImage: "moon.stars") }
                    NavigationLink { CareView() } label: { Label("清洁指南与提醒", systemImage: "sparkles") }
                }
                Section("我的设备") {
                    NavigationLink { WidgetOptions() } label: { Label("桌面小组件与快捷指令", systemImage: "square.grid.2x2") }
                    NavigationLink { BackupView(bluetooth: bt) } label: { Label("备份与恢复", systemImage: "externaldrive") }
                    Button { guide = true } label: { Label("使用引导", systemImage: "book") }
                }
            }.navigationTitle("工具箱")
        }.sheet(isPresented: $guide) { GuideView() }
    }
}

private enum LocalReminder {
    static func schedule(_ id: String, _ body: String, seconds: Int, repeatIt: Bool) async throws {
        let center = UNUserNotificationCenter.current()
        guard try await center.requestAuthorization(options: [.alert,.sound]) else { throw CocoaError(.userCancelled) }
        let text = UNMutableNotificationContent()
        text.title = "Galaxy Buds"; text.body = body; text.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: Double(seconds), repeats: repeatIt)
        try await center.add(UNNotificationRequest(identifier: id, content: text, trigger: trigger))
    }
    static func cancel(_ key: String) { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [key]) }
}

struct RoutineView: View {
    @ObservedObject var bt: BluetoothMonitor
    @State private var minutes = 30
    @State private var error = ""
    @AppStorage("sleepEnd19") private var end = 0.0
    var body: some View {
        Form {
            Section("场景推测") {
                let guess = bt.usage.suggestion(at: Date(), labels: bt.scenes)
                Text(guess.map { "此时常用场景 · " + $0 } ?? "等待相近时段至少三次一致的场景标记")
                if let guess, let session = bt.currentSession {
                    Button("将本次连接标记为\(guess)") { bt.scenes[String(session.start.timeIntervalSince1970)] = guess }
                }
                NavigationLink("标记连接场景") { EnergyView(bt: bt) }
            }
            Section("建议充电时间") {
                if let hour = bt.usage.usualHour(now: Date()) {
                    let topUp = bt.trip(hours: 1, now: Date())?.topUp
                    let lead = min(720, max(10, (topUp ?? 20) + 10))
                    let t = (hour * 60 + 1440 - lead) % 1440
                    Text(String(format: "常用时段 %02d:00 · 建议 %02d:%02d 检查电量", hour, t / 60, t % 60))
                    Text(topUp == nil ? "按习惯提前半小时检查。" : "按连续使用一小时的补电估算，另留 10 分钟。").font(.caption)
                } else { Text("近两周在同一小时有至少三天的有效连接后，显示建议。") }
                Toggle("常用时段前提醒", isOn: $bt.energy.habit).disabled(!bt.alertsEnabled)
                if !bt.alertsEnabled { Text("需先在设置开启电量提醒。").font(.caption) }
            }
            Section("睡眠倒计时") {
                TimelineView(.explicit([Date(), Date(timeIntervalSince1970: end)].sorted())) { tick in
                    if end > tick.date.timeIntervalSince1970 {
                        Text(Date(timeIntervalSince1970: end), style: .timer).font(.title.monospacedDigit())
                        Button("取消提醒") { LocalReminder.cancel("sleep19"); end = 0 }
                    } else {
                        Stepper("\(minutes) 分钟", value: $minutes, in: 5...120, step: 5)
                        Button("开始计时") {
                            let duration = minutes * 60
                            Task {
                                do {
                                    try await LocalReminder.schedule("sleep19", "到休息时间了，记得摘下耳机。", seconds: duration, repeatIt: false)
                                    end = Date().timeIntervalSince1970 + Double(duration); error = ""
                                } catch { self.error = "请检查通知权限" }
                            }
                        }
                    }
                }
                Text("到时发送本地通知，不会停止其他应用的音乐。").font(.caption)
                if !error.isEmpty { Text(error) }
            }
        }.navigationTitle("使用助手")
    }
}

struct CareView: View {
    @AppStorage("careDays19") private var current = 0
    @AppStorage("cleanEvery19") private var days = 7
    @State private var message = ""
    var body: some View {
        Form {
            Section("清洁步骤") {
                Text("1. 断开充电，轻轻取下耳塞套。")
                Text("2. 用干燥软布轻拭网罩。用干棉签清洁耳机传感器和盒内充电触点。")
                Text("3. 不用尖锐工具，避免液体进入开孔。确认干燥后装回耳塞套。")
                Link("三星清洁指南", destination: URL(string: "https://www.samsung.com/us/support/answer/ANS10001320/")!)
            }
            Section("周期提醒") {
                Stepper("每 \(days) 天", value: $days, in: 1...60)
                Button("从今天开始提醒") {
                    let n = days
                    Task {
                        do {
                            try await LocalReminder.schedule("care19", "记得清洁耳机和充电触点。", seconds: n*86400, repeatIt: true)
                            current = n; message = ""
                        } catch { message = "请检查通知权限" }
                    }
                }
                if current > 0 { Button("关闭每 \(current) 天的提醒") { LocalReminder.cancel("care19"); current = 0 } }
                if !message.isEmpty { Text(message) }
            }
        }.navigationTitle("清洁与保养")
    }
}
