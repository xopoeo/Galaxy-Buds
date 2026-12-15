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
        completion(Timeline(entries: [Entry(reading: Reading.latest)], policy: .after(Date().addingTimeInterval(1800))))
    }
}

struct WidgetView: View {
    let reading: Reading?
    @Environment(\.widgetFamily) var family

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label("Buds FE", systemImage: "earbuds").font(.headline)
            Spacer(minLength: 1)
            let layout = family == .systemSmall ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                row("左耳", reading?.left)
                row("右耳", reading?.right)
                row("充电盒", reading?.box)
            }
            Spacer(minLength: 1)
            if let reading {
                HStack(spacing: 3) {
                    Text("上次读取")
                    Text(reading.date, style: .relative)
                    Text("前")
                }.font(.caption2).foregroundStyle(.secondary)
            } else {
                Text(Reading.defaults == nil ? "签名缺少 App Group" : "打开 Galaxy Buds 刷新").font(.caption2)
            }
        }
        .containerBackground(for: .widget) {
            LinearGradient(colors: [.teal.opacity(0.22), .indigo.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    func row(_ title: String, _ value: Int?) -> some View {
        let small = family == .systemSmall
        let layout = small ? AnyLayout(HStackLayout()) : AnyLayout(VStackLayout())
        return layout {
            Text(title).font(.caption)
            if small { Spacer(minLength: 1) }
            Text(value.map { "\($0)%" } ?? "暂不可用")
                .font(small || value == nil ? .caption.bold() : .title2.bold())
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
        }.frame(maxWidth: .infinity)
    }
}

@main
struct BudsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "BudsBattery", provider: Provider()) { entry in
            WidgetView(reading: entry.reading).environment(\.locale, Locale(identifier: "zh-Hans"))
        }
        .configurationDisplayName("耳机电量")
        .description("查看最近读取的双耳和充电盒电量。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
