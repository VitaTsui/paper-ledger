import SwiftUI
import UIKit
import CoreText

/// 文字的笔触：钢笔、毛笔、铅笔，各自可调粗细。存在 PageItem.penRaw / penWeight
enum PenKind: String, CaseIterable, Identifiable {
    case none, pen, ballpoint, brush, pencil, marker, crayon, chalk, watercolor, neon, outline, emboss
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return "普通"
        case .pen: return "钢笔"
        case .ballpoint: return "圆珠笔"
        case .brush: return "毛笔"
        case .pencil: return "铅笔"
        case .marker: return "马克笔"
        case .crayon: return "蜡笔"
        case .chalk: return "粉笔"
        case .watercolor: return "水彩"
        case .neon: return "霓虹"
        case .outline: return "空心"
        case .emboss: return "立体"
        }
    }

    /// 每种笔配一款专门的字体（都是 OFL 开源字体，许可证在 Fonts/OFL-*.txt），都挑笔画清楚、放大也好认的：
    /// 钢笔 = 站酷小薇，毛笔 = 马善政楷书，马克笔 = 霞鹜漫黑，蜡笔 / 粉笔 = 站酷快乐体，
    /// 蜡笔 / 粉笔 / 空心 = 站酷快乐体（笔画圆而粗，描空心也不糊成一团），
    /// 霓虹 = 得意黑，立体 = 站酷庆科黄油体，水彩 = 霞鹜文楷粗；其余用霞鹜文楷
    var fontName: String? {
        switch self {
        case .pen: return "ZCOOLXiaoWei-Regular"
        case .brush: return "MaShanZheng-Regular"
        case .marker: return "LXGWMarkerGothic-Regular"
        case .crayon, .chalk, .outline: return "ZCOOLKuaiLe-Regular"
        case .neon: return "SmileySans-Oblique"
        case .emboss: return "ZCOOLQingKeHuangYou-Regular"
        case .watercolor: return "LXGWWenKaiLite-Medium"
        default: return nil
        }
    }

    func uiFont(_ size: CGFloat) -> UIFont {
        fontName.map { Theme.uiNamed($0, size) } ?? Theme.uiHand(size)
    }
}

/// 一行字按笔种画出来。
/// 除「普通」外都先把字转成矢量轮廓（CoreText 字形路径），粗细、描边、光晕、立体全用矢量填充 / 描边做，
/// 不用位图颗粒遮罩、不用 mask / compositingGroup / blur：
/// 那些会让字先按原大小画成位图再被放大——放大贴纸时字发糊，颗粒纹理也跟着放大成斑点和划痕
struct PenText: View {
    let line: String
    let font: UIFont
    let kind: PenKind
    /// 0...1
    let weight: Double
    let color: Color
    /// 默认深色墨水（霓虹这类发光效果要换成主题色）
    var isDefaultInk = false
    /// 字本身的描边（每个字外面包一圈）；nil = 不描
    var outline: (width: CGFloat, color: Color)? = nil

    var body: some View {
        if kind == .none, outline == nil {
            Text(line.isEmpty ? " " : line).font(Font(font)).foregroundStyle(color).fixedSize()
        } else {
            let g = GlyphLine.make(line, font: font)
            // 叠放顺序：外圈（墨晕、蜡边、粉尘、洇开、光晕）→ 描边 → 字芯。
            // 外圈压在描边上面的话，描边里会再透出一圈淡墨色（深色墨水时是灰的），看起来像两层描边
            ZStack {
                // 有描边时墨晕这类外圈不画（墨不会洇到白描边外面去）；霓虹的光晕本来就该在最外面，保留
                if outline == nil || kind == .neon { halo(g.path) }
                if let o = outline {
                    bold(coreShape(g.path), Double(o.width * 2)).fill(o.color)
                }
                core(g.path)
            }
            .frame(width: g.size.width, height: g.size.height)
            // 描边伸出字框的部分算进大小，不和相邻行、边框挤在一起
            .padding(outline?.width ?? 0)
        }
    }

    /// 字形加粗：轮廓再描一圈圆角边并合成一个形状（半透明时笔画交叠处也不会变深）
    private func bold(_ p: Path, _ width: Double) -> Path {
        guard width > 0.01 else { return p }
        return p.union(p.strokedPath(StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)))
    }

    /// 各笔触字芯加粗多少
    private var coreBold: Double {
        let w = weight
        switch kind {
        case .none, .emboss: return 0
        case .pen: return 0.2 + w * 1.2
        case .ballpoint: return w * 0.8
        case .pencil: return 0.1 + w * 0.8
        case .marker: return 0.8 + w * 2
        case .crayon: return 0.4 + w * 1.4
        case .brush, .chalk, .watercolor, .neon: return w * 1.2
        case .outline: return 1.2 + w * 1.2
        }
    }

    /// 空心字的线宽
    private var hollowLine: Double { 0.8 + weight * 1.0 }

    /// 立体字往右下挤出的那一段
    private func extrusion(_ p: Path) -> Path {
        let depth = 1 + weight * 2.5
        return Path { q in
            for d in stride(from: 0.4, through: depth, by: 0.4) { q.addPath(p.offsetBy(dx: d, dy: d)) }
        }
    }

    /// 字芯实际占的形状：描边沿着它往外扩
    private func coreShape(_ p: Path) -> Path {
        switch kind {
        case .outline: return bold(p, coreBold + hollowLine)
        case .emboss: return p.union(extrusion(p))
        default: return bold(p, coreBold)
        }
    }

    /// 字芯外面那一圈淡色（只有部分笔触有）
    @ViewBuilder
    private func halo(_ p: Path) -> some View {
        let w = weight
        switch kind {
        case .brush:
            // 毛笔：一圈很淡的墨晕
            bold(p, 1.6 + w * 2).fill(color.opacity(0.12))
        case .crayon:
            // 蜡笔：边缘一圈更淡的蜡
            bold(p, 1 + w * 1.6).fill(color.opacity(0.18))
        case .chalk:
            // 粉笔：外沿一圈粉尘
            bold(p, 1.4 + w * 2).fill(color.opacity(0.22))
        case .watercolor:
            // 水彩：外面洇开两圈更淡的颜色
            ZStack {
                bold(p, 3 + w * 3).fill(color.opacity(0.08))
                bold(p, 1.6 + w * 1.6).fill(color.opacity(0.14))
            }
        case .neon:
            // 霓虹：两层光晕
            let glow = isDefaultInk ? Theme.accent : color
            ZStack {
                bold(p, 7 + w * 6).fill(glow.opacity(0.12))
                bold(p, 3.5 + w * 3).fill(glow.opacity(0.25))
            }
        default:
            EmptyView()
        }
    }

    /// 字芯
    @ViewBuilder
    private func core(_ p: Path) -> some View {
        switch kind {
        case .none:
            p.fill(color)
        case .pen, .ballpoint, .brush:
            // 钢笔 / 圆珠笔细而匀；毛笔字体本身有笔锋，略加粗
            bold(p, coreBold).fill(color)
        case .pencil:
            // 铅笔：石墨灰，偏浅
            bold(p, coreBold).fill(color.opacity(0.72))
        case .marker:
            // 马克笔：粗、扁平、半透明
            bold(p, coreBold).fill(color.opacity(0.8))
        case .crayon:
            bold(p, coreBold).fill(color.opacity(0.92))
        case .chalk:
            bold(p, coreBold).fill(color.opacity(0.75))
        case .watercolor:
            bold(p, coreBold).fill(color.opacity(0.72))
        case .neon:
            // 亮色字 + 中间一道更亮的芯
            ZStack {
                bold(p, coreBold).fill(isDefaultInk ? Theme.accent : color)
                p.fill(Color.white.opacity(0.2))
            }
        case .outline:
            // 空心：字先略加粗，再只描它的外轮廓，中间留白（线宽随粗细）
            bold(p, coreBold)
                .stroke(color, style: StrokeStyle(lineWidth: hollowLine, lineCap: .round, lineJoin: .round))
        case .emboss:
            // 立体：右下方挤出一段厚度（同色淡一档，合成一个形状，不会层层叠深），正面是原色
            ZStack {
                extrusion(p).fill(color.opacity(0.35))
                p.fill(color)
            }
        }
    }
}

/// 一行文字的字形轮廓（按 CoreText 实际排版，含字体回退：某个字体缺的字由回退字体补上）
enum GlyphLine {
    struct Result { let path: Path; let size: CGSize }
    private static let cache = NSCache<NSString, Box>()
    private final class Box { let r: Result; init(_ r: Result) { self.r = r } }

    static func make(_ text: String, font: UIFont) -> Result {
        let key = "\(font.fontName)|\(font.pointSize)|\(text)" as NSString
        if let hit = cache.object(forKey: key) { return hit.r }
        let s = text.isEmpty ? " " : text
        let attr = NSAttributedString(string: s, attributes: [.font: font])
        let line = CTLineCreateWithAttributedString(attr)
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        // 行高和 Text 一致（UIFont.lineHeight），基线放在 ascender 处
        let height = font.lineHeight
        let baseline = font.ascender + max(0, (height - font.ascender + font.descender) / 2)
        let path = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let attrs = CTRunGetAttributes(run) as NSDictionary
            let runFont = attrs[kCTFontAttributeName] as! CTFont
            let n = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: n)
            var positions = [CGPoint](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(location: 0, length: n), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: n), &positions)
            for i in 0..<n {
                guard let gp = CTFontCreatePathForGlyph(runFont, glyphs[i], nil) else { continue }
                // 字形坐标 y 朝上，翻成视图坐标（y 朝下），原点移到基线
                let t = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: positions[i].x, ty: baseline - positions[i].y)
                path.addPath(gp, transform: t)
            }
        }
        let r = Result(path: Path(path), size: CGSize(width: ceil(width), height: ceil(height)))
        cache.setObject(Box(r), forKey: key)
        return r
    }
}

/// 印章石花的遮罩纹理（固定随机种子，每次画出来一样，不会闪）
enum GrainTexture {
    /// 印章的石花：大部分实心，零星崩掉的小坑（1～3px 的圆斑）和细碎的斑点
    static let seal: UIImage = {
        var rng = SeededRandom(seed: 31)
        let pits = (0..<34).map { _ in (rng.next() * 128, rng.next() * 128, 0.8 + rng.next() * 2.2) }
        return make(size: 128) { x, y, r in
            for (px, py, pr) in pits where (Double(x) - px) * (Double(x) - px) + (Double(y) - py) * (Double(y) - py) < pr * pr {
                return 0.05
            }
            return r.next() < 0.015 ? 0.6 : 1
        }
    }()

    private static func make(size: Int, alpha: (Int, Int, inout SeededRandom) -> Double) -> UIImage {
        var rng = SeededRandom(seed: UInt64(size))
        var px = [UInt8](repeating: 0, count: size * size * 4)
        for y in 0..<size {
            for x in 0..<size {
                let a = UInt8(max(0, min(1, alpha(x, y, &rng))) * 255)
                let i = (y * size + x) * 4
                px[i] = a; px[i + 1] = a; px[i + 2] = a; px[i + 3] = a // 预乘白色，mask 只看透明度
            }
        }
        let ctx = CGContext(data: &px, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return UIImage(cgImage: ctx.makeImage()!, scale: 2, orientation: .up)
    }
}

/// 简单的可复现随机数（xorshift）
struct SeededRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next() -> Double {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return Double(state % 10_000) / 10_000
    }
}
