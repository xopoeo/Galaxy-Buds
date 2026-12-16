import SwiftUI
import Observation
import WidgetKit

@Observable final class AppearanceSettings {
    static let shared = AppearanceSettings()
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
                let selected = AppearanceSettings.shared.palette == palette
                Button {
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
    static var accent: Color { AppearanceSettings.shared.palette.colors.0 }
    static var accent2: Color { AppearanceSettings.shared.palette.colors.1 }
    static let good = Color(red: 0.32, green: 0.88, blue: 0.62)
    static let warning = Color(red: 1.0, green: 0.68, blue: 0.28)
    static let danger = Color(red: 1.0, green: 0.38, blue: 0.40)
    static let cardFill = Color.white.opacity(0.07)
    static let cardStroke = Color.white.opacity(0.10)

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
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.06, green: 0.07, blue: 0.17), Color(red: 0.02, green: 0.02, blue: 0.07)],
                           startPoint: .top, endPoint: .bottom)
            // 用径向渐变代替模糊圆，滚动时不需要实时计算模糊。
            RadialGradient(colors: [Theme.accent.opacity(0.32), .clear], center: .center, startRadius: 0, endRadius: 260)
                .frame(width: 520, height: 520).offset(x: -120, y: -260)
            RadialGradient(colors: [Theme.accent2.opacity(0.18), .clear], center: .center, startRadius: 0, endRadius: 230)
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
            .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(Theme.cardStroke, lineWidth: 1))
    }

    /// 给页面套上统一背景和内边距。
    func screen() -> some View {
        self.background(AppBackground())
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
