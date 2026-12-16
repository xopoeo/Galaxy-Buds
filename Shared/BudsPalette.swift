import SwiftUI

enum BudsPalette: String, CaseIterable, Identifiable {
    case ice = "冰川蓝"
    case aurora = "极光紫"
    case mint = "薄荷绿"
    var id: String { rawValue }
    var colors: (Color, Color) {
        switch self {
        case .ice: return (Color(red: 0.45, green: 0.55, blue: 1), Color(red: 0.25, green: 0.82, blue: 0.95))
        case .aurora: return (Color(red: 0.69, green: 0.51, blue: 1), Color(red: 1, green: 0.57, blue: 0.82))
        case .mint: return (Color(red: 0.18, green: 0.76, blue: 0.66), Color(red: 0.67, green: 0.93, blue: 0.58))
        }
    }
}
