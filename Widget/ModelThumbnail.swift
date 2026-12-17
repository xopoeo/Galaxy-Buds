import SwiftUI

struct ModelThumbnail: View {
    let artwork: String?

    var body: some View {
        if let artwork {
            Image(artwork).resizable().scaledToFit()
                .frame(width: 24, height: 18).accessibilityHidden(true)
        } else {
            Image(systemName: "earbuds").foregroundStyle(WidgetPalette.accent2)
        }
    }
}
