import Charts
import SwiftUI

struct HistoryView: View {
    @ObservedObject var bluetooth: BluetoothMonitor
    @State private var range = HistoryRange.day
    @State private var confirmingClear = false

    enum HistoryRange: String, CaseIterable, Identifiable {
        case day = "24 小时"
        case week = "7 天"
        var id: Self { self }
        var seconds: TimeInterval { self == .day ? 24 * 3600 : 7 * 24 * 3600 }
    }

    private struct Point: Identifiable {
        let part: BatteryPart
        let date: Date
        let level: Int
        var id: String { "\(part.rawValue)-\(date.timeIntervalSince1970)" }
    }

    private var points: [Point] {
        let since = Date().addingTimeInterval(-range.seconds)
        return BatteryPart.allCases.flatMap { part in
            bluetooth.history.points(part, since: since).map { Point(part: part, date: $0.date, level: $0.level) }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    PageTitle(text: "电量历史")
                    remainingCard
                    chartCard
                    usageCard
                    Button("清除历史记录", role: .destructive) { confirmingClear = true }
                        .font(.footnote)
                        .disabled(bluetooth.history.samples.isEmpty && bluetooth.usage.sessions.isEmpty)
                }
                .padding(.horizontal, 18).padding(.bottom, 28)
                .frame(maxWidth: 580).frame(maxWidth: .infinity)
            }
            .screen()
            .toolbar(.hidden, for: .navigationBar)
            .confirmationDialog("清除全部电量历史？", isPresented: $confirmingClear, titleVisibility: .visible) {
                Button("清除", role: .destructive) {
                    bluetooth.clearHistory()
                    bluetooth.clearUsage()
                }
            }
        }
    }

    private var remainingCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("预计续航").font(.headline)
            ForEach([BatteryPart.left, .right], id: \.self) { part in
                HStack {
                    Text(part.rawValue).foregroundStyle(.secondary)
                    Spacer()
                    Text(remainingText(part)).font(.body.weight(.semibold))
                }
            }
            Text("根据最近一段持续放电的速度估算，需要耳机连续使用约 20 分钟以上才有结果。")
                .font(.caption).foregroundStyle(.secondary)
        }.card()
    }

    private func remainingText(_ part: BatteryPart) -> String {
        if bluetooth.isCharging(part) { return "充电中" }
        guard let seconds = bluetooth.history.estimatedRemaining(part, now: Date()) else { return "数据不足" }
        let minutes = Int(seconds / 60)
        return minutes >= 60 ? "约 \(minutes / 60) 小时 \(minutes % 60) 分钟" : "约 \(max(minutes, 1)) 分钟"
    }

    // MARK: 使用时长

    private func durationText(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        if minutes >= 60 { return "\(minutes / 60) 小时 \(minutes % 60) 分钟" }
        return minutes < 1 ? "不到 1 分钟" : "\(minutes) 分钟"
    }

    private var usageCard: some View {
        let totals = bluetooth.usage.dailyTotals(days: 7, now: Date())
        let today = totals.last?.seconds ?? 0
        let recent = Array(bluetooth.usage.sessions.suffix(5).reversed())
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("使用时长").font(.headline)
                Spacer()
                Text("今天 \(durationText(today))").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent2)
            }
            Chart(totals, id: \.day) { item in
                BarMark(x: .value("日期", item.day, unit: .day), y: .value("小时", item.seconds / 3600))
                    .foregroundStyle(Theme.gradient)
                    .cornerRadius(4)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.narrow))
                }
            }
            .frame(height: 120)
            if recent.isEmpty {
                Text("耳机连接后开始记录。只有应用在运行时才能发现连接和断开。")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                VStack(spacing: 8) {
                    ForEach(recent.indices, id: \.self) { index in
                        let session = recent[index]
                        HStack {
                            Text(session.start.formatted(.dateTime.month().day().hour().minute()))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(session.isOpen ? "使用中 " + durationText(session.duration) : durationText(session.duration))
                        }.font(.footnote)
                    }
                }
            }
        }.card()
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("范围", selection: $range) {
                ForEach(HistoryRange.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            if points.isEmpty {
                Text("还没有记录。打开应用并收到耳机电量后，这里会开始积累曲线。")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                Chart(points) { point in
                    LineMark(x: .value("时间", point.date), y: .value("电量", point.level))
                        .foregroundStyle(by: .value("部分", point.part.rawValue))
                        .interpolationMethod(.monotone)
                }
                .chartYScale(domain: 0...100)
                .chartXScale(domain: Date().addingTimeInterval(-range.seconds)...Date())
                .chartForegroundStyleScale([
                    BatteryPart.left.rawValue: Theme.accent,
                    BatteryPart.right.rawValue: Theme.accent2,
                    BatteryPart.chargingCase.rawValue: Theme.good
                ])
                .chartLegend(position: .bottom)
                .frame(height: 220)
            }
        }.card()
    }
}
