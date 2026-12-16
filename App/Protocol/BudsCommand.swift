import Foundation

/// 发给耳机的一条设置消息。消息 ID 来自三星官方管理器和 GalaxyBudsClient 的公开资料，
/// 与 Pinna 使用的一致（见 Pinna 的 docs/PROTOCOL.md）。
struct BudsCommand: Equatable {
    let id: UInt8
    let payload: Data
    let name: String

    init(_ id: UInt8, _ payload: [UInt8] = [], _ name: String) {
        self.id = id
        self.payload = Data(payload)
        self.name = name
    }

    var frame: Data { FrameCodec.encode(id: id, payload: payload) }
    var hex: String { BudsFrame.hex(frame) }

    enum ID {
        static let ancOneEarbud: UInt8 = 0x6F
        static let inEarPauseMedia: UInt8 = 0x6C
        static let inEarCalls: UInt8 = 0x6E
        static let noiseControls: UInt8 = 0x78
        static let touchHoldNoiseModes: UInt8 = 0x79
        static let ancLevel: UInt8 = 0x83
        static let ambientLevel: UInt8 = 0x84
        static let gamingMode: UInt8 = 0x85
        static let equalizer: UInt8 = 0x86
        static let sidetone: UInt8 = 0x8B
        static let balance: UInt8 = 0x8F
        static let edgeVolume: UInt8 = 0x95
        static let findStart: UInt8 = 0xA0
        static let findStop: UInt8 = 0xA1
        static let seamless: UInt8 = 0xAF
        /// 只读版本查询，用于诊断时确认耳机是否会回包。
        static let versionInfo: UInt8 = 0x63
    }

    private static func flag(_ on: Bool) -> UInt8 { on ? 1 : 0 }
    private static func clamp(_ value: Int, _ upper: Int) -> UInt8 { UInt8(max(0, min(upper, value))) }

    // MARK: 构造器

    static func noise(_ mode: NoiseMode) -> BudsCommand { .init(ID.noiseControls, [mode.rawValue], "噪声控制 \(mode.rawValue)") }
    /// `levels` 是该型号的档位数（`BudsModel.ancLevels`），取值 0 到 levels-1。
    static func ancLevel(_ level: Int, levels: Int) -> BudsCommand {
        .init(ID.ancLevel, [clamp(level, max(0, levels - 1))], "降噪强度")
    }
    /// `levels` 是该型号的档位数（`BudsModel.ambientLevels`）。
    static func ambientLevel(_ level: Int, levels: Int) -> BudsCommand {
        .init(ID.ambientLevel, [clamp(level, max(0, levels - 1))], "环境音量")
    }
    static func equalizer(_ preset: Int) -> BudsCommand { .init(ID.equalizer, [clamp(preset, equalizerPresets.count - 1)], "均衡器") }
    static func balance(_ value: Int) -> BudsCommand { .init(ID.balance, [clamp(value, 32)], "左右平衡") }
    static func sidetone(_ on: Bool) -> BudsCommand { .init(ID.sidetone, [flag(on)], "通话时环境音") }
    static func gamingMode(_ on: Bool) -> BudsCommand { .init(ID.gamingMode, [flag(on)], "游戏模式") }
    /// Buds3 Pro 的负载是 `[0, 0, on]`，其他型号是 `[on]`。
    static func ancOneEarbud(_ on: Bool, padded: Bool = false) -> BudsCommand {
        .init(ID.ancOneEarbud, padded ? [0, 0, flag(on)] : [flag(on)], "单耳降噪")
    }
    static func pauseMediaOnRemove(_ on: Bool) -> BudsCommand { .init(ID.inEarPauseMedia, [flag(on)], "摘下暂停") }
    /// 耳机内部保存的是“禁用”，所以取反。
    static func inEarCalls(_ on: Bool) -> BudsCommand { .init(ID.inEarCalls, [flag(!on)], "戴上后接听通话") }
    static func seamless(_ on: Bool) -> BudsCommand { .init(ID.seamless, [flag(!on)], "无缝切换") }
    static func edgeVolume(_ on: Bool) -> BudsCommand { .init(ID.edgeVolume, [flag(on)], "边缘双击调音量") }
    static func find(_ start: Bool) -> BudsCommand { .init(start ? ID.findStart : ID.findStop, [], start ? "开始查找耳机" : "停止查找耳机") }
    static func versionQuery() -> BudsCommand { .init(ID.versionInfo, [], "版本查询") }

    /// 长按耳机时轮流切换的噪声模式：0x08 降噪，0x04 关闭，0x02 自适应，0x01 环境音。
    static func noiseModeMask(_ modes: Set<NoiseMode>) -> UInt8 {
        var mask: UInt8 = 0
        if modes.contains(.anc) { mask |= 0x08 }
        if modes.contains(.off) { mask |= 0x04 }
        if modes.contains(.adaptive) { mask |= 0x02 }
        if modes.contains(.ambient) { mask |= 0x01 }
        return mask
    }

    static func touchHoldNoiseModes(_ modes: Set<NoiseMode>) -> BudsCommand {
        let mask = noiseModeMask(modes)
        return .init(ID.touchHoldNoiseModes, [mask, mask], "长按切换模式")
    }

    // MARK: 固定选项

    static let equalizerPresets = ["标准", "低音增强", "柔和", "动态", "清晰", "高音增强"]

    /// 长按切换组合的显示名称，例如“降噪 与 环境音”。
    static func pairTitle(_ modes: Set<NoiseMode>) -> String {
        let names: [(NoiseMode, String)] = [(.anc, "降噪"), (.ambient, "环境音"), (.adaptive, "自适应"), (.off, "关闭")]
        return names.filter { modes.contains($0.0) }.map(\.1).joined(separator: " 与 ")
    }
}
