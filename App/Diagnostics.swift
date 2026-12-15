import CoreBluetooth
import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct DiagnosticEvent: Identifiable, Encodable {
    let id = UUID()
    let time = Date()
    let event: String
    let device: UUID?
    let fields: [String: String]

    static func export(_ events: [Self]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let timestamp = ISO8601DateFormatter()
        timestamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(timestamp.string(from: date))
        }

        var result = Data()
        for event in events {
            result.append(try encoder.encode(event))
            result.append(0x0A)
        }
        return result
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
}
