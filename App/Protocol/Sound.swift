import Foundation

// Pinna-Buds-FE BudsCommand subset for SM-R400.
enum Sound: String, CaseIterable, Identifiable {
    case anc = "主动降噪"
    case off = "关闭"
    case ambient = "环境音"
    case ancLow = "低降噪"
    case ancHigh = "高降噪"
    case quiet = "环境音弱"
    case normal = "环境音中"
    case loud = "环境音强"

    var id: Self { self }
    var frame: Data {
        let message: (UInt8, UInt8)
        switch self {
        case .anc: message = (0x78, NoiseMode.anc.rawValue)
        case .off: message = (0x78, NoiseMode.off.rawValue)
        case .ambient: message = (0x78, NoiseMode.ambient.rawValue)
        case .ancLow: message = (0x83, 0)
        case .ancHigh: message = (0x83, 1)
        case .quiet: message = (0x84, 0)
        case .normal: message = (0x84, 1)
        case .loud: message = (0x84, 2)
        }
        return FrameCodec.encode(id: message.0, payload: Data([message.1]))
    }
}
