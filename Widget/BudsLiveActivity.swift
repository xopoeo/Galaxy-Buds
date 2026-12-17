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
                ModelThumbnail(artwork: state.artwork)
                Text(state.deviceName ?? "Galaxy Buds").font(.subheadline.weight(.semibold)).lineLimit(1)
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
            .frame(height: 60)
            if !stale, let end = state.estimatedEnd, end > Date() {
                FinishTime(end: end)
            }
        }
        .foregroundStyle(.white)
        .padding(16)
    }
}

private struct FinishTime: View {
    let end: Date
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "hourglass")
            Text("预计可用至")
            Text(end, style: .time).bold().monospacedDigit()
        }.font(.caption).foregroundStyle(WidgetPalette.accent2).lineLimit(1)
    }
}

private struct IslandLevel: View {
    let title: String
    let level: Int?
    let charging: Bool
    let color: Color
    let stale: Bool

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 3) {
                if !stale && charging { Image(systemName: "bolt.fill").foregroundStyle(color) }
                Text(title).foregroundStyle(.secondary)
            }.font(.caption2.bold())
            Text(stale ? "—" : percent(level)).font(.system(.title3, design: .rounded, weight: .bold))
                .foregroundStyle(color).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
            Capsule().fill(.white.opacity(0.16)).frame(width: 48, height: 4)
                .overlay(alignment: .leading) {
                    if !stale, let level {
                        Capsule().fill(color).frame(width: CGFloat(level) * 0.48)
                    }
                }
        }.accessibilityElement(children: .combine)
    }
}

private struct IslandEar: View {
    let left: Bool
    let charging: Bool
    let level: Int?
    let stale: Bool

    var body: some View {
        HStack(spacing: 2) {
            Text(left ? "L" : "R").font(.caption2.bold())
            if charging && !stale { Image(systemName: "bolt.fill").font(.system(size: 8)) }
            Text(stale ? "—" : percent(level)).font(.caption.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
        }
        .foregroundStyle(stale ? Color.secondary : WidgetPalette.ear(level, left: left))
        .accessibilityLabel((left ? "左耳" : "右耳") + (stale ? "数据过期" : percent(level) + (charging ? "充电中" : "")))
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
                    IslandLevel(title: "左耳", level: context.state.left, charging: context.state.leftCharging == true,
                                color: WidgetPalette.ear(context.state.left, left: true), stale: context.isStale)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    IslandLevel(title: "右耳", level: context.state.right, charging: context.state.rightCharging == true,
                                color: WidgetPalette.ear(context.state.right, left: false), stale: context.isStale)
                }
                DynamicIslandExpandedRegion(.center) {
                    IslandLevel(title: "充电盒", level: context.state.box, charging: context.state.boxCharging == true,
                                color: WidgetPalette.battery(context.state.box), stale: context.isStale)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if context.isStale {
                        Text("读数已过期 · 打开应用刷新").font(.caption).foregroundStyle(.secondary)
                    } else {
                        HStack {
                            if let end = context.state.estimatedEnd, end > Date() {
                                FinishTime(end: end)
                            } else {
                                Text("读取于")
                                Text(context.state.date, style: .time)
                            }
                            Spacer()
                            Link(destination: URL(string: "xopoeo-buds://home")!) {
                                Label("首页", systemImage: "earbuds")
                            }
                            Link(destination: URL(string: "xopoeo-buds://history")!) {
                                Label("历史", systemImage: "chart.xyaxis.line")
                            }
                        }.font(.caption).foregroundStyle(WidgetPalette.accent2).padding(.top, 6)
                    }
                }
            } compactLeading: {
                IslandEar(left: true, charging: context.state.leftCharging == true, level: context.state.left, stale: context.isStale)
            } compactTrailing: {
                IslandEar(left: false, charging: context.state.rightCharging == true, level: context.state.right, stale: context.isStale)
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
