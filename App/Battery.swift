import Foundation

enum BatteryPart: String, CaseIterable, Identifiable {
    case left = "左耳"
    case right = "右耳"
    case chargingCase = "充电盒"

    var id: Self { self }

    var icon: String {
        switch self {
        case .left: return "earbuds"
        case .right: return "earbuds"
        case .chargingCase: return "earbuds.case"
        }
    }
}

enum BatteryDescription: UInt16 {
    case main = 0x0106
    case left = 0x010D
    case right = 0x010E

    init?(presentationFormat: Data) {
        let bytes = Array(presentationFormat)
        // 0x04 = UInt8; namespace 0x01 uses Bluetooth SIG assigned descriptions.
        guard bytes.count == 7, bytes[0] == 0x04, bytes[1] == 0, bytes[4] == 1 else { return nil }
        self.init(rawValue: UInt16(bytes[5]) | UInt16(bytes[6]) << 8)
    }

    static func level(from data: Data?) -> Int? {
        guard let data, data.count == 1, let byte = data.first, byte <= 100 else { return nil }
        return Int(byte)
    }

    static func identifiedLevels(_ samples: [(BatteryDescription, Int?)]) -> [BatteryPart: Int] {
        let grouped = Dictionary(grouping: samples, by: { $0.0 })
        func uniqueValue(for description: BatteryDescription) -> Int? {
            guard let entries = grouped[description], entries.count == 1 else { return nil }
            return entries[0].1
        }

        var levels: [BatteryPart: Int] = [:]
        levels[.left] = uniqueValue(for: .left)
        levels[.right] = uniqueValue(for: .right)
        // Apple's accessory convention identifies Main as the case only alongside Left and Right.
        if grouped[.left]?.count == 1, grouped[.right]?.count == 1 {
            levels[.chargingCase] = uniqueValue(for: .main)
        }
        return levels
    }
}
