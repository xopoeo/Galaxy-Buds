import CoreBluetooth
import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct DiagnosticEvent: Identifiable, Encodable {
    let id = UUID()
    let time = Date()
    let event: String
    let device: UUID?
    let fields: [String: String]

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let timestamp = ISO8601DateFormatter()
        timestamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(timestamp.string(from: date))
        }
        return encoder
    }

    /// 单条记录，JSON 加换行。
    static func line(_ event: Self) -> Data? {
        guard var data = try? makeEncoder().encode(event) else { return nil }
        data.append(0x0A)
        return data
    }

    static func export(_ events: [Self]) throws -> Data {
        let encoder = makeEncoder()
        var result = Data()
        for event in events {
            result.append(try encoder.encode(event))
            result.append(0x0A)
        }
        return result
    }
}

/// 把诊断记录追加到磁盘，应用被系统结束后仍能导出。超过上限时丢弃最旧的一半。
final class DiagnosticLogFile {
    static let shared = DiagnosticLogFile()

    private let queue = DispatchQueue(label: "galaxybuds.diagnostics.file")
    private let limit = 2_000_000
    let url: URL

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        url = base.appendingPathComponent("diagnostics.ndjson")
    }

    /// 编码和写盘都在后台队列完成，不占用主线程。
    func append(_ event: DiagnosticEvent) {
        queue.async { [url, limit] in
            guard let data = DiagnosticEvent.line(event) else { return }
            if !FileManager.default.fileExists(atPath: url.path) {
                FileManager.default.createFile(atPath: url.path, contents: nil)
            }
            guard let handle = try? FileHandle(forWritingTo: url) else { return }
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            let size = (try? handle.offset()) ?? 0
            if size > UInt64(limit), let whole = try? Data(contentsOf: url) {
                var tail = whole.suffix(whole.count / 2)
                if let newline = tail.firstIndex(of: 0x0A) { tail = tail.suffix(from: tail.index(after: newline)) }
                try? Data(tail).write(to: url, options: .atomic)
            }
        }
    }

    /// 读取全部已保存的记录。同步等待写入队列，保证导出包含最新内容。
    func read() -> Data {
        queue.sync { (try? Data(contentsOf: url)) ?? Data() }
    }

    func clear() {
        queue.async { [url] in try? FileManager.default.removeItem(at: url) }
    }
}

enum DeviceInfo {
    static var model: String {
        var info = utsname()
        uname(&info)
        return withUnsafePointer(to: &info.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
    }

    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    static var summary: [String: String] {
        [
            "应用版本": appVersion,
            "iOS 版本": UIDevice.current.systemVersion,
            "iPhone 型号": model,
            "蓝牙授权": authorization
        ]
    }

    private static var authorization: String {
        switch CBCentralManager.authorization {
        case .allowedAlways: return "已允许"
        case .denied: return "已拒绝"
        case .restricted: return "受限制"
        case .notDetermined: return "尚未决定"
        @unknown default: return "未知"
        }
    }
}

struct DiagnosticFile: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

enum DiagnosticValue {
    static func display(_ value: Any) -> String {
        switch value {
        case let data as Data: return data.map { String(format: "%02X", $0) }.joined(separator: " ")
        case let uuid as CBUUID: return uuid.uuidString
        case let values as [CBUUID: Data]:
            return values.keys.sorted { $0.uuidString < $1.uuidString }
                .map { key in "\(key.uuidString)=\(display(values[key] ?? Data()))" }
                .joined(separator: ", ")
        case let values as [CBUUID]: return values.map(\.uuidString).joined(separator: ", ")
        default: return String(describing: value)
        }
    }

    /// 带域和错误码的错误描述。ATT 错误（如 5 认证不足、15 加密不足）能直接说明为什么写入被拒。
    static func error(_ error: Error) -> String {
        let value = error as NSError
        return "\(value.domain)#\(value.code): \(value.localizedDescription)"
    }

    static func properties(_ properties: CBCharacteristicProperties) -> String {
        var names: [String] = []
        if properties.contains(.read) { names.append("read") }
        if properties.contains(.write) { names.append("write") }
        if properties.contains(.writeWithoutResponse) { names.append("writeNoResp") }
        if properties.contains(.notify) { names.append("notify") }
        if properties.contains(.indicate) { names.append("indicate") }
        if properties.contains(.authenticatedSignedWrites) { names.append("signedWrite") }
        if properties.contains(.notifyEncryptionRequired) { names.append("notifyEnc") }
        if properties.contains(.indicateEncryptionRequired) { names.append("indicateEnc") }
        return names.isEmpty ? "无" : names.joined(separator: "|")
    }
}
