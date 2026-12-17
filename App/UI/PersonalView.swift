import SwiftUI
import Observation
import PhotosUI
import ImageIO
import UIKit

struct CardFinish: ViewModifier {
    @AppStorage("screenMode") private var mode = "system"
    @AppStorage("glass18") private var glass = false
    @Environment(\.accessibilityReduceTransparency) private var solid
    private let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
    func body(content: Content) -> some View {
        if mode == "oled" {
            content.background(Color.black, in: shape).overlay(shape.stroke(.white.opacity(0.18)))
        } else if solid {
            content.background(Color(uiColor: .secondarySystemGroupedBackground), in: shape)
        } else if glass {
            #if compiler(>=6.2)
            if #available(iOS 26, *) {
                content.glassEffect(.regular, in: shape)
            } else { frosted(content) }
            #else
            frosted(content)
            #endif
        } else {
            content.background(Theme.cardFill, in: shape).overlay(shape.stroke(Theme.cardStroke))
        }
    }

    private func frosted(_ content: Content) -> some View {
        content.background(.regularMaterial, in: shape)
            .overlay(shape.stroke(LinearGradient(colors: [.white.opacity(0.40), Theme.cardStroke],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing)))
    }
}

@Observable final class Wallpaper {
    static let shared = Wallpaper()
    private static var file: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("home-background.jpg")
    }
    static func snapshot() throws -> Data? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return try Data(contentsOf: file)
    }

    static func validate(_ data: Data?) throws {
        guard let data else { return }
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let attrs = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString:Any],
              let x = attrs[kCGImagePropertyPixelWidth] as? Int, let y = attrs[kCGImagePropertyPixelHeight] as? Int,
              (1...1600).contains(x), (1...1600).contains(y),
              CGImageSourceCreateImageAtIndex(src, 0, nil) != nil else { throw BudsBackup.Failure.invalid }
    }
    private(set) var image: UIImage?
    init() {
        if FileManager.default.fileExists(atPath: Self.file.path) { image = UIImage(contentsOfFile: Self.file.path) }
    }
    static func resized(_ data: Data) async throws -> Data {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1600
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let jpg = UIImage(cgImage: cg).jpegData(compressionQuality: 0.86) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return jpg
    }

    func set(_ data: Data?) throws {
        if let data {
            try FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: Self.file, options: .atomic)
            image = UIImage(data: data)
        } else {
            if FileManager.default.fileExists(atPath: Self.file.path) { try FileManager.default.removeItem(at: Self.file) }
            image = nil
        }
    }
}

struct ProductColor: ViewModifier {
    @AppStorage("shell18") private var shell = "原色"
    private var color: Color {
        switch shell {
        case "海蓝": return Color(red: 0.38, green: 0.73, blue: 1)
        case "浅紫": return Color(red: 0.79, green: 0.58, blue: 1)
        default: return Color(red: 0.37, green: 0.95, blue: 0.75)
        }
    }
    func body(content: Content) -> some View {
        if shell == "原色" { content }
        else { content.saturation(0).contrast(0.68).brightness(0.12).colorMultiply(color).mask(content) }
    }
}

struct PersonalView: View {
    @ObservedObject var bt: BluetoothMonitor
    @AppStorage("screenMode") private var mode = "system"
    @AppStorage("glass18") private var glass = false
    @AppStorage("shell18") private var shell = "原色"
    @AppStorage("ring18") private var ring = "classic"
    @AppStorage("wallShade18") private var shade = 0.55
    @AppStorage("lowText18") private var message = ""
    @AppStorage("popup18") private var popup = true
    @AppStorage("simple17") private var simple = false
    @AppStorage("dynamic19") private var dynamic = true
    @State private var photo: PhotosPickerItem?
    @State private var error = ""
    @State private var demo = false
    @State private var layoutMessage = ""

    var body: some View {
        Form {
            Section {
                VStack(spacing: 12) {
                    BudsImage(model: bt.displayModel, height: 78)
                    Text(bt.localName).font(.headline).lineLimit(1)
                    HStack {
                        BatteryRing(title: "左耳", symbol: "earbuds", value: 85)
                        BatteryRing(title: "右耳", symbol: "earbuds", value: 64)
                        BatteryRing(title: "充电盒", symbol: "earbuds.case", value: 26)
                    }
                }.card().padding(12).background(AppBackground(home: true)).clipShape(RoundedRectangle(cornerRadius: 28))
            } header: { Text("效果预览 · 示例电量") }
            Section("耳机外观") {
                TextField(bt.displayName, text: Binding(get: { AppearanceSettings.shared.nickname },
                    set: { AppearanceSettings.shared.nickname = String($0.prefix(24)) }))
                Text("名称仅显示在 App 内，清空即可恢复。").font(.caption)
                Picker("展示颜色", selection: $shell) {
                    ForEach(["原色","海蓝","浅紫","薄荷"], id: \.self) { Text($0).tag($0) }
                }
                Picker("电量环", selection: $ring) {
                    Text("经典").tag("classic")
                    Text("细线").tag("fine")
                    Text("刻度").tag("ticks")
                }
                Toggle("随电量改变背景色", isOn: $dynamic)
                Toggle("液态玻璃卡片", isOn: $glass)
                Toggle("OLED 纯黑", isOn: Binding(get: { mode == "oled" }, set: { mode = $0 ? "oled" : "system" }))
                Text("纯黑模式优先，暂时隐藏背景和玻璃。旧系统使用磨砂材质，减少透明度时使用实色。").font(.caption)
            }
            backgroundPicker
            Section("首页预设") {
                Button("日常 · 默认顺序") { apply("日常", [], []) }
                Button("通勤 · 出行检查优先") { apply("通勤", [.levels, .trip, .power], [.recent]) }
                Button("数据 · 近期曲线优先") { apply("数据", [.levels, .recent, .power], [.controls, .trip]) }
                Button("极简 · 仅电量和预计时间") { simple = true; layoutMessage = "已应用极简布局" }
                if !layoutMessage.isEmpty { Text(layoutMessage).font(.caption).foregroundStyle(.secondary) }
                Text("应用预设会替换当前排序和隐藏设置。").font(.caption)
            }
            Section("充电盒电量弹窗") {
                Toggle("前台收到充电盒电量时显示", isOn: $popup)
                Text("竖屏首次读到盒电量时显示。之后需有一轮未读到盒电量，再次收到才弹出，间隔至少 5 分钟。无法确认真实开盖动作。").font(.caption)
                Button("预览弹窗") { demo = true }
            }
            Section("低电量通知") {
                TextField("留空恢复默认内容", text: $message, axis: .vertical)
                    .onChange(of: message) { _, value in if value.count > 96 { message = String(value.prefix(96)) } }
                Text("可填写 {部位} 和 {电量}，最多 96 字。通知会出现在锁屏上。").font(.caption)
                Text(LowMessage.render(message, part: .left, level: bt.alertThreshold)).foregroundStyle(.secondary)
                if !bt.alertsEnabled { Text("电量提醒当前已关闭，可在设置中开启。").font(.caption) }
            }
        }
        .navigationTitle("高级个性化")
        .sheet(isPresented: $demo) {
            BoxCard(bt: bt, demo: true) { demo = false }.padding().presentationDetents([.medium, .large])
        }
    }

    private func apply(_ name: String, _ first: [HomeBlock], _ hide: Set<HomeBlock>) {
        simple = false
        HomeLayout.shared.order = first + HomeBlock.allCases.filter { !first.contains($0) }
        HomeLayout.shared.hidden = hide
        layoutMessage = "已应用\(name)布局"
    }

    private var backgroundPicker: some View {
        Section("首页背景 · 仅保存在本机") {
            PhotosPicker(selection: $photo, matching: .images) { Label("选择图片", systemImage: "photo") }
            if Wallpaper.shared.image != nil {
                Slider(value: $shade, in: 0.35...0.9) { Text("遮罩强度") }
                Button("移除背景", role: .destructive) {
                    photo = nil
                    do { try Wallpaper.shared.set(nil); error = "" } catch { self.error = "移除失败" }
                }
            }
            if !error.isEmpty { Text(error).foregroundStyle(Theme.danger) }
        }.task(id: photo) {
            guard let photo else { return }
            do {
                guard let data = try await photo.loadTransferable(type: Data.self) else { throw CocoaError(.fileReadCorruptFile) }
                let resized = try await Wallpaper.resized(data)
                try Task.checkCancellation()
                try Wallpaper.shared.set(resized)
                error = ""
            } catch { if !Task.isCancelled { self.error = "无法读取图片，请重选。" } }
        }
    }
}

struct BoxCard: View {
    @ObservedObject var bt: BluetoothMonitor
    var demo: Bool
    let close: () -> Void
    var body: some View {
        VStack(spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(bt.localName).font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.6)
                    Text(demo ? "弹窗预览 · 示例电量" : "收到充电盒电量").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: close) { Image(systemName: "xmark.circle.fill").font(.title2).frame(width: 44, height: 44) }
                    .accessibilityLabel("关闭")
            }
            BudsImage(model: bt.displayModel, height: 80).accessibilityHidden(true)
            HStack {
                ForEach(BatteryPart.allCases) { part in
                    let sample = part == .left ? 83 : (part == .right ? 78 : 46)
                    BatteryRing(title: part.rawValue, symbol: part.icon, value: demo ? sample : bt.levels[part],
                                charging: !demo && bt.isCharging(part), saving: bt.saving)
                }
            }
        }.card().background(.background, in: RoundedRectangle(cornerRadius: 26))
    }
}

struct BoxOverlay: ViewModifier {
    @ObservedObject var bt: BluetoothMonitor
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.verticalSizeClass) private var vertical
    @AppStorage("popup18") private var enabled = true
    @State private var visible: Int?
    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if visible != nil && enabled {
                BoxCard(bt: bt, demo: false) { visible = nil }
                    .frame(maxWidth: 410).padding(14).shadow(color: .black.opacity(0.22), radius: 16, y: 6)
                    .transition(reduce || bt.saving ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduce || bt.saving ? nil : .spring(duration: 0.38), value: visible)
        .onChange(of: bt.boxNotice) { _, id in
            if enabled && phase == .active && vertical != .compact { visible = id }
        }
        .onChange(of: phase) { _, value in if value != .active { visible = nil } }
        .onChange(of: vertical) { _, value in if value == .compact { visible = nil } }
        .onChange(of: enabled) { _, _ in visible = nil }
        .onChange(of: bt.levels[.chargingCase]) { _, value in if value == nil { visible = nil } }
        .task(id: visible) {
            guard let id = visible else { return }
            do { try await Task.sleep(nanoseconds: 5_000_000_000) } catch { return }
            if id == visible { visible = nil }
        }
    }
}
