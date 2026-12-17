import SwiftUI
import UIKit

/// 耳机产品图：识别出型号时显示对应的产品图，没有图片时退回到代码画的插图。
struct BudsImage: View {
    let model: BudsModel
    /// 图片高度。
    var height: CGFloat = 80

    var body: some View {
        Group {
            if let name = model.imageName, UIImage(named: name) != nil {
                Image(name)
                    .resizable().scaledToFit()
                    .frame(height: height)
                    .shadow(color: Theme.accent.opacity(0.35), radius: height * 0.2, y: height * 0.06)
            } else {
                BudsArt(style: model.style, size: height * 0.85)
                    .frame(height: height)
            }
        }.modifier(ProductColor())
    }
}

/// 用代码画的耳机插图，一左一右。按型号外形分豆形和带柄两类，不依赖任何图片素材。
struct BudsArt: View {
    let style: BudsModel.Style
    /// 单只耳机的高度。
    var size: CGFloat = 80

    var body: some View {
        HStack(spacing: size * 0.2) {
            Earbud(style: style, mirrored: true).frame(width: width, height: size)
            Earbud(style: style, mirrored: false).frame(width: width, height: size)
        }
        .shadow(color: Theme.accent.opacity(0.35), radius: size * 0.25, y: size * 0.08)
    }

    private var width: CGFloat { style == .stem ? size * 0.62 : size * 0.78 }
}

private struct Earbud: View {
    let style: BudsModel.Style
    let mirrored: Bool

    private static let fill = LinearGradient(
        colors: [Color.white, Color(red: 0.74, green: 0.78, blue: 0.92)],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            ZStack(alignment: .topLeading) {
                shape.fill(Self.fill)
                // 扬声器：圆环加深色中心
                Circle().stroke(Color.white.opacity(0.5), lineWidth: max(1, w * 0.03))
                    .frame(width: w * 0.52, height: w * 0.52)
                    .offset(x: speaker(w, h).x - w * 0.26, y: speaker(w, h).y - w * 0.26)
                Circle().fill(Color(red: 0.10, green: 0.11, blue: 0.30))
                    .frame(width: w * 0.34, height: w * 0.34)
                    .offset(x: speaker(w, h).x - w * 0.17, y: speaker(w, h).y - w * 0.17)
            }
        }
        .scaleEffect(x: mirrored ? -1 : 1, y: 1)
    }

    private var shape: AnyShape {
        style == .stem ? AnyShape(StemBud()) : AnyShape(BeanBud())
    }

    /// 扬声器中心。
    private func speaker(_ w: CGFloat, _ h: CGFloat) -> CGPoint {
        style == .stem ? CGPoint(x: w * 0.5, y: w * 0.5) : CGPoint(x: w * 0.5, y: h * 0.42)
    }
}

/// 带柄：圆形耳塞头加向下的柄，两个子路径合成一个形状，渐变不会出现接缝。
private struct StemBud: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        var path = Path()
        path.addEllipse(in: CGRect(x: 0, y: 0, width: w, height: w))
        path.addRoundedRect(
            in: CGRect(x: w * 0.5, y: w * 0.45, width: w * 0.36, height: rect.height - w * 0.45),
            cornerSize: CGSize(width: w * 0.18, height: w * 0.18))
        return path
    }
}

/// 豆形：圆润的椭圆加底部一个小凸起。
private struct BeanBud: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()
        path.addEllipse(in: CGRect(x: 0, y: 0, width: w, height: h * 0.86))
        path.addRoundedRect(
            in: CGRect(x: w * 0.3, y: h * 0.62, width: w * 0.4, height: h * 0.38),
            cornerSize: CGSize(width: w * 0.2, height: w * 0.2))
        return path
    }
}
