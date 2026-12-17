import ActivityKit
import Foundation

/// 实时活动的数据。主应用通过 ActivityKit 直接推给界面，不需要 App Group。
struct BatteryActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var left: Int?
        var right: Int?
        var box: Int?
        var date: Date
        var leftCharging: Bool?
        var rightCharging: Bool?
        var boxCharging: Bool?
        var deviceName: String?
        var artwork: String?
        var estimatedEnd: Date? = nil

        /// 除读取时间外的内容是否相同，用来避免无意义的更新。
        func sameValues(as other: ContentState) -> Bool {
            left == other.left && right == other.right && box == other.box
                && leftCharging == other.leftCharging && rightCharging == other.rightCharging
                && boxCharging == other.boxCharging && deviceName == other.deviceName
                && artwork == other.artwork && estimatedEnd == other.estimatedEnd
        }

        /// 两只耳机中较低的电量，用于灵动岛紧凑视图。
        var lowestEarbud: Int? { [left, right].compactMap { $0 }.min() }
    }

    var name: String
}
