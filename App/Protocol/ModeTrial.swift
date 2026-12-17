import Foundation

/// Relative timestamps and XOR deltas only. Neither the reference frame nor
/// the learned set identity is serialized.
struct ModeTrial: Codable {
    struct Entry: Codable {
        let ms: Int
        let event: String
        let round: Int
        let mode: String
        var background: Bool = false
        var length: Int?
        var rssi: Int?
        var connectable: Bool?
        var delta: [UInt8]?
        var battery: [UInt8]?
    }

    let started: Date
    let os: String
    let build: String
    let model: String
    private(set) var entries: [Entry] = []
    private(set) var round = 0
    private(set) var mode = ""
    private(set) var frames = 0
    private var baselines: [Int: [UInt8]] = [:]
    private var lastFrame = -1000
    private enum CodingKeys: String, CodingKey {
        case started, os, build, model, entries, round, mode, frames
    }

    init(started: Date = Date(), os: String, build: String, model: String) {
        self.started = started
        self.os = os
        self.build = build
        self.model = model
    }

    mutating func note(_ event: String, at now: Date = Date(), background: Bool = false) {
        guard entries.count < 2400 else { return }
        entries.append(Entry(ms: elapsed(now), event: event, round: round, mode: mode, background: background))
    }

    mutating func mark(_ label: String, at now: Date = Date()) {
        guard entries.count < 2399 else { return }
        round += 1
        mode = label
        note("mark", at: now)
    }

    private func elapsed(_ date: Date) -> Int {
        Int(date.timeIntervalSince(started) * 1000)
    }

    mutating func sample(_ data: Data, battery: AdvertisedBattery?, rssi: Int?,
                         connectable: Bool?, background: Bool, at now: Date = Date()) {
        let ms = elapsed(now)
        guard entries.count < 2399, ms - lastFrame >= 500, data.count <= 255 else { return }
        lastFrame = ms
        var row = Entry(ms: ms, event: "frame", round: round, mode: mode,
                        background: background, length: data.count, rssi: rssi, connectable: connectable)
        // Only compare recognized layouts. Mask all six identity bytes and
        // the battery region so charge changes cannot appear as ANC signals.
        if let battery {
            var bytes = Array(data)
            let end = bytes.count - AdvertisementDecoder.suffixLength
            let start = end - battery.batteryCount - AdvertisementDecoder.tokenLength
            if start > 0 {
                for i in start..<end { bytes[i] = 0 }
                if baselines[bytes.count] == nil { baselines[bytes.count] = bytes }
                if let base = baselines[bytes.count] {
                    row.delta = zip(base, bytes).map { $0.0 ^ $0.1 }
                }
                row.battery = battery.rawValues
            }
        } else if data.count == AdvertisementDecoder.canonicalBlockOffset,
                  AdvertisementDecoder.isBudsFrame(data) {
            let bytes = Array(data)
            let base = baselines[bytes.count] ?? bytes
            baselines[bytes.count] = base
            row.delta = zip(base, bytes).map { $0.0 ^ $0.1 }
        }
        entries.append(row)
        frames += 1
    }

    /// 实验数据是否已经够用：至少标记了三种模式，每种模式至少两轮，
    /// 每轮在切换 2 秒后至少有 3 帧可比较的广播（和 `candidates` 的要求一致）。
    var isComplete: Bool {
        let marks = entries.filter { $0.event == "mark" }
        let labels = Set(marks.map(\.mode))
        guard labels.count >= 3 else { return false }
        let markTimes = Dictionary(marks.map { ($0.round, $0.ms) }, uniquingKeysWith: { first, _ in first })
        let rows = entries.filter {
            $0.delta != nil && !$0.mode.isEmpty && $0.ms - (markTimes[$0.round] ?? $0.ms) >= 2000
        }
        let rounds = Dictionary(grouping: rows, by: \.round).values.filter { $0.count >= 3 }
        return labels.allSatisfy { label in rounds.filter { $0.first?.mode == label }.count >= 2 }
    }

    /// Require two independent rounds per label with at least three samples
    /// each, ignoring the two seconds after a manual transition.
    var candidates: [String] {
        let labels = Set(entries.filter { $0.event == "mark" }.map(\.mode))
        guard labels.count >= 2 else { return [] }
        let marks = Dictionary(entries.filter { $0.event == "mark" }.map { ($0.round, $0.ms) }, uniquingKeysWith: { first, _ in first })
        let rows = entries.filter {
            $0.delta != nil && !$0.mode.isEmpty && $0.ms - (marks[$0.round] ?? $0.ms) >= 2000
        }
        var result: [String] = []
        for (length, group) in Dictionary(grouping: rows, by: { $0.delta?.count ?? 0 }) {
            let rounds = Dictionary(grouping: group, by: \.round).values.filter { $0.count >= 3 }
            guard labels.allSatisfy({ label in rounds.filter { $0.first?.mode == label }.count >= 2 }) else { continue }
            var stable: [(and: [UInt8], or: [UInt8])] = []
            for label in labels {
                var low = [UInt8](repeating: 255, count: length)
                var high = [UInt8](repeating: 0, count: length)
                for row in group where row.mode == label {
                    guard let bytes = row.delta else { continue }
                    for i in bytes.indices { low[i] &= bytes[i]; high[i] |= bytes[i] }
                }
                stable.append((low, high))
            }
            for i in 0..<length {
                var fixed: UInt8 = 255
                var changed: UInt8 = 0
                for pair in stable {
                    fixed &= ~(pair.and[i] ^ pair.or[i])
                    changed |= stable[0].and[i] ^ pair.and[i]
                }
                let mask = fixed & changed
                if mask != 0 { result.append("\(length)B [\(i)] " + String(format: "0x%02X", mask)) }
            }
        }
        return result.sorted()
    }
}
