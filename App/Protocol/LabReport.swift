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
