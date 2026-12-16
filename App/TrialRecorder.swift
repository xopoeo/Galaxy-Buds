import Foundation
import Combine

final class TrialRecorder: ObservableObject {
    private static let key = "latestModeTrial.v1"
    private(set) var trial: ModeTrial?
    @Published private(set) var running = false
    @Published private(set) var count = 0
    private var savedAt = Date.distantPast

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let previous = try? JSONDecoder().decode(ModeTrial.self, from: data) {
            trial = previous
            count = previous.frames
        }
    }

    func start(model: String) {
        let bundle = Bundle.main
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        trial = ModeTrial(os: ProcessInfo.processInfo.operatingSystemVersionString,
                          build: "\(version) (\(build))", model: model)
        count = 0
        running = true
        note("start")
    }

    func mark(_ mode: String) {
        guard running else { return }
        trial?.mark(mode)
        objectWillChange.send()
        save()
    }

    func note(_ event: String, background: Bool = false) {
        guard running else { return }
        trial?.note(event, background: background)
        save()
    }

    func sample(_ data: Data, battery: AdvertisedBattery?, rssi: Int?, connectable: Bool?, background: Bool) {
        guard running else { return }
        trial?.sample(data, battery: battery, rssi: rssi, connectable: connectable, background: background)
        if let frames = trial?.frames, frames != count {
            count = frames
            if Date().timeIntervalSince(savedAt) >= 10 { save() }
        }
    }

    func stop(_ reason: String, background: Bool) {
        guard running else { return }
        note(reason, background: background)
        running = false
    }

    func clear() {
        running = false
        trial = nil
        count = 0
        UserDefaults.standard.removeObject(forKey: Self.key)
    }

    private func save() {
        guard let trial, let data = try? JSONEncoder().encode(trial) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
        savedAt = Date()
    }

    func export() throws -> Data {
        struct Report: Encodable {
            let schema: Int
            let trial: ModeTrial?
            let candidateMasks: [String]
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(Report(schema: 1, trial: trial, candidateMasks: trial?.candidates ?? []))
    }
}
