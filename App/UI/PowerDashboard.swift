import SwiftUI
import Charts
import CoreBluetooth

extension PowerForecast {
    func countdown(at now: Date) -> String {
        let minutes = max(1, Int(ceil(finish.timeIntervalSince(now) / 60)))
        return minutes < 60 ? "\(minutes) 分钟" : "\(minutes / 60) 小时 \(minutes % 60) 分钟"
    }

    func clock(at now: Date) -> String {
        let time = finish.formatted(.dateTime.hour().minute())
        return Calendar.current.isDate(finish, inSameDayAs: now) ? time :
            finish.formatted(.dateTime.month().day().hour().minute())
    }

    var basis: String {
        if calibration.ratios.count >= 3 {
            return "已按 \(calibration.ratios.count) 段历史校准"
        }
        if !usesCurrentRate { return "参考 \(historicalRuns) 段历史" }
        return historicalRuns >= 2 ? "当前速度与 \(historicalRuns) 段历史" : "按当前速度"
    }
}

struct PowerDashboard: View {
    @ObservedObject var bluetooth: BluetoothMonitor
    let now: Date
    @Environment(\.dynamicTypeSize) private var size

    private var fresh: Bool {
        guard bluetooth.state == .poweredOn, let date = bluetooth.lastReading else { return false }
        return (0..<900).contains(now.timeIntervalSince(date))
    }

    private func status(_ session: UsageSession) -> some View {
        let minutes = max(0, Int(now.timeIntervalSince(session.start) / 60))
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        return layout {
            metric("本次连接", minutes < 60 ? "\(minutes) 分钟" : String(format: "%d 小时 %02d 分", minutes / 60, minutes % 60))
            metric("已观测耗电", session.drainText ?? "等待采样")
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(.subheadline, design: .rounded, weight: .semibold))
                .monospacedDigit().minimumScaleFactor(0.8)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var estimate: some View {
        let parts = [BatteryPart.left, .right].filter { bluetooth.levels[$0] != nil && !bluetooth.isCharging($0) }
        let estimates = parts.compactMap { bluetooth.forecast($0, now: now) }
        if !parts.isEmpty, bluetooth.audioRouted {
            if estimates.count == parts.count, let first = estimates.min(by: { $0.finish < $1.finish }) {
                Label("预计剩余续航", systemImage: "hourglass").font(.subheadline).foregroundStyle(Theme.accent2)
                Text(first.countdown(at: now))
                    .font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit()
                Text("约 \(first.clock(at: now)) 耗尽 · \(first.basis)")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                Label("正在学习放电速度", systemImage: "chart.line.uptrend.xyaxis")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent2)
                Text("连续使用约 20 分钟，电量多次变化后可估算。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        if parts.count > 1 && !estimates.isEmpty {
            DisclosureGroup("分耳续航") {
                ForEach(parts) { part in
                    if let prediction = bluetooth.forecast(part, now: now) {
                        LabeledContent(part.rawValue, value: "预计 \(prediction.clock(at: now)) 用尽")
                            .monospacedDigit().padding(.top, 4)
                    }
                }
            }.font(.footnote).tint(Theme.accent2)
        }
        ForEach(BatteryPart.allCases.filter { bluetooth.isCharging($0) }) { part in
            HStack {
                Label(part.rawValue, systemImage: "bolt.fill").foregroundStyle(Theme.accent2)
                Spacer()
                if bluetooth.levels[part] == 100 {
                    Text("已充满")
                } else if let prediction = bluetooth.forecast(part, now: now) {
                    Text("约 \(prediction.clock(at: now)) 充满").monospacedDigit()
                } else { Text("学习充电速度中").foregroundStyle(.secondary) }
            }.font(.subheadline)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if fresh { estimate }
            if let session = bluetooth.currentSession {
                if fresh { Divider() }
                status(session)
                if fresh, let fast = bluetooth.fasterEar {
                    Label("\(fast.rawValue)耗电较快，已持续对比至少 20 分钟", systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(Theme.warning)
                }
            }
        }
        .card()
    }
}

struct RecentPowerChart: View {
    let history: BatteryHistory
    let openHistory: () -> Void
    let now: Date
    var body: some View {
        let start = now.addingTimeInterval(-3600)
        let samples = Array(history.samples.reversed().prefix(while: { $0.date >= start }).reversed())
        let ears = [BatteryPart.left, .right].filter { part in samples.contains { $0.level(part) != nil } }
        if samples.count > 1 && !ears.isEmpty {
            Button(action: openHistory) {
                VStack(spacing: 12) {
                    HStack {
                        Text("最近 1 小时").font(.headline)
                        Spacer()
                        Text("电量历史").font(.footnote).foregroundStyle(Theme.accent2)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 16) {
                        ForEach(ears) { part in
                            HStack(spacing: 5) {
                                chartKey(part)
                                Text(part.rawValue)
                            }
                        }
                        Spacer(minLength: 0)
                    }.font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    Chart {
                        ForEach(ears) { part in
                            ForEach(samples, id: \.date) { row in
                                if let value = row.level(part) {
                                    LineMark(x: .value("时间", row.date), y: .value("电量", value),
                                             series: .value("耳机", part.rawValue))
                                    .foregroundStyle(part == .left ? Theme.accent : Theme.accent2)
                                    .lineStyle(stroke(part))
                                    .symbol(.circle)
                                    .symbolSize(8)
                                }
                            }
                        }
                    }
                    .chartXScale(domain: start...now)
                    .chartYScale(domain: 0...100)
                    .chartYAxis {
                        AxisMarks(values: [0, 50, 100]) { mark in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 4]))
                            AxisValueLabel {
                                if let n = mark.as(Int.self) { Text("\(n)%") }
                            }
                        }
                    }
                    .chartXAxis(.hidden)
                    .frame(height: 78)
                    HStack {
                        Text(start, style: .time)
                        Spacer()
                        Text("现在")
                    }.font(.caption2).monospacedDigit().foregroundStyle(.secondary)
                }.card()
            }.buttonStyle(.plain)
        }
    }

    private func stroke(_ part: BatteryPart) -> StrokeStyle {
        StrokeStyle(lineWidth: 2, lineCap: .round, dash: part == .left ? [] : [4, 4])
    }

    private func chartKey(_ part: BatteryPart) -> some View {
        Path { path in
            path.move(to: CGPoint(x: 0, y: 2))
            path.addLine(to: CGPoint(x: 20, y: 2))
        }
        .stroke(part == .left ? Theme.accent : Theme.accent2, style: stroke(part))
        .frame(width: 20, height: 4)
    }
}
