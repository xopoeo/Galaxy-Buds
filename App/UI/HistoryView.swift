import Charts
import SwiftUI
import UniformTypeIdentifiers

private struct BatteryCSV: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    let data: Data

    init(_ samples: [BatterySample]) { data = BatteryHistory.csv(samples) }

    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        data = bytes
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct HistoryView: View {
    @ObservedObject var bluetooth: BluetoothMonitor
    @State private var discharge: [DischargeDay] = []
    @State private var range = HistoryRange.sixHours
    @State private var confirmingClear = false
    @State private var selectedDate: Date?
    @State private var csv: BatteryCSV?
    @State private var exporting = false
    @State private var failed = false
    @Environment(\.dynamicTypeSize) private var textSize

    enum HistoryRange: Int, CaseIterable, Identifiable {
        case hour = 1, threeHours = 3, sixHours = 6
        var id: Self { self }
        var seconds: TimeInterval { TimeInterval(rawValue * 3600) }
    }

    private struct Point: Identifiable {
        let part: BatteryPart
        let date: Date
        let level: Int
        var id: String { "\(part.rawValue)-\(date.timeIntervalSince1970)" }
    }

    private var rows: [BatterySample] {
        let now = Date()
        let since = now.addingTimeInterval(-range.seconds)
        return bluetooth.history.samples.filter { $0.date >= since && $0.date <= now }
    }

    private func points(for rows: [BatterySample]) -> [Point] {
        BatteryPart.allCases.flatMap { part in
            rows.compactMap { row -> Point? in
                guard let level = row.level(part) else { return nil }
                return Point(part: part, date: row.date, level: level)
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    let titleLayout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                    titleLayout {
                        PageTitle(text: "电量历史")
                        Button {
                            csv = BatteryCSV(rows)
                            exporting = true
                        } label: {
                            Label("导出 CSV", systemImage: "square.and.arrow.up")
                                .font(.subheadline.weight(.medium)).fixedSize()
                        }
                        .disabled(rows.isEmpty)
                        .accessibilityLabel("导出所选时间范围的电量表格")
                    }
                    chartCard
                    remainingCard
                    DischargeView(days: discharge)
                    EnduranceCard(log: bluetooth.endurance)
                    usageCard
                    ListeningCalendar(usage: bluetooth.usage)
                    Button("清除历史记录", role: .destructive) { confirmingClear = true }
                        .font(.footnote)
                        .disabled(bluetooth.history.samples.isEmpty && bluetooth.usage.sessions.isEmpty && bluetooth.endurance.days.isEmpty)
                }
                .padding(.horizontal, 18).padding(.bottom, 28)
                .frame(maxWidth: 580).frame(maxWidth: .infinity)
            }
            .screen()
            .toolbar(.hidden, for: .navigationBar)
            .onAppear { discharge = bluetooth.history.dischargeDays(now: Date()) }
            .onChange(of: bluetooth.history.samples.last) { _, _ in
                discharge = bluetooth.history.dischargeDays(now: Date())
            }
            .onChange(of: range) { _, _ in selectedDate = nil }
            .fileExporter(isPresented: $exporting, document: csv, contentType: .commaSeparatedText,
                          defaultFilename: "Galaxy-Buds-\(range.rawValue)h") { result in
                if case .failure = result { failed = true }
            }
            .alert("电量表格导出失败", isPresented: $failed) { Button("好", role: .cancel) {} }
            .confirmationDialog("清除电量、使用记录和长期续航摘要？", isPresented: $confirmingClear, titleVisibility: .visible) {
                Button("清除", role: .destructive) {
                    selectedDate = nil
                    bluetooth.clearHistory()
                    bluetooth.clearUsage()
                }
            }
        }
    }

    private var remainingCard: some View {
        TimelineView(.periodic(from: .now, by: 60)) { tick in
            VStack(alignment: .leading, spacing: 12) {
                Text("续航与充电预测").font(.headline)
                ForEach(BatteryPart.allCases) { part in
                    if part != .chargingCase || bluetooth.isCharging(part) {
                        let charging = bluetooth.isCharging(part)
                        if let forecast = bluetooth.forecast(part, now: tick.date) {
                            VStack(alignment: .leading, spacing: 4) {
                                LabeledContent(part.rawValue, value: forecast.countdown(at: tick.date))
                                Text(String(format: "%.1f 点/小时", forecast.perHour) + " · " + forecast.basis)
                                    .font(.caption).foregroundStyle(.secondary)
                                Text("约 \(forecast.clock(at: tick.date)) \(charging ? "充满" : "耗尽")").font(.caption)
                            }
                        } else {
                            LabeledContent(part.rawValue, value: bluetooth.levels[part] == 100 && charging ? "已充满" : "暂无预测")
                        }
                    }
                }
                Text("依据当前速度和近 14 天同方向记录估算。断开、数据过期或样本不足时暂停预测。充电后段可能变慢。")
                    .font(.caption).foregroundStyle(.secondary)
            }.card()
        }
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
            let total = totals.reduce(0.0) { $0 + $1.seconds }
            Text("近 7 天合计 \(durationText(total)) · 日均 \(durationText(total / 7))")
                .font(.caption).foregroundStyle(.secondary)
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
                        if let drain = session.drainText {
                            Text(drain).font(.caption).monospacedDigit().foregroundStyle(Theme.accent2)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                    }
                }
            }
        }.card()
    }

    private func snapshot(_ sample: BatterySample, selected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(sample.date.formatted(.dateTime.month().day().hour().minute()))
                    .monospacedDigit()
                Spacer()
                if selected {
                    Button("回到最新") { selectedDate = nil }.foregroundStyle(Theme.accent2)
                } else {
                    Text("最近采样").foregroundStyle(.secondary)
                }
            }.font(.caption)
            let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                ForEach(BatteryPart.allCases) { part in
                    let color = part == .left ? Theme.accent : (part == .right ? Theme.accent2 : Theme.good)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(part.rawValue).font(.caption).foregroundStyle(color)
                        Text(sample.level(part).map { "\($0)%" } ?? "—")
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 13))
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var chartCard: some View {
        let samples = rows
        let data = points(for: samples)
        let nearest = selectedDate.flatMap { date in
            samples.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        }
        return VStack(alignment: .leading, spacing: 14) {
            Picker("范围", selection: $range) {
                ForEach(HistoryRange.allCases) { Text("\($0.rawValue) 小时").tag($0) }
            }
            .pickerStyle(.segmented)

            if data.isEmpty {
                Text("近 \(range.rawValue) 小时没有电量记录。开盒刷新或切换时间范围。")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                if let sample = nearest ?? samples.last {
                    snapshot(sample, selected: nearest != nil)
                }
                Chart {
                    ForEach(data) { point in
                        LineMark(x: .value("时间", point.date), y: .value("电量", point.level))
                            .foregroundStyle(by: .value("部分", point.part.rawValue))
                            .interpolationMethod(.monotone)
                        if samples.count == 1 || point.date == nearest?.date {
                            PointMark(x: .value("时间", point.date), y: .value("电量", point.level))
                                .foregroundStyle(by: .value("部分", point.part.rawValue))
                        }
                    }
                    if let nearest {
                        RuleMark(x: .value("采样时间", nearest.date))
                            .foregroundStyle(Color.secondary)
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    }
                }
                // 保留手指松开前的最后一次选择，便于对照数值。
                .chartXSelection(value: Binding<Date?>(
                    get: { selectedDate },
                    set: { if let date = $0 { selectedDate = date } }
                ))
                .chartYScale(domain: 0...100)
                .chartXScale(domain: Date().addingTimeInterval(-range.seconds)...Date())
                .chartForegroundStyleScale([
                    BatteryPart.left.rawValue: Theme.accent,
                    BatteryPart.right.rawValue: Theme.accent2,
                    BatteryPart.chargingCase.rawValue: Theme.good
                ])
                .chartLegend(.hidden)
                .frame(height: 180)
                Text("点按或拖动曲线查看最近的采样 · 共 \(samples.count) 条")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.card()
    }
}
