import Foundation

/// 把 BLE 广播里的厂商编号、服务标识翻译成能看懂的描述。
/// 大多数 BLE 广播不带设备名字，所以只能从厂商和广播类型推断“这是什么”。
enum DeviceLabeler {
    struct Label: Equatable {
        /// 可作为设备名的简短称呼；信息不足时为 nil。
        let title: String?
        /// 完整描述，用于诊断页的第二行。
        let detail: String
    }

    static let companies: [UInt16: String] = [
        0x0002: "Intel", 0x0006: "Microsoft", 0x000A: "Qualcomm", 0x000F: "Broadcom",
        0x004C: "Apple", 0x0059: "Nordic", 0x005D: "Realtek", 0x0075: "Samsung",
        0x0087: "Garmin", 0x009E: "Bose", 0x00E0: "Google", 0x012D: "Sony",
        0x0157: "华米（Amazfit）", 0x0171: "Amazon", 0x01DA: "Logitech", 0x027D: "华为",
        0x02E5: "乐鑫（Espressif）", 0x038F: "小米"
    ]

    static let services: [String: String] = [
        "1800": "通用访问", "1801": "通用属性", "180A": "设备信息", "180D": "心率",
        "180F": "电池", "1812": "键鼠（HID）", "181A": "环境传感", "1844": "音量控制",
        "1846": "协调设备组", "184E": "音频流控制", "FE2C": "Google Fast Pair",
        "FD6F": "接触追踪通知", "FEAA": "Eddystone 信标", "FD5A": "三星 SmartThings Find",
        "FE59": "Nordic 固件升级"
    ]

    /// Apple 广播负载的第一个字节表示消息类型。
    static let appleTypes: [UInt8: String] = [
        0x02: "iBeacon", 0x05: "隔空投送", 0x07: "配件配对（如 AirPods）", 0x09: "隔空播放",
        0x0C: "接力", 0x0F: "附近操作", 0x10: "附近信息", 0x12: "查找网络"
    ]

    static func companyID(_ manufacturer: Data?) -> UInt16? {
        guard let manufacturer, manufacturer.count >= 2 else { return nil }
        let bytes = [UInt8](manufacturer.prefix(2))
        return UInt16(bytes[0]) | (UInt16(bytes[1]) << 8)
    }

    /// - Parameters:
    ///   - serviceUUIDs: 广播里的服务标识（短格式如 "FE2C"）。
    ///   - model: 通过三星 Easy Setup 识别出的耳机型号。
    static func describe(manufacturer: Data?, serviceUUIDs: [String], model: BudsModel?) -> Label {
        var parts: [String] = []
        var title: String?

        if let model, model != .unknown {
            title = model.name
            parts.append("三星耳机 · \(model.name)")
        }

        if let id = companyID(manufacturer) {
            let name = companies[id]
            if title == nil, let name { title = "\(name) 设备" }
            if parts.isEmpty { parts.append(name.map { "厂商 \($0)" } ?? String(format: "厂商编号 0x%04X", id)) }
            if id == 0x004C, let manufacturer, manufacturer.count >= 3 {
                let type = [UInt8](manufacturer)[2]
                parts.append("Apple 广播类型：" + (appleTypes[type] ?? String(format: "0x%02X", type)))
            }
        }

        let known = serviceUUIDs.compactMap { uuid -> String? in
            services[uuid.uppercased()].map { "\($0)" }
        }
        if !known.isEmpty { parts.append("服务：" + known.joined(separator: "、")) }
        else if !serviceUUIDs.isEmpty { parts.append("服务：" + serviceUUIDs.prefix(3).joined(separator: "、")) }

        if title == nil, let first = known.first { title = first + "设备" }

        return Label(title: title, detail: parts.isEmpty ? "没有可识别的广播信息" : parts.joined(separator: " · "))
    }
}
