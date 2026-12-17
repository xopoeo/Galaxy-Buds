import ActivityKit
import Foundation

/// 管理电量实时活动。只在电量变化或超过 10 分钟没更新时才推送，减少耗电。
final class LiveActivityController {
    private var lastState: BatteryActivityAttributes.ContentState?
    private var lastUpdate = Date.distantPast

    var active: Bool {
        Activity<BatteryActivityAttributes>.activities.contains {
            $0.activityState == .active || $0.activityState == .stale
        }
    }

    func observeEnd(_ ended: @escaping () -> Void) -> Task<Void, Never>? {
        guard let activity = Activity<BatteryActivityAttributes>.activities.first(where: {
            $0.activityState == .active || $0.activityState == .stale
        }) else { return nil }
        return Task { @MainActor in
            for await state in activity.activityStateUpdates {
                guard !Task.isCancelled else { return }
                if state == .ended || state == .dismissed { ended(); return }
            }
        }
    }

    var available: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    func sync(enabled: Bool, state: BatteryActivityAttributes.ContentState, force: Bool = false,
              log: @escaping (String) -> Void) {
        guard enabled else {
            end(log: log)
            return
        }
        guard state.left != nil || state.right != nil || state.box != nil else { return }

        let now = state.date
        if !force, let lastState, lastState.sameValues(as: state),
           now.timeIntervalSince(lastUpdate) < 600 { return }

        let expiry = now.addingTimeInterval(900)
        let content = ActivityContent(state: state, staleDate: min(expiry, state.estimatedEnd ?? expiry))
        lastState = state
        lastUpdate = now

        if let existing = Activity<BatteryActivityAttributes>.activities.first(where: { $0.activityState == .active || $0.activityState == .stale }) {
            Task { await existing.update(content) }
            log("已更新")
            return
        }
        guard available else {
            log("系统未允许实时活动：请在 iPhone 设置中打开本应用的「实时活动」")
            return
        }
        do {
            _ = try Activity.request(attributes: BatteryActivityAttributes(name: "Galaxy Buds"),
                                     content: content, pushType: nil)
            log("已启动")
        } catch {
            log("启动失败：\(error.localizedDescription)")
        }
    }

    func end(log: @escaping (String) -> Void) {
        let activities = Activity<BatteryActivityAttributes>.activities
        lastState = nil
        guard !activities.isEmpty else { return }
        for activity in activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        log("已结束")
    }
}
