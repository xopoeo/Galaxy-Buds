import SwiftUI
import UIKit
import Observation
import WidgetKit

@Observable final class AppearanceSettings {
    static let shared = AppearanceSettings()
    var custom = UserDefaults.standard.string(forKey: AccentTone.key) ?? "" {
        didSet {
            guard oldValue != custom else { return }
            UserDefaults.standard.set(custom, forKey: AccentTone.key)
            Reading.defaults?.set(custom, forKey: AccentTone.key)
            reload?.cancel()
            let task = DispatchWorkItem { WidgetCenter.shared.reloadAllTimelines() }
            reload = task
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: task)
        }
    }
    @ObservationIgnored private var reload: DispatchWorkItem?
    var nickname = UserDefaults.standard.string(forKey: "nickname18") ?? "" {
        didSet { UserDefaults.standard.set(nickname, forKey: "nickname18") }
    }
    var palette = BudsPalette(rawValue: UserDefaults.standard.string(forKey: "appearancePalette") ?? "") ?? .ice {
        didSet {
            UserDefaults.standard.set(palette.rawValue, forKey: "appearancePalette")
            Reading.defaults?.set(palette.rawValue, forKey: "appearancePalette")
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}

struct PalettePicker: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            ForEach(BudsPalette.allCases) { palette in
                let selected = AppearanceSettings.shared.custom.isEmpty && AppearanceSettings.shared.palette == palette
                Button {
                    AppearanceSettings.shared.custom = ""
                    AppearanceSettings.shared.palette = palette
                } label: {
                    VStack(spacing: 9) {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(LinearGradient(colors: [palette.colors.0, palette.colors.1], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(height: 44)
                            .overlay {
                                if selected {
                                    Image(systemName: "checkmark.circle.fill").font(.title3)
                                        .symbolRenderingMode(.palette).foregroundStyle(.white, Color.black.opacity(0.7))
                                }
                            }
                        Text(palette.rawValue).font(.subheadline.weight(.medium))
                    }
                    .padding(7)
                    .background(Color.white.opacity(selected ? 0.09 : 0.02), in: RoundedRectangle(cornerRadius: 17))
                    .overlay(RoundedRectangle(cornerRadius: 17).stroke(selected ? palette.colors.1 : Color.clear, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

/// 深色背景与用户选择的主题配色。
enum Theme {
    private static func adaptive(_ dark: Color, _ light: UIColor) -> Color {
        let night = UIColor(dark)
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? night : light })
    }
    private static func custom(_ secondary: Bool) -> Color? {
        let hex = AppearanceSettings.shared.custom
        guard let dark = AccentTone.color(hex, night: true, secondary: secondary),
              let light = AccentTone.color(hex, night: false, secondary: secondary) else { return nil }
        return adaptive(dark, UIColor(light))
    }
    static var accent: Color {
        if let tint = custom(false) { return tint }
        let palette = AppearanceSettings.shared.palette
        let day: UIColor = palette == .ice ? .systemIndigo : (palette == .mint ? .systemTeal : .systemPurple)
        return adaptive(palette.colors.0, day)
    }
    static var accent2: Color {
        if let tint = custom(true) { return tint }
        let palette = AppearanceSettings.shared.palette
        let day = palette == .ice ? UIColor(red: 0.01, green: 0.39, blue: 0.62, alpha: 1) :
            (palette == .mint ? UIColor(red: 0.03, green: 0.43, blue: 0.24, alpha: 1) :
                UIColor(red: 0.66, green: 0.17, blue: 0.44, alpha: 1))
        return adaptive(palette.colors.1, day)
    }
    static let good = adaptive(Color(red: 0.32, green: 0.88, blue: 0.62), UIColor(red: 0, green: 0.43, blue: 0.24, alpha: 1))
    static let warning = adaptive(Color(red: 1, green: 0.68, blue: 0.28), UIColor(red: 0.65, green: 0.32, blue: 0, alpha: 1))
    static let danger = adaptive(Color(red: 1, green: 0.38, blue: 0.40), .systemRed)
    static let cardFill = adaptive(Color.white.opacity(0.07), UIColor.white.withAlphaComponent(0.86))
    static let cardStroke = Color.primary.opacity(0.10)

    static var gradient: LinearGradient {
        LinearGradient(colors: [accent, accent2], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// 电量颜色：低于 15% 橙色，低于 8% 红色，其余使用绿色。
    static func batteryColor(_ value: Int?) -> Color {
        guard let value else { return .secondary }
        if value < 8 { return danger }
        if value < 15 { return warning }
        return good
    }
}

struct AppBackground: View {
    var home = false
    @AppStorage("screenMode") private var mode = "system"
    @AppStorage("wallShade18") private var shade = 0.55
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if mode == "oled" { Color.black }
            else if home, let picture = Wallpaper.shared.image {
                GeometryReader { proxy in
                    Image(uiImage: picture).resizable().scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped().overlay((scheme == .dark ? Color.black : Color.white).opacity(shade))
                }
            } else { GradientBackdrop() }
        }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct GradientBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            LinearGradient(colors: scheme == .light ? [Color(uiColor: .systemGroupedBackground), Color.white] : [Color(red: 0.06, green: 0.07, blue: 0.17), Color(red: 0.02, green: 0.02, blue: 0.07)],
                           startPoint: .top, endPoint: .bottom)
            // 用径向渐变代替模糊圆，滚动时不需要实时计算模糊。
            RadialGradient(colors: [Theme.accent.opacity(scheme == .light ? 0.11 : 0.32), .clear], center: .center, startRadius: 0, endRadius: 260)
                .frame(width: 520, height: 520).offset(x: -120, y: -260)
            RadialGradient(colors: [Theme.accent2.opacity(scheme == .light ? 0.07 : 0.18), .clear], center: .center, startRadius: 0, endRadius: 230)
                .frame(width: 460, height: 460).offset(x: 150, y: -120)
        }
        .drawingGroup()
        .ignoresSafeArea()
    }
}

extension View {
    /// 半透明圆角卡片。
    func card(padding: CGFloat = 18) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(CardFinish())
    }

    /// 给页面套上统一背景和内边距。
    func screen(home: Bool = false) -> some View {
        self.background(AppBackground(home: home))
            .scrollContentBackground(.hidden)
            .toolbarBackground(.hidden, for: .navigationBar)
    }
}

/// 标签页的大标题，放在滚动内容的最上面，随内容一起滚走，不固定在顶部。
struct PageTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.largeTitle.bold())
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 12)
            .accessibilityAddTraits(.isHeader)
    }
}

extension NoiseMode {
    var zhTitle: String {
        switch self {
        case .off: return "关闭"
        case .anc: return "降噪"
        case .ambient: return "环境音"
        case .adaptive: return "自适应"
        }
    }

    var zhSymbol: String {
        switch self {
        case .off: return "speaker.wave.2"
        case .anc: return "waveform.path.ecg"
        case .ambient: return "ear"
        case .adaptive: return "wand.and.stars"
        }
    }
}

struct AccentPicker: View {
    private let theme = AppearanceSettings.shared
    var body: some View {
        HStack {
            ColorPicker("自定义强调色", selection: Binding(
                get: { AccentTone.color(theme.custom) ?? theme.palette.colors.0 },
                set: { if let hex = AccentTone.encode($0) { theme.custom = hex } }
            ), supportsOpacity: false)
            if !theme.custom.isEmpty {
                Button("还原") { theme.custom = "" }.buttonStyle(.borderless)
            }
        }
    }
}
