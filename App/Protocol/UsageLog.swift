import Foundation

/// 耳机的使用记录：每次音频连接到耳机算一段。
struct UsageSession: Codable, Equatable {
    var start: Date
    /// 最后一次确认耳机仍连着的时间。应用被系统结束时，用它估计结束时间。
    var lastSeen: Date
    var end: Date?
    var leftDrain: EarDrain?
    var rightDrain: EarDrain?

    var drainText: String? {
        var parts: [String] = []
        if let n = leftDrain?.used { parts.append("左 \(n)%") }
        if let n = rightDrain?.used { parts.append("右 \(n)%") }
        return parts.isEmpty ? nil : parts.joined(separator: "  ·  ")
    }

    var isOpen: Bool { end == nil }
    var finish: Date { end ?? lastSeen }
    var duration: TimeInterval { max(0, finish.timeIntervalSince(start)) }
}

struct UsageLog: Codable, Equatable {
    enum Change: Equatable { case started, ended }

    static let retention: TimeInterval = 30 * 24 * 3600
    /// 断开时距离最后确认超过这个时间，就认为应用当时不在运行，用最后确认时间作为结束。
    static let liveTolerance: TimeInterval = 120

    private(set) var sessions: [UsageSession] = []

    /// 输入当前是否连接着耳机。会开始或结束一段记录，返回发生的变化。
    @discardableResult
    mutating func update(connected: Bool, now: Date) -> Change? {
        if connected {
            if let last = sessions.indices.last, sessions[last].isOpen {
                sessions[last].lastSeen = now
                return nil
            }
            sessions.append(UsageSession(start: now, lastSeen: now, end: nil))
            let cutoff = now.addingTimeInterval(-Self.retention)
            sessions.removeAll { $0.finish < cutoff }
            return .started
        }
        guard let last = sessions.indices.last, sessions[last].isOpen else { return nil }
        let live = now.timeIntervalSince(sessions[last].lastSeen) <= Self.liveTolerance
        sessions[last].end = live ? now : sessions[last].lastSeen
        return .ended
    }

    mutating func recordLevels(_ levels: [BatteryPart: Int], at time: Date) {
        guard let i = sessions.indices.last, sessions[i].isOpen, sessions[i].start <= time else { return }
        var left = sessions[i].leftDrain ?? EarDrain()
        var right = sessions[i].rightDrain ?? EarDrain()
        left.add(levels[.left], at: time)
        right.add(levels[.right], at: time)
        sessions[i].leftDrain = left
        sessions[i].rightDrain = right
    }

    mutating func closeOpenSession() {
        guard let i = sessions.indices.last, sessions[i].isOpen else { return }
        sessions[i].end = sessions[i].lastSeen
    }

    mutating func clear() { sessions.removeAll() }

    /// 在给定时间段内的使用秒数。
    func duration(in interval: DateInterval) -> TimeInterval {
        sessions.reduce(0) { total, session in
            let start = max(session.start, interval.start)
            let end = min(session.finish, interval.end)
            return total + max(0, end.timeIntervalSince(start))
        }
    }

    /// 最近 `days` 天（含今天）每天的使用秒数，按日期从早到晚。
    func dailyTotals(days: Int, now: Date, calendar: Calendar = .current) -> [(day: Date, seconds: TimeInterval)] {
        let today = calendar.startOfDay(for: now)
        return (0..<days).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today),
                  let next = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
            return (day, duration(in: DateInterval(start: day, end: next)))
        }
    }
}
