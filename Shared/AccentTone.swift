import SwiftUI
import UIKit

enum AccentTone {
    static let key = "customAccent20"
    static func encode(_ color: Color) -> String? {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, alpha: CGFloat = 0
        guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &alpha) else { return nil }
        return [r,g,b].map { String(format: "%02X", Int((min(1,max(0,$0))*255).rounded())) }.joined()
    }
    static func color(_ hex: String, night: Bool? = nil, secondary: Bool = false) -> Color? {
        guard hex.count == 6, let code = UInt32(hex, radix: 16) else { return nil }
        var r = Double(code >> 16)/255, g = Double((code >> 8) & 255)/255, b = Double(code & 255)/255
        if secondary { r *= 0.66; g = g * 0.66 + 0.28; b = b * 0.66 + 0.34 }
        let brightness = 0.2126*r + 0.7152*g + 0.0722*b
        if let night {
            let k = night ? max(0, (0.63-brightness)/max(0.01,1-brightness)) : max(0,(brightness-0.39)/max(0.01,brightness))
            let target: Double = night ? 1 : 0
            r += (target-r)*k; g += (target-g)*k; b += (target-b)*k
        }
        return Color(red: r, green: g, blue: b)
    }
}
