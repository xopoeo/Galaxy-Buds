import Foundation

struct BoxNoticeGate {
    private var ready = true

    mutating func missedBox() { ready = true }
    private var lastShown: Date?

    mutating func observe(box: Int?, now: Date, eligible: Bool) -> Bool {
        guard let box, (0...100).contains(box) else { return false }
        guard eligible, ready, lastShown.map({ now.timeIntervalSince($0) >= 300 }) ?? true else { return false }
        ready = false
        lastShown = now
        return true
    }
}

enum LowMessage {
    static func render(_ text: String, part: BatteryPart, level: Int) -> String {
        let clean = String(text.prefix(96)).trimmingCharacters(in: .whitespacesAndNewlines)
        let template = clean.isEmpty ? "{部位}只剩 {电量}，请尽快充电。" : clean
        return template.replacingOccurrences(of: "{部位}", with: part.rawValue)
            .replacingOccurrences(of: "{电量}", with: "\(level)%")
    }
}
