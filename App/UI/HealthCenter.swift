import SwiftUI
import Charts

struct HealthCenter: View {
    @ObservedObject var bt: BluetoothMonitor
    var body: some View {
        List {
            Section {
                ForEach(BatteryPart.allCases) { part in
                    NavigationLink {
                        BatteryDetail(bt: bt, part: part)
                    } label: {
                        HStack {
                            Label(part.rawValue, systemImage: part.icon)
                            Spacer()
                            Text(bt.levels[part].map { "\($0)%" } ?? "—").foregroundStyle(.secondary)
                        }
                    }
                }
            } header: { Text("最近读数 · 点按查看趋势") }
            Section("左右耳对比") {
                ForEach([BatteryPart.left,.right]) { part in
                    let rows = bt.endurance.days.filter { $0.left == (part == .left) }
                    if let hours = EnduranceLog.hours(Array(rows.suffix(7))) {
                        LabeledContent(part.rawValue + "等效续航", value: String(format: "%.1f 小时", hours))
                        if rows.count >= 14, let first = EnduranceLog.hours(Array(rows.prefix(7))) {
                            LabeledContent("相对早期", value: String(format: "%.0f%%", hours / first * 100))
                        }
                    } else { Text(part.rawValue + "尚无有效放电记录") }
                }
                Text("按最近 7 个有效日折算。满 14 个有效日后与最早 7 日比较。音量与使用场景会影响结果，不能代表硬件健康度。").font(.caption)
            }
            Section("充电诊断") {
                if let stalled = bt.caseLearning.stalled { Text("最近记录提示\(stalled.rawValue)可能未充入电量。") }
                ForEach([BatteryPart.left,.right]) { part in
                    let notes = bt.history.chargeNotes(part)
                    Text(part.rawValue + " · " + (notes.isEmpty ? "暂无明确异常记录" : notes.joined(separator: "\n")))
                }
                if let refills = bt.caseLearning.refills(box: 100) {
                    Text(String(format: "满盒预计可为双耳充满 %.1f 次", refills))
                } else { Text("满盒补电能力需要至少两段有效记录。") }
            }
            EnduranceCard(log: bt.endurance)
        }.navigationTitle("电池健康中心")
    }
}

struct BatteryDetail: View {
    @ObservedObject var bt: BluetoothMonitor
    let part: BatteryPart
    var body: some View {
        let now = Date()
        let rows = bt.history.samples.filter { $0.date >= now.addingTimeInterval(-18000) && $0.level(part) != nil }
        List {
            Section("最近读数") {
                LabeledContent(part.rawValue, value: bt.levels[part].map { "\($0)%" } ?? "暂无读数")
                if let date = bt.lastReading { Text(date.formatted()).foregroundStyle(.secondary) }
                if let estimate = bt.forecast(part, now: now) {
                    let charging = bt.isCharging(part)
                    LabeledContent(charging ? "预计充满" : "预计用尽", value: estimate.clock(at: now))
                    LabeledContent(charging ? "充电速度" : "放电速度", value: String(format: "%.1f%% / 小时", estimate.perHour))
                    Text(estimate.basis).font(.caption)
                    if !charging {
                        let count = estimate.calibration.ratios.count
                        if count >= 3 {
                            LabeledContent("放电速度修正", value: String(format: "%+.1f%%", (estimate.calibration.factor - 1) * 100))
                        } else {
                            Text("校准进度 \(count)/3 · 每段需至少 40 分钟连续放电，前后两段均有足够电量变化。").font(.caption)
                        }
                    }
                } else { Text("连续采样并观测到电量变化后可估算速度。").font(.caption) }
            }
            Section("近 5 小时") {
                if rows.count > 1 {
                    Chart(rows, id: \.date) { row in
                        if let n = row.level(part) {
                            LineMark(x: .value("时间", row.date), y: .value("电量", n))
                                .symbol(.circle).symbolSize(12)
                        }
                    }.chartYScale(domain: 0...100).frame(height: 175)
                } else { Text("等待更多读数") }
            }
            if part != .chargingCase {
                Section("近 30 天等效满电续航") {
                    let days = bt.endurance.days.filter { $0.left == (part == .left) && $0.day >= now.addingTimeInterval(-30*86400) }
                    if days.isEmpty { Text("尚无有效放电记录") }
                    else {
                        Chart(days) { day in
                            BarMark(x: .value("日期", day.day, unit: .day), y: .value("小时", day.hours))
                                .cornerRadius(4)
                        }.frame(height: 140)
                    }
                }
            } else {
                Section("满盒补电能力 · 最近有效记录") {
                    if bt.caseLearning.ratios.isEmpty { Text("暂无完整补电片段") }
                    else {
                        Chart(Array(bt.caseLearning.ratios.indices), id: \.self) { i in
                            BarMark(x: .value("片段", i+1), y: .value("次数", bt.caseLearning.ratios[i]))
                        }.frame(height: 130)
                    }
                }
            }
        }.navigationTitle(part.rawValue + "详情").navigationBarTitleDisplayMode(.inline)
    }
}

struct EventHistory: View {
    let rows: [BudsEvent]
    var body: some View {
        List {
            if rows.isEmpty { Text("连接耳机并读取电量后会生成时间线。") }
            ForEach(rows) { row in
                Label {
                    VStack(alignment: .leading) {
                        Text(row.title)
                        Text(row.date.formatted()).font(.caption).foregroundStyle(.secondary)
                    }
                } icon: { Image(systemName: row.icon) }
            }
        }.navigationTitle("状态时间线")
    }
}
