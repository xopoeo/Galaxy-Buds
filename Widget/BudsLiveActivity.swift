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
                MiniRing(title: "左耳", value: state.left, line: 5, charging: state.leftCharging == true)
                MiniRing(title: "右耳", value: state.right, line: 5, charging: state.rightCharging == true)
                MiniRing(title: "充电盒", value: state.box, line: 5, charging: state.boxCharging == true)
            }
            .frame(height: 64)
        }
        .foregroundStyle(.white)
        .padding(16)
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
                        Text(percent(context.state.left)).font(.title3.bold()).monospacedDigit()
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(spacing: 2) {
                        Text("右耳").font(.caption2).foregroundStyle(.secondary)
                        Text(percent(context.state.right)).font(.title3.bold()).monospacedDigit()
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text("充电盒").font(.caption2).foregroundStyle(.secondary)
                        Text(percent(context.state.box)).font(.title3.bold()).monospacedDigit()
                    }
                }
            } compactLeading: {
                Image(systemName: "earbuds").foregroundStyle(WidgetPalette.accent2)
            } compactTrailing: {
                Text(percent(context.state.lowestEarbud)).font(.caption.bold()).monospacedDigit()
            } minimal: {
                Image(systemName: "earbuds").foregroundStyle(WidgetPalette.accent2)
            }
        }
    }
}
