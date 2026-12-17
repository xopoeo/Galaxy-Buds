import WidgetKit
import SwiftUI

struct Entry: TimelineEntry {
    let date = Date()
    let reading: Reading?
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(reading: nil) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(reading: Reading.latest))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [Entry(reading: Reading.latest)], policy: .after(Date().addingTimeInterval(900))))
    }
}

enum WidgetPalette {
    private static var palette: BudsPalette {
        BudsPalette(rawValue: Reading.defaults?.string(forKey: "appearancePalette") ?? "") ?? .ice
    }
    private static var hex: String { Reading.defaults?.string(forKey: AccentTone.key) ?? "" }
    static var accent: Color { AccentTone.color(hex, night: true) ?? palette.colors.0 }
    static var accent2: Color { AccentTone.color(hex, night: true, secondary: true) ?? palette.colors.1 }

    static func ear(_ value: Int?, left: Bool) -> Color {
        guard let value, value >= 15 else { return battery(value) }
        return left ? accent : accent2
    }

    static func battery(_ value: Int?) -> Color {
        guard let value else { return .gray }
        if value < 8 { return Color(red: 1.0, green: 0.38, blue: 0.40) }
        if value < 15 { return Color(red: 1.0, green: 0.68, blue: 0.28) }
        return Color(red: 0.32, green: 0.88, blue: 0.62)
    }
}

/// 小号电量环：中间是百分比，下面是名称。
struct MiniRing: View {
    let title: String
    let value: Int?
    var line: CGFloat = 6
    var percentSign = false
    var charging = false

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.14), lineWidth: line)
                if let value, value > 0 {
                    Circle().trim(from: 0, to: CGFloat(value) / 100)
                        .stroke(value < 15 || title == "充电盒" ? WidgetPalette.battery(value) : (title == "左耳" ? WidgetPalette.accent : WidgetPalette.accent2), style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                Text(value.map { String($0) + (percentSign ? "%" : "") } ?? "—")
                    .font(.system(.callout, design: .rounded).weight(.bold)).monospacedDigit()
                    .minimumScaleFactor(0.6).lineLimit(1)
            }
            .aspectRatio(1, contentMode: .fit)
            HStack(spacing: 2) {
                if charging { Image(systemName: "bolt.fill").font(.system(size: 9)).foregroundStyle(WidgetPalette.accent2) }
                Text(title).font(.caption2.weight(.medium)).foregroundStyle(.white.opacity(0.75))
            }
        }
    }
}

struct WidgetView: View {
    let reading: Reading?
    @Environment(\.widgetFamily) var family

    var body: some View {
        switch family {
        case .accessoryRectangular:
            lockScreen
        default:
            home
        }
    }

    private var expired: Bool {
        guard let reading else { return true }
        return Date().timeIntervalSince(reading.date) >= 900
    }

    private var layout: String { Reading.defaults?.string(forKey: WidgetMetrics.layout) ?? "电量" }
    private var style: String { Reading.defaults?.string(forKey: WidgetMetrics.style) ?? "彩色" }
    private var home: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                ModelThumbnail(artwork: reading?.artwork)
                Text(reading?.deviceName ?? "Galaxy Buds").font(.caption.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 0)
                if let reading {
                    HStack(spacing: 2) {
                        Text(reading.date, style: .relative)
                        Text("前")
                    }
                    .font(.caption2).foregroundStyle(expired ? Color.orange : Color.white.opacity(0.7))
                    .lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            if layout != "电量" {
                Spacer(minLength: 0)
                Label(layout == "续航" ? "预计续航" : "今日连接", systemImage: layout == "续航" ? "hourglass" : "clock")
                    .font(.caption).foregroundStyle(WidgetPalette.accent2)
                Text(layout == "续航" ? WidgetMetrics.remaining(Reading.defaults, reading: reading) : WidgetMetrics.usage(Reading.defaults))
                    .font(.system(.title3, design: .rounded, weight: .bold)).minimumScaleFactor(0.65).lineLimit(2)
                if let reading {
                    Text("左 \(reading.left.map { "\($0)%" } ?? "—") · 右 \(reading.right.map { "\($0)%" } ?? "—")")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            } else if reading == nil {
                Spacer(minLength: 0)
                Text(Reading.defaults == nil ? "电量共享不可用" : "打开应用刷新电量")
                    .font(.footnote).foregroundStyle(.white.opacity(0.75))
                Spacer(minLength: 0)
            } else {
                HStack(spacing: family == .systemSmall ? 10 : 18) {
                    MiniRing(title: "左耳", value: reading?.left, percentSign: family == .systemMedium, charging: !expired && reading?.leftCharging == true)
                    MiniRing(title: "右耳", value: reading?.right, percentSign: family == .systemMedium, charging: !expired && reading?.rightCharging == true)
                    if family != .systemSmall {
                        MiniRing(title: "充电盒", value: reading?.box, percentSign: true, charging: !expired && reading?.boxCharging == true)
                    }
                }
                if family == .systemSmall {
                    HStack(spacing: 4) {
                        Image(systemName: "earbuds.case").font(.caption2)
                        Text(reading?.box.map { "\($0)%" } ?? "--").font(.caption2.weight(.semibold)).monospacedDigit()
                    }.foregroundStyle(.white.opacity(0.75))
                } else if family == .systemMedium {
                    HStack {
                        Link(destination: URL(string: "xopoeo-buds://history")!) {
                            Label("电量历史", systemImage: "chart.xyaxis.line")
                        }
                        Spacer()
                        Link(destination: URL(string: "xopoeo-buds://place")!) {
                            Label("查找耳机", systemImage: "location")
                        }
                    }.font(.caption2.bold()).foregroundStyle(WidgetPalette.accent2)
                }
            }
        }
        .foregroundStyle(.white)
        .containerBackground(for: .widget) {
            if style == "纯黑" { Color.black }
            else if style == "通透" { Color.black.opacity(0.35) }
            else {
                ZStack {
                    LinearGradient(colors: [Color(red: 0.10, green: 0.11, blue: 0.28), Color(red: 0.03, green: 0.03, blue: 0.10)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    RadialGradient(colors: [WidgetPalette.accent.opacity(0.42), .clear], center: .topLeading,
                                   startRadius: 0, endRadius: 200)
                    RadialGradient(colors: [WidgetPalette.accent2.opacity(0.14), .clear], center: .bottomTrailing,
                                   startRadius: 0, endRadius: 140)
                }
            }
        }
    }

    private var lockScreen: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                ModelThumbnail(artwork: reading?.artwork)
                Text(reading?.deviceName ?? "Galaxy Buds").lineLimit(1)
            }.font(.caption.weight(.semibold))
            Text("左 \(reading?.left.map { "\($0)%" } ?? "--")  右 \(reading?.right.map { "\($0)%" } ?? "--")")
                .font(.footnote.weight(.semibold)).monospacedDigit()
            Text("盒 \(reading?.box.map { "\($0)%" } ?? "--")").font(.caption2).monospacedDigit()
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

@main
struct BudsWidgets: WidgetBundle {
    var body: some Widget {
        BudsWidget()
        BudsLiveActivity()
        if #available(iOS 18.0, *) {
            BudsHomeControl()
        }
    }
}

@available(iOS 18.0, *)
struct BudsHomeControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "io.github.xopoeo.galaxybuds.home") {
            ControlWidgetButton(action: OpenBudsIntent(target: .battery)) {
                Label("耳机电量", systemImage: "earbuds")
            }
        }
        .displayName("耳机电量")
        .description("打开 Galaxy Buds 首页，查看左右耳和充电盒电量。")
    }
}

struct BudsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "BudsBattery", provider: Provider()) { entry in
            WidgetView(reading: entry.reading).widgetURL(URL(string: "xopoeo-buds://home")).environment(\.locale, Locale(identifier: "zh-Hans"))
        }
        .configurationDisplayName("耳机电量")
        .description("查看最近读取的双耳和充电盒电量。")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}
