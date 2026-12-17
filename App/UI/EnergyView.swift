import SwiftUI
import UIKit

struct EnergyView: View {
    @ObservedObject var bt: BluetoothMonitor
    @AppStorage("simple17") private var simple = false
    @AppStorage("desk17") private var desk = true
    @State private var iconError = ""
    @State private var icon = UIApplication.shared.alternateIconName
    private let labels = ["通勤","运动","游戏","办公","其他"]

    var body: some View {
        Form {
            Section("节能策略") {
                Toggle("智能刷新与失败退避", isOn: $bt.energy.adaptive)
                Toggle("极致省电", isOn: $bt.energy.saver)
                Toggle("跟随系统低电量模式", isOn: $bt.energy.followSystem)
                Toggle("夜间休眠", isOn: $bt.energy.night)
                if bt.energy.night {
                    Stepper("开始  \(bt.energy.start) 时", value: $bt.energy.start, in: 0...23)
                    Stepper("结束  \(bt.energy.end) 时", value: $bt.energy.end, in: 0...23)
                    if bt.energy.start == bt.energy.end { Text("起止时间相同，休眠不生效。") }
                }
                Text(bt.saving ? "节能中 · 暂停自动扫描、普通后台监听、位置采集和电量动效。仍可手动刷新。" :
                    "定时刷新间隔 \(bt.cadence == 0 ? "手动" : "\(bt.cadence) 秒") · 连续未读到 \(bt.misses) 次")
                Text("以设置中的间隔为基准。双耳最低读数 ≥70% 时加倍，≤20% 时减半。未读到时逐次延长，最长 30 分钟。").font(.caption).foregroundStyle(.secondary)
            }
            Section("提醒") {
                Toggle("电量提醒总开关", isOn: $bt.alertsEnabled)
                Toggle("常用时段前提醒充电", isOn: $bt.energy.habit).disabled(!bt.alertsEnabled)
                Toggle("断开后提醒检查耳机", isOn: $bt.energy.forgotten).disabled(!bt.alertsEnabled)
                if let hour = bt.usage.usualHour(now: Date()) { Text("常用时段约 \(hour) 点") }
                Text("近两周至少 3 天在同一小时连接满 10 分钟后学习习惯。提前 3 小时内读到单耳 ≤30% 时，最早提前半小时提醒。音频连接满 2 分钟后断开，90 秒内未检测到重连或充电时提醒。系统挂起可能导致漏报或误报。").font(.caption)
            }
            Section("首页与图标") {
                Toggle("极简首页", isOn: $simple)
                Toggle("横屏桌面模式", isOn: $desk)
                if UIApplication.shared.supportsAlternateIcons {
                    Button(icon == nil ? "切换为 Buds 图标" : "恢复 Wear 图标") {
                        UIApplication.shared.setAlternateIconName(icon == nil ? "AppIcon" : nil) { error in
                            DispatchQueue.main.async {
                                iconError = error?.localizedDescription ?? ""
                                icon = UIApplication.shared.alternateIconName
                            }
                        }
                    }
                    if !iconError.isEmpty { Text(iconError).font(.caption) }
                }
            }
            TodayStats(bt: bt)
            sceneRows
            EnduranceCard(log: bt.endurance)
        }.navigationTitle("节能与数据中心")
    }

    private func rates(for label: String) -> [Double] {
        bt.usage.sessions.compactMap { s -> Double? in
            guard bt.scenes[String(s.start.timeIntervalSince1970)] == label, s.duration >= 600,
                  let drop = [s.leftDrain?.used, s.rightDrain?.used].compactMap({ $0 }).max(), drop > 0 else { return nil }
            return Double(drop) * 3600 / s.duration
        }
    }

    private var sceneRows: some View {
        Section("连接场景 · 最近 20 次") {
            ForEach(bt.usage.sessions.suffix(20).reversed(), id: \.start) { s in
                let key = String(s.start.timeIntervalSince1970)
                Picker(s.start.formatted(date: .abbreviated, time: .shortened), selection: Binding(
                    get: { bt.scenes[key] ?? "" }, set: { bt.scenes[key] = $0.isEmpty ? nil : $0 }
                )) {
                    Text("未标记").tag("")
                    ForEach(labels, id: \.self) { Text($0).tag($0) }
                }
            }
            ForEach(labels, id: \.self) { label in
                let rates = self.rates(for: label)
                if !rates.isEmpty {
                    LabeledContent(label, value: String(format: "约 %.1f%% / 小时 · %d 次", rates.reduce(0,+)/Double(rates.count), rates.count))
                }
            }
            Text("按每段连接中掉电较多的一耳估算，忽略不足 10 分钟或无下降记录的连接。").font(.caption)
        }
    }
}

private struct TodayStats: View {
    @ObservedObject var bt: BluetoothMonitor
    var body: some View {
        let now = Date()
        let day = Calendar.current.startOfDay(for: now)
        let radio = bt.radioDays.last(where: { $0.day == day }) ?? RadioDay(day: day)
        let rows = bt.history.windows().filter { $0.start >= day }
        Section("今日 · 观测数据") {
            LabeledContent("音频连接", value: "\(Int(bt.usage.duration(in: DateInterval(start: day, end: now))/60)) 分钟")
            ForEach(BatteryPart.allCases) { part in
                let drop = rows.filter { $0.part == part }.reduce(0) { $0 + $1.drop }
                LabeledContent(part.rawValue + "累计下降", value: drop > 0 ? "\(drop) 个百分点" : "未观测到")
            }
            Text(radio.summary).monospacedDigit()
            Text("按结束日汇总已结束的扫描和后台监听。扫描负载不能换算为手机耗电量。").font(.caption)
            ShareLink(item: "Galaxy Buds · 今日运行摘要\n" + radio.summary) { Label("分享匿名统计", systemImage: "square.and.arrow.up") }
        }
        Section("异常线索 · 今日") {
            ForEach(Array(rows.filter { $0.drop >= 10 && $0.end.timeIntervalSince($0.start) <= 600 }.suffix(8))) { w in
                Text("\(w.start.formatted(date: .omitted, time: .shortened)) – \(w.end.formatted(date: .omitted, time: .shortened))  \(w.part.rawValue)下降 \(w.drop)%")
            }
            ForEach(radio.busy, id: \.self) { date in
                Text("\(date.formatted(date: .omitted, time: .shortened))  高频蓝牙回调")
            }
            Text("标记 10 分钟内单次下降至少 10 个百分点，或持续至少 10 秒且每秒平均 ≥40 次回调的扫描。").font(.caption)
        }
        Section("近 7 天扫描记录") {
            ForEach(bt.radioDays.reversed(), id: \.day) { r in
                DisclosureGroup(r.day.formatted(date: .abbreviated, time: .omitted)) { Text(r.summary) }
            }
        }
    }
}
