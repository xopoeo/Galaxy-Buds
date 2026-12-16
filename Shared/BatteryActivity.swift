import ActivityKit
import Foundation

/// 实时活动的数据。主应用通过 ActivityKit 直接推给界面，不需要 App Group。
struct BatteryActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var left: Int?
        var right: Int?
        var box: Int?
        var date: Date

        /// 两只耳机中较低的电量，用于灵动岛紧凑视图。
        var lowestEarbud: Int? { [left, right].compactMap { $0 }.min() }
    }

    var name: String
}
