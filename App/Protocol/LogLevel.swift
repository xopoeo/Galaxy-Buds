import Foundation

enum LogLevel: String, Codable, CaseIterable, Identifiable {
    case debug = "Debug", info = "Info", warning = "Warning", error = "Error"
    var id: String { rawValue }
    static func classify(_ event: String, fields: [String:String]) -> Self {
        let error = fields["错误"] ?? ""
        let status = [event,fields["信息"],fields["状态"],fields["结果"]].compactMap { $0 }.joined(separator: " ")
        if (!error.isEmpty && !["无","无错误","nil","—"].contains(error)) || status.contains("失败") { return .error }
        if ["异常","超时","过期","高频","未允许","未授权","电量低","低电量"].contains(where: { status.contains($0) }) ||
            ["noSignal","timeout"].contains(fields["原因"] ?? "") { return .warning }
        if event == "BLE 广播" || event.hasPrefix("GATT ") || event.contains("扫描") || event.contains("探测") { return .debug }
        return .info
    }
}
