import ActivityKit
import SwiftUI
import WidgetKit

private func percent(_ value: Int?) -> String { value.map { "\($0)%" } ?? "--" }

/// 锁屏和通知中心里的横幅。
private struct LockScreenBattery: View {
    let state: BatteryActivityAttributes.ContentState
    let stale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "earbuds").foregroundStyle(WidgetPalette.accent2)
                Text(state.deviceName ?? "Galaxy Buds").font(.subheadline.weight(.semibold))
                Spacer()
                Text(stale ? "数据可能已过期" : "读取于")
                    .font(.caption2).foregroundStyle(.white.opacity(0.6))
                if !stale { Text(state.date, style: .time).font(.caption2).foregroundStyle(.white.opacity(0.6)) }
            }
            HStack(spacing: 22) {
                MiniRing(title: "左耳", value: state.left, line: 5, charging: !stale && state.leftCharging == true)
                MiniRing(title: "右耳", value: state.right, line: 5, charging: !stale && state.rightCharging == true)
                MiniRing(title: "充电盒", value: state.box, line: 5, charging: !stale && state.boxCharging == true)
            }
            .frame(height: 64)
        }
        .foregroundStyle(.white)
        .padding(16)
    }
}

private struct IslandEar: View {
    let left: Bool
    let level: Int?
    let stale: Bool

    var body: some View {
        HStack(spacing: 2) {
            Text(left ? "L" : "R").font(.caption2.bold())
            Text(stale ? "—" : percent(level)).font(.caption.bold()).monospacedDigit()
        }
        .foregroundStyle(stale ? Color.secondary : WidgetPalette.ear(level, left: left))
        .accessibilityLabel((left ? "左耳" : "右耳") + (stale ? "数据过期" : percent(level)))
    }
}

struct BudsLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BatteryActivityAttributes.self) { context in
            LockScreenBattery(state: context.state, stale: context.isStale)
                .activityBackgroundTint(Color(red: 0.05, green: 0.06, blue: 0.16))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(spacing: 2) {
                        Text("左耳").font(.caption2).foregroundStyle(.secondary)
                        Text(percent(context.state.left)).font(.title3.bold()).monospacedDigit().foregroundStyle(WidgetPalette.ear(context.state.left, left: true))
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(spacing: 2) {
                        Text("右耳").font(.caption2).foregroundStyle(.secondary)
                        Text(percent(context.state.right)).font(.title3.bold()).monospacedDigit().foregroundStyle(WidgetPalette.ear(context.state.right, left: false))
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text("充电盒").font(.caption2).foregroundStyle(.secondary)
                        Text(percent(context.state.box)).font(.title3.bold()).monospacedDigit()
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if context.isStale {
                        Text("上次读数 · 打开应用刷新").font(.caption).foregroundStyle(.secondary)
                    } else {
                        HStack {
                            Image(systemName: "clock")
                            Text(context.state.date, style: .time)
                            Spacer()
                            Label("查看历史", systemImage: "chart.xyaxis.line")
                        }.font(.caption).foregroundStyle(WidgetPalette.accent2)
                    }
                }
            } compactLeading: {
                IslandEar(left: true, level: context.state.left, stale: context.isStale)
            } compactTrailing: {
                IslandEar(left: false, level: context.state.right, stale: context.isStale)
            } minimal: {
                Text(context.isStale ? "—" : percent(context.state.lowestEarbud))
                    .font(.caption2.bold()).monospacedDigit().minimumScaleFactor(0.6)
                    .foregroundStyle(WidgetPalette.battery(context.state.lowestEarbud))
            }
            .widgetURL(URL(string: context.isStale ? "xopoeo-buds://home" : "xopoeo-buds://history"))
            .keylineTint(WidgetPalette.accent2)
        }
    }
}
