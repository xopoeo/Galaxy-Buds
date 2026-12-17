import Foundation
import Combine

final class TrialRecorder: ObservableObject {
    private static let key = "latestModeTrial.v1"
    private(set) var trial: ModeTrial?
    @Published private(set) var running = false
    @Published private(set) var count = 0
    private static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TrialArchive", isDirectory: true)
    }
    @Published private(set) var archive: [URL] = []
    @Published private(set) var archiveError = ""

    private func readArchive() {
        let urls = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        archive = urls.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    func replaceSaved(_ files: [Data]) throws {
        let fm = FileManager.default
        let parent = Self.folder.deletingLastPathComponent()
        let stage = parent.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { if fm.fileExists(atPath: stage.path) { try? fm.removeItem(at: stage) } }
        for file in files {
            let report = try LabReport.read(file)
            let timestamp = report.trial.started.timeIntervalSince1970
            guard (0...4102444800).contains(timestamp) else { throw BudsBackup.Failure.invalid }
            let url = stage.appendingPathComponent("\(Int(timestamp)).json")
            guard !fm.fileExists(atPath: url.path) else { throw BudsBackup.Failure.invalid }
            try file.write(to: url, options: .atomic)
        }
        if fm.fileExists(atPath: Self.folder.path) {
            _ = try fm.replaceItemAt(Self.folder, withItemAt: stage)
        } else { try fm.moveItem(at: stage, to: Self.folder) }
        readArchive()
    }

    func removeSaved(_ file: URL) {
        guard archive.contains(file) else { return }
        do {
            try FileManager.default.removeItem(at: file)
            archive.removeAll { $0 == file }
        } catch { archiveError = "无法移除归档" }
    }

    private func archiveLatest() {
        guard let trial, trial.frames > 0 else { return }
        do {
            let file = Self.folder.appendingPathComponent("\(Int(trial.started.timeIntervalSince1970)).json")
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try export().write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            archiveError = ""
            readArchive()
            for old in archive.dropFirst(12) { removeSaved(old) }
        } catch { archiveError = "本次归档失败，仍可导出最近实验。" }
    }

    private var savedAt = Date.distantPast

    init() {
        readArchive()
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
        archiveLatest()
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
        guard let trial else { throw CocoaError(.fileReadCorruptFile) }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(LabReport(trial))
    }
}
