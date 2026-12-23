import SwiftUI

/// 火漆章：一滩压扁的蜡（边缘不规则、带溢出的小瘤）+ 中间被印章压下去的圆面 + 凹凸的图案。
/// content 是徽记名（素材在 Assets 的 WaxEmblems/wax-<名字>，来自 game-icons.net，CC BY 3.0）。不用文字
struct WaxSealView: View {
    let content: String
    let colorHex: String
    var size: CGFloat = 66

    var body: some View {
        let base = Color(hex: colorHex)
        let seed = WaxSealView.seed(content + colorHex)
        ZStack {
            // 蜡滩：亮的左上 → 本色 → 暗的边
            WaxBlob(seed: seed)
                .fill(RadialGradient(colors: [base.mix(.white, 0.28), base, base.mix(.black, 0.32)],
                                     center: UnitPoint(x: 0.36, y: 0.32), startRadius: 0, endRadius: size * 0.62))
                .shadow(color: .black.opacity(0.28), radius: 1.6, x: 0.6, y: 1.4)
            // 蜡滩边缘的一圈高光，像蜡堆起来的厚度
            WaxBlob(seed: seed)
                .stroke(LinearGradient(colors: [.white.opacity(0.35), .clear, .black.opacity(0.25)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: size * 0.025)
            // 被印章压下去的圆面：左上内壁暗、右下内壁亮
            Circle()
                .fill(base.mix(.black, 0.06))
                .frame(width: size * 0.7, height: size * 0.7)
            Circle()
                .strokeBorder(LinearGradient(colors: [.black.opacity(0.38), .clear, .white.opacity(0.4)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: size * 0.035)
                .frame(width: size * 0.7, height: size * 0.7)
            // 印面上的细圈
            Circle()
                .stroke(base.mix(.black, 0.25), lineWidth: 0.8)
                .frame(width: size * 0.58, height: size * 0.58)
            emblem(base)
            // 一点蜡的光泽
            Ellipse()
                .fill(.white.opacity(0.32))
                .frame(width: size * 0.16, height: size * 0.08)
                .rotationEffect(.degrees(-35))
                .blur(radius: 1.2)
                .offset(x: -size * 0.27, y: -size * 0.27)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("火漆章")
    }

    /// 图案：压出来的凹凸感 = 右下亮边 + 左上暗边 + 比底色深一点的本体
    @ViewBuilder
    private func emblem(_ base: Color) -> some View {
        let glyph = Image("wax-" + content)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size * 0.38, height: size * 0.38)
        ZStack {
            glyph.foregroundStyle(.white.opacity(0.42)).offset(x: 0.7, y: 0.9)
            glyph.foregroundStyle(.black.opacity(0.35)).offset(x: -0.5, y: -0.6)
            glyph.foregroundStyle(base.mix(.black, 0.18))
        }
    }

    /// 稳定的种子：同一个章每次画出来形状一样（String.hashValue 每次启动都不同，不能用）
    static func seed(_ s: String) -> UInt64 {
        var h: UInt64 = 1469598103934665603
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return h
    }
}

/// 压扁的蜡：圆的半径按几组正弦起伏，再随机挤出 2～3 个小瘤
struct WaxBlob: Shape {
    let seed: UInt64

    func path(in rect: CGRect) -> Path {
        var rng = SeededRandom(seed: seed)
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r0 = min(rect.width, rect.height) / 2 * 0.86
        let p1 = rng.next() * 2 * .pi, p2 = rng.next() * 2 * .pi, p3 = rng.next() * 2 * .pi
        let count = rng.next() < 0.5 ? 2 : 3
        let bumps = (0..<count).map { _ in (rng.next() * 2 * .pi, 0.08 + rng.next() * 0.06) }
        func radius(_ t: Double) -> Double {
            var k = 1 + 0.035 * sin(3 * t + p1) + 0.025 * sin(5 * t + p2) + 0.015 * sin(9 * t + p3)
            for (at, h) in bumps {
                let d = atan2(sin(t - at), cos(t - at))
                k += h * exp(-(d * d) / 0.035)
            }
            return Double(r0) * k
        }
        var path = Path()
        let n = 120
        for i in 0...n {
            let t = Double(i) / Double(n) * 2 * .pi
            let r = radius(t)
            let p = CGPoint(x: c.x + CGFloat(cos(t) * r), y: c.y + CGFloat(sin(t) * r))
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
        return path
    }
}

extension Color {
    /// 和另一种颜色按比例混合（0 = 自己，1 = 对方）
    func mix(_ other: Color, _ amount: Double) -> Color {
        let a = UIColor(self), b = UIColor(other)
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        let t = CGFloat(amount)
        return Color(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, opacity: a1 + (a2 - a1) * t)
    }
}
