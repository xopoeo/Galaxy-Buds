import Charts
import SwiftUI

struct DischargeView: View {
    let days: [DischargeDay]
    @State private var part = BatteryPart.left

    private func average(_ values: [DischargeDay]) -> Double? {
        let seconds = values.reduce(0.0) { $0 + $1.seconds }
        guard seconds > 0 else { return nil }
        return Double(values.reduce(0) { $0 + $1.drop }) * 3600 / seconds
    }

    private func summary(_ title: String, _ values: [DischargeDay]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(average(values).map { String(format: "%.1f", $0) } ?? "—")
                .font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
            Text("\(values.count) 天 · \(Int(values.reduce(0.0) { $0 + $1.seconds } / 60)) 分钟")
                .font(.caption2).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let week = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let start = calendar.date(byAdding: .day, value: -13, to: today) ?? today
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? Date()
        let values = days.filter { $0.part == part && $0.day >= start && $0.day < end }
        let recent = values.filter { $0.day >= week }
        let prior = values.filter { $0.day < week }
        VStack(alignment: .leading, spacing: 12) {
            Text("放电速度").font(.headline)
            Text("每小时消耗的电量（百分点）").font(.caption).foregroundStyle(.secondary)
            Picker("选择耳机", selection: $part) {
                Text("左耳").tag(BatteryPart.left)
                Text("右耳").tag(BatteryPart.right)
            }.pickerStyle(.segmented)
            HStack {
                summary("最近 7 天", recent)
                summary("此前 7 天", prior)
            }
            if !values.isEmpty {
                Chart(values) { day in
                    BarMark(x: .value("日期", day.day, unit: .day), y: .value("放电速度", day.rate))
                        .foregroundStyle(part == .left ? Theme.accent : Theme.accent2)
                        .cornerRadius(4)
                        .annotation(position: .top) {
                            if values.count <= 7 {
                                Text(day.rate, format: .number.precision(.fractionLength(1))).font(.caption2)
                            }
                        }
                }
                .chartXScale(domain: start...end)
                .frame(height: 135)
                if let a = average(recent), let b = average(prior) {
                    Text(String(format: "相较此前 7 天，每小时消耗变化 %+.1f 个百分点", a - b))
                        .font(.footnote).foregroundStyle(Theme.accent2)
                }
            }
            DisclosureGroup("按日期查看") {
                if values.isEmpty { Text("暂无符合条件的放电记录").font(.footnote) }
                ForEach(values.reversed()) { day in
                    LabeledContent(day.day.formatted(.dateTime.month().day()),
                                   value: String(format: "%.1f 点/小时 · %d 分钟", day.rate, Int(day.seconds / 60)))
                        .font(.footnote).monospacedDigit()
                }
            }
            Text("仅统计同日连续放电至少 20 分钟且下降至少 2 个百分点的时段。音量、降噪和使用环境都会影响耗电，不能据此确定电池健康度。")
                .font(.caption).foregroundStyle(.secondary)
        }.card()
    }
}
