import Foundation

/// 根据广播电量判断某一部分（左耳、右耳或充电盒）是否在充电。
///
/// 耳机的 BLE 广播里没有公开的“充电中”字段，所以用两个信号：
/// 1. 标志位：电量字节带 0x80 标志（尚未被真机确认，只在与上次读数接近时才采信）。
/// 2. 趋势：电量比上次读数高就是在充电，比上次低就是没在充电。
///    电量不变时，充电状态最多保持 `holdAfterRise` 秒，之后判定为未充电。
struct ChargeTracker {
    enum State: Equatable {
        case unknown, charging, idle
    }

    static let holdAfterRise: TimeInterval = 600

    private(set) var state: State = .unknown
    private(set) var reason = ""
    private var lastLevel: Int?
    private var lastRise: Date?
    private var flaggedBefore = false

    var isCharging: Bool { state == .charging }

    /// 输入一次新读数，返回状态是否发生变化。
    @discardableResult
    mutating func update(level: Int?, flagged: Bool, now: Date) -> Bool {
        guard let level else { return false }
        let previous = state
        defer { lastLevel = level; flaggedBefore = flagged }

        if flagged {
            lastRise = now
            set(.charging, "电量字节带充电标志")
        } else if flaggedBefore {
            set(.idle, "充电标志消失")
        } else if let lastLevel, level > lastLevel {
            lastRise = now
            set(.charging, "电量上升 \(lastLevel)% → \(level)%")
        } else if let lastLevel, level < lastLevel {
            set(.idle, "电量下降 \(lastLevel)% → \(level)%")
        } else if state == .charging, let lastRise, now.timeIntervalSince(lastRise) >= Self.holdAfterRise {
            set(.idle, "电量 \(Int(Self.holdAfterRise / 60)) 分钟没有上升")
        }
        return state != previous
    }

    mutating func reset() { self = ChargeTracker() }

    private mutating func set(_ newState: State, _ newReason: String) {
        state = newState
        reason = newReason
    }
}
