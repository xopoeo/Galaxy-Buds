import SwiftUI
import CoreBluetooth

struct TripCard: View {
    @ObservedObject var bluetooth: BluetoothMonitor
    @AppStorage("tripHours") private var hours = 3
    let now: Date

    private var fresh: Bool {
        guard bluetooth.state == .poweredOn, let date = bluetooth.lastReading else { return false }
        return now.timeIntervalSince(date) < 900 && !bluetooth.awaitingFresh
    }

    private var plan: TripPlan? {
        fresh ? bluetooth.trip(hours: hours, now: now) : nil
    }

    @AppStorage("tripExpanded") private var expanded = false

    private var summary: String {
        guard let plan else { return fresh ? "等待更多样本" : "需刷新电量" }
        return plan.shortfall == 0 ? "预计够用" : "还差 \(plan.shortfall) 分钟"
    }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            details.padding(.top, 10)
        } label: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    Label("出行检查", systemImage: "suitcase").font(.headline).fixedSize()
                    Spacer(minLength: 0)
                    result.fixedSize()
                }
                VStack(alignment: .leading, spacing: 5) {
                    Label("出行检查", systemImage: "suitcase").font(.headline)
                    result
                }
            }
            .frame(minHeight: 44)
        }
        .tint(Theme.accent2)
        .card(padding: 14)
    }

    private var result: some View {
        Text("\(hours) 小时 · \(summary)")
            .font(.footnote.weight(.medium)).monospacedDigit()
            .foregroundStyle(plan == nil ? Color.secondary : (plan?.shortfall == 0 ? Theme.good : Theme.warning))
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            Stepper("计划使用 \(hours) 小时", value: $hours, in: 1...8)
            if let plan {
                let enough = plan.shortfall == 0
                ProgressView(value: min(1.0, Double(plan.available) / Double(hours * 60)))
                    .tint(enough ? Theme.good : Theme.warning)
                Text("双耳预计可用 \(plan.available / 60) 小时 \(plan.available % 60) 分钟")
                if plan.exceedsFull {
                    Text("预计满电也无法连续使用这么久，建议途中补电。")
                } else if let minutes = plan.topUp {
                    Text("按记录的充电速度，建议出发前再充约 \(minutes) 分钟。")
                }
            } else {
                Text(fresh ? "需要双耳读数和连续放电记录。日常使用后会自动学习。" : "请开盒并刷新电量后再检查。")
                    .foregroundStyle(.secondary)
            }
            Divider()
            if fresh, let box = bluetooth.levels[.chargingCase], let n = bluetooth.caseLearning.refills(box: box) {
                Text(String(format: "充电盒约可为双耳充满 %.1f 次", n)).font(.subheadline.bold())
                Text("根据最近 \(bluetooth.caseLearning.ratios.count) 段双耳补电记录估算，不计入连续续航。")
                    .foregroundStyle(.secondary)
            } else {
                Text("充电盒续充次数需要至少两段双耳同时充电、盒电量下降的完整记录。")
                    .foregroundStyle(.secondary)
            }
        }.font(.footnote)
    }
}

struct EnduranceCard: View {
    let log: EnduranceLog
    @State private var left = true
    private var records: [EnduranceDay] { log.days.filter { $0.left == left } }

    var body: some View {
        let rows = records
        VStack(alignment: .leading, spacing: 12) {
            Text("长期续航观察").font(.headline)
            Picker("耳机", selection: $left) {
                Text("左耳").tag(true)
                Text("右耳").tag(false)
            }.pickerStyle(.segmented)
            if let recent = EnduranceLog.hours(Array(rows.suffix(7))) {
                LabeledContent("近期等效满电续航", value: String(format: "%.1f 小时", recent))
                if rows.count >= 14, let first = EnduranceLog.hours(Array(rows.prefix(7))) {
                    LabeledContent("最早 7 个有效日", value: String(format: "%.1f 小时", first))
                    LabeledContent("较早期变化", value: String(format: "%+.1f%%", 100 * (recent / first - 1)))
                }
                let cycles = Double(rows.reduce(0) { $0 + $1.drop }) / 100
                LabeledContent("已观察到的等效放电", value: String(format: "%.1f 次", cycles))
            }
            Text("已记录 \(rows.count) 个有效日。以近 7 个有效日与最早 7 日比较，至少需要 14 日。仅统计有效放电片段，不能代表硬件健康度或真实循环次数。")
                .font(.caption).foregroundStyle(.secondary)
        }.card()
    }
}

struct ListeningCalendar: View {
    let usage: UsageLog
    @State private var selected: Date?
    @State private var monthOffset = 0

    var body: some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let month = cal.date(byAdding: .month, value: monthOffset, to: today) ?? today
        let first = cal.dateInterval(of: .month, for: month)?.start ?? month
        let padding = (cal.component(.weekday, from: first) + 5) % 7
        let count = cal.range(of: .day, in: .month, for: month)?.count ?? 30
        let days = usage.dailyTotals(days: 30, now: today, calendar: cal)
        let totals = Dictionary(uniqueKeysWithValues: days.map { ($0.day, $0.seconds) })
        let earliest = days.first?.day ?? today
        let chosen = selected ?? today
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("听歌日历").font(.headline)
                Spacer()
                Button { monthOffset -= 1; selected = cal.date(byAdding: .day, value: -1, to: first) } label: { Image(systemName: "chevron.left") }
                    .disabled(first <= earliest).accessibilityLabel("上个月")
                Text(first.formatted(.dateTime.year().month())).font(.subheadline)
                Button { monthOffset += 1; selected = min(today, cal.date(byAdding: .month, value: 1, to: first) ?? today) } label: { Image(systemName: "chevron.right") }
                    .disabled(monthOffset == 0).accessibilityLabel("本月")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 7), spacing: 5) {
                ForEach(Array("一二三四五六日"), id: \.self) { Text(String($0)).font(.caption) }
                ForEach(0..<padding, id: \.self) { _ in Color.clear.frame(height: 1) }
                ForEach(0..<count, id: \.self) { index in
                    let date = cal.date(byAdding: .day, value: index, to: first) ?? first
                    let seconds = totals[date] ?? 0
                    Button { selected = date } label: {
                        Text("\(index + 1)").font(.caption.weight(.medium)).monospacedDigit()
                            .frame(maxWidth: .infinity, minHeight: 32)
                            .background(seconds > 0 ? Theme.accent.opacity(min(0.84, 0.22 + seconds / 18000)) : Color.primary.opacity(0.055),
                                        in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(chosen == date ? Theme.accent2 : .clear, lineWidth: 2))
                    }.buttonStyle(.plain).disabled(totals[date] == nil)
                }
            }
            let minutes = Int((totals[chosen] ?? 0) / 60)
            Text("\(chosen.formatted(.dateTime.month().day()))  ·  \(minutes / 60) 小时 \(minutes % 60) 分钟")
                .font(.subheadline.bold())
            Text("最近 30 天的音频连接记录，颜色越深表示连接越久。暂停播放也会计时。")
                .font(.caption).foregroundStyle(.secondary)
        }.card()
    }
}
