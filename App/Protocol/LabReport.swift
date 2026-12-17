import Foundation

struct LabReport: Codable {
    let schema: Int
    let trial: ModeTrial
    let candidateMasks: [String]
    static let limit = 4 * 1024 * 1024

    init(_ trial: ModeTrial) {
        schema = 1
        self.trial = trial
        candidateMasks = trial.candidates
    }

    static func read(_ data: Data) throws -> LabReport {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard data.count <= limit else { throw CocoaError(.fileReadTooLarge) }
        let report = try decoder.decode(Self.self, from: data)
        let trial = report.trial
        guard report.schema == 1, trial.entries.count <= 2400, trial.model.count <= 64,
              trial.entries.filter({ $0.event == "frame" }).count == trial.frames else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var last = 0
        var currentRound = 0
        var label = ""
        for item in trial.entries {
            if item.event == "mark" {
                currentRound += 1
                label = item.mode
            }
            guard (last...3600000).contains(item.ms), item.round == currentRound, item.mode == label,
                  item.mode.count <= 32, item.event.count <= 64, (0...255).contains(item.length ?? 0),
                  (item.delta == nil || item.delta?.count == item.length), (item.battery?.count ?? 0) <= 6 else {
                throw CocoaError(.fileReadCorruptFile)
            }
            last = item.ms
        }
        // Never trust precomputed masks in imported data.
        return LabReport(trial)
    }

    static func common(_ reports: [LabReport]) -> [String] {
        guard reports.count >= 2, let first = reports.first else { return [] }
        func labels(_ r: LabReport) -> Set<String> {
            Set(r.trial.entries.filter { $0.event == "mark" }.map(\.mode))
        }
        guard reports.allSatisfy({ $0.trial.model == first.trial.model && labels($0) == labels(first) }) else { return [] }
        func masks(_ r: LabReport) -> [String: UInt8] {
            var values = [String: UInt8]()
            for line in r.candidateMasks {
                let fields = line.components(separatedBy: " 0x")
                if fields.count == 2, let value = UInt8(fields[1], radix: 16) { values[fields[0]] = value }
            }
            return values
        }
        var shared = masks(first)
        for report in reports.dropFirst() {
            let next = masks(report)
            for key in Array(shared.keys) {
                shared[key] = (shared[key] ?? 0) & (next[key] ?? 0)
            }
        }
        return shared.filter { $0.value != 0 }.map { $0.key + String(format: " 0x%02X", $0.value) }.sorted()
    }
}

extension ModeTrial.Entry {
    var batteryText: String {
        guard let battery else { return "未收到电量字段" }
        let (box, left, right) = AdvertisementDecoder.levels(from: battery)
        func pct(_ value: Int?) -> String { value.map { "\($0)%" } ?? "—" }
        return "左 \(pct(left))  右 \(pct(right))  盒 \(pct(box))"
    }

    func changed(from previous: ModeTrial.Entry?) -> [Int] {
        guard let delta, let other = previous?.delta, delta.count == other.count else { return [] }
        return delta.indices.filter { delta[$0] != other[$0] }
    }
}

extension LabReport {
    /// Count transitions between comparable frames only. Never expose payloads.
    func frequentOffsets() -> [String] {
        var prior = [Int: [UInt8]]()
        var counts = [String: Int]()
        for row in trial.entries where row.event == "frame" {
            guard let bytes = row.delta else { continue }
            if let last = prior[bytes.count] {
                for i in bytes.indices where bytes[i] != last[i] {
                    counts["\(bytes.count)B [\(i)]", default: 0] += 1
                }
            }
            prior[bytes.count] = bytes
        }
        return counts.filter { $0.value >= 2 }.sorted {
            $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
        }.prefix(10).map { "\($0.key) · \($0.value) 次变化" }
    }

    static func repeatScore(_ reports: [LabReport]) -> String {
        guard reports.count >= 2, let first = reports.first else { return "至少选择两次实验" }
        let marks = Set(first.trial.entries.filter { $0.event == "mark" }.map(\.mode))
        guard marks.count >= 2, reports.allSatisfy({
            $0.trial.model == first.trial.model && Set($0.trial.entries.filter { $0.event == "mark" }.map(\.mode)) == marks
        }) else { return "型号或标记不一致，无法评分" }
        var support = [String:Int]()
        for report in reports {
            for mask in Set(report.candidateMasks) {
                let fields = mask.components(separatedBy: " 0x")
                guard fields.count == 2, let bits = UInt8(fields[1], radix: 16) else { continue }
                for bit in 0..<8 where bits & (1 << bit) != 0 {
                    support["\(fields[0]) 位 \(bit)", default: 0] += 1
                }
            }
        }
        guard let best = support.values.max(), let name = support.keys.filter({ support[$0] == best }).sorted().first else { return "没有候选位，无法评分" }
        return "\(name) 复现率 \(best * 100 / reports.count)%（\(best)/\(reports.count)），仅统计出现次数，不代表识别准确率。"
    }
}
