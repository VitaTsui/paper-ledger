import SwiftUI
import SwiftData
import UIKit

// MARK: - 纸张

/// 手账页的纸张。全部用代码画，不占资源体积
enum PaperKind: String, CaseIterable, Identifiable {
    case dot, grid, lined, blank, kraft, sakura, mint, sky, graph, memo
    var id: String { rawValue }

    static let defaultKey = "defaultPaper"
    static var `default`: PaperKind {
        PaperKind(rawValue: UserDefaults.standard.string(forKey: defaultKey) ?? "") ?? .dot
    }

    var title: String {
        switch self {
        case .dot: return "点阵"
        case .grid: return "方格"
        case .lined: return "横线"
        case .blank: return "空白"
        case .kraft: return "牛皮纸"
        case .sakura: return "樱花点"
        case .mint: return "薄荷格"
        case .sky: return "天空横线"
        case .graph: return "坐标纸"
        case .memo: return "便签"
        }
    }

    var base: Color {
        switch self {
        case .dot, .grid, .lined, .blank, .graph: return Theme.paper
        case .kraft: return Color(hex: "#D8C3A0")
        case .sakura: return Color(hex: "#FBEDEE")
        case .mint: return Color(hex: "#EAF5EE")
        case .sky: return Color(hex: "#EAF2FA")
        case .memo: return Color(hex: "#FFF6C9")
        }
    }
}

struct PaperView: View {
    let kind: PaperKind

    var body: some View {
        kind.base.overlay {
            Canvas { ctx, size in
                let ink = Theme.ink
                func dots(_ step: CGFloat, _ r: CGFloat, _ color: Color) {
                    for x in stride(from: step / 2, to: size.width, by: step) {
                        for y in stride(from: step / 2, to: size.height, by: step) {
                            ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(color))
                        }
                    }
                }
                func grid(_ step: CGFloat, _ color: Color, _ width: CGFloat = 0.6) {
                    var p = Path()
                    for x in stride(from: 0, to: size.width, by: step) { p.addRect(CGRect(x: x, y: 0, width: width, height: size.height)) }
                    for y in stride(from: 0, to: size.height, by: step) { p.addRect(CGRect(x: 0, y: y, width: size.width, height: width)) }
                    ctx.fill(p, with: .color(color))
                }
                func lines(_ step: CGFloat, _ color: Color, margin: Color? = nil) {
                    var p = Path()
                    for y in stride(from: step * 1.5, to: size.height, by: step) { p.addRect(CGRect(x: 0, y: y, width: size.width, height: 0.8)) }
                    ctx.fill(p, with: .color(color))
                    if let margin { ctx.fill(Path(CGRect(x: 36, y: 0, width: 1.2, height: size.height)), with: .color(margin)) }
                }
                switch kind {
                case .dot: dots(20, 1, ink.opacity(0.13))
                case .grid: grid(20, ink.opacity(0.08))
                case .lined: lines(26, Color(hex: "#9DB4E0").opacity(0.45), margin: Color(hex: "#E5989B").opacity(0.6))
                case .blank: break
                case .kraft:
                    // 牛皮纸纤维：固定种子，每次画出来一样
                    var seed: UInt64 = 0x9E3779B97F4A7C15
                    func rnd() -> CGFloat {
                        seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
                        return CGFloat(seed % 10_000) / 10_000
                    }
                    for _ in 0..<Int(size.width * size.height / 900) {
                        let x = rnd() * size.width, y = rnd() * size.height
                        let len = 3 + rnd() * 9, angle = rnd() * .pi
                        var p = Path()
                        p.move(to: CGPoint(x: x, y: y))
                        p.addLine(to: CGPoint(x: x + cos(angle) * len, y: y + sin(angle) * len))
                        ctx.stroke(p, with: .color(Color(hex: rnd() > 0.5 ? "#A8875A" : "#F1E2C6").opacity(0.35)), lineWidth: 0.7)
                    }
                case .sakura: dots(24, 1.6, Color(hex: "#E5989B").opacity(0.35))
                case .mint: grid(22, Color(hex: "#81B29A").opacity(0.22))
                case .sky: lines(26, Color(hex: "#7FA7C9").opacity(0.4))
                case .graph:
                    grid(8, Color(hex: "#E07A5F").opacity(0.08), 0.5)
                    grid(40, Color(hex: "#E07A5F").opacity(0.18), 0.8)
                case .memo: lines(28, Color(hex: "#D4B483").opacity(0.5))
                }
            }
        }
    }
}

// MARK: - 和纸胶带

/// 两端撕口的胶带形状
struct TornTape: Shape {
    var teeth = 5
    var depth: CGFloat = 4

    func path(in r: CGRect) -> Path {
        var p = Path()
        let step = r.height / CGFloat(teeth)
        p.move(to: CGPoint(x: r.minX + depth, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - depth, y: r.minY))
        for i in 0..<teeth {
            let y0 = r.minY + step * CGFloat(i)
            p.addLine(to: CGPoint(x: r.maxX, y: y0 + step / 2))
            p.addLine(to: CGPoint(x: r.maxX - depth, y: y0 + step))
        }
        p.addLine(to: CGPoint(x: r.minX + depth, y: r.maxY))
        for i in 0..<teeth {
            let y0 = r.maxY - step * CGFloat(i)
            p.addLine(to: CGPoint(x: r.minX, y: y0 - step / 2))
            p.addLine(to: CGPoint(x: r.minX + depth, y: y0 - step))
        }
        p.closeSubpath()
        return p
    }
}

enum TapePattern: String, CaseIterable {
    case plain, stripe, dot, grid, wave, check, heart, star, flower, zigzag, bigDot

    var title: String {
        switch self {
        case .plain: return "纯色"
        case .stripe: return "斜纹"
        case .dot: return "小圆点"
        case .grid: return "格子"
        case .wave: return "波浪"
        case .check: return "格纹"
        case .heart: return "爱心"
        case .star: return "星星"
        case .flower: return "小花"
        case .zigzag: return "锯齿"
        case .bigDot: return "大波点"
        }
    }
}

struct WashiTape: View {
    let colorHex: String
    let pattern: TapePattern

    var body: some View {
        let color = Color(hex: colorHex)
        TornTape()
            .fill(color.opacity(0.72))
            .overlay {
                Canvas { ctx, size in
                    let mark = GraphicsContext.Shading.color(.white.opacity(0.55))
                    func symbol(_ s: String, _ fontSize: CGFloat, step: CGFloat) {
                        let text = ctx.resolve(Text(s).font(.system(size: fontSize)).foregroundColor(.white.opacity(0.7)))
                        var row = 0
                        for y in stride(from: size.height * 0.3, to: size.height, by: size.height * 0.45) {
                            for x in stride(from: (row % 2 == 0 ? 6 : 6 + step / 2), to: size.width, by: step) {
                                ctx.draw(text, at: CGPoint(x: x, y: y))
                            }
                            row += 1
                        }
                    }
                    switch pattern {
                    case .plain:
                        break
                    case .stripe:
                        for x in stride(from: -size.height, to: size.width, by: 10) {
                            var p = Path()
                            p.move(to: CGPoint(x: x, y: size.height))
                            p.addLine(to: CGPoint(x: x + size.height, y: 0))
                            ctx.stroke(p, with: mark, lineWidth: 3)
                        }
                    case .dot:
                        for x in stride(from: 6, to: size.width, by: 10) {
                            for y in stride(from: 5, to: size.height, by: 9) {
                                ctx.fill(Path(ellipseIn: CGRect(x: x - 1.5, y: y - 1.5, width: 3, height: 3)), with: mark)
                            }
                        }
                    case .bigDot:
                        var row = 0
                        for y in stride(from: size.height * 0.28, to: size.height, by: size.height * 0.45) {
                            for x in stride(from: row % 2 == 0 ? 8 : 16, to: size.width, by: 16) {
                                ctx.fill(Path(ellipseIn: CGRect(x: x - 3.5, y: y - 3.5, width: 7, height: 7)), with: mark)
                            }
                            row += 1
                        }
                    case .grid:
                        for x in stride(from: 0, to: size.width, by: 8) {
                            ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: mark)
                        }
                        for y in stride(from: 0, to: size.height, by: 8) {
                            ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: mark)
                        }
                    case .check:
                        let band = GraphicsContext.Shading.color(.white.opacity(0.28))
                        for x in stride(from: 0, to: size.width, by: 12) {
                            ctx.fill(Path(CGRect(x: x, y: 0, width: 6, height: size.height)), with: band)
                        }
                        for y in stride(from: 0, to: size.height, by: 12) {
                            ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 6)), with: band)
                        }
                    case .wave:
                        for base in [size.height * 0.35, size.height * 0.7] {
                            var p = Path()
                            p.move(to: CGPoint(x: 0, y: base))
                            for x in stride(from: 0, through: size.width, by: 2) {
                                p.addLine(to: CGPoint(x: x, y: base + sin(x / 5) * 2.5))
                            }
                            ctx.stroke(p, with: mark, lineWidth: 1.6)
                        }
                    case .zigzag:
                        var p = Path()
                        let mid = size.height / 2
                        p.move(to: CGPoint(x: 0, y: mid))
                        var up = true
                        for x in stride(from: 5, through: size.width, by: 5) {
                            p.addLine(to: CGPoint(x: x, y: mid + (up ? -5 : 5)))
                            up.toggle()
                        }
                        ctx.stroke(p, with: mark, lineWidth: 2)
                    case .heart: symbol("♥", 8, step: 14)
                    case .star: symbol("★", 8, step: 14)
                    case .flower: symbol("✿", 9, step: 15)
                    }
                }
                .clipShape(TornTape())
            }
    }
}

// MARK: - 印章

enum StampStyle: String, CaseIterable {
    case rect, round, date
    /// 火漆章：text 是徽记名（见 WaxSealView），颜色是蜡的颜色
    case wax
    /// 篆刻章：阳刻（朱文）/ 阴刻（白文），text 是印文
    case yang, yin
}

struct StampView: View {
    let text: String
    let colorHex: String
    var style: StampStyle = .rect
    var date: Date = .now

    var body: some View {
        let color = Color(hex: colorHex)
        Group {
            switch style {
            case .rect:
                Text(text)
                    .font(Theme.handBold(17))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(color, lineWidth: 2.5))
                    .padding(3)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(color, lineWidth: 1))
            case .round:
                Text(text)
                    .font(Theme.handBold(text.count <= 2 ? 22 : 15))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .frame(width: 58, height: 58)
                    .overlay(Circle().stroke(color, lineWidth: 2.5))
                    .padding(3)
                    .overlay(Circle().stroke(color, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
            case .date:
                VStack(spacing: 1) {
                    Text(text).font(Theme.handBold(13))
                    Rectangle().fill(color).frame(height: 1)
                    Text(Fmt.string(date, "yyyy.MM.dd")).font(Theme.handBold(15))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .fixedSize()
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(color, lineWidth: 2))
            case .wax:
                WaxSealView(content: text, colorHex: colorHex)
            case .yang, .yin:
                SealStampView(text: text, colorHex: colorHex, intaglio: style == .yin)
            }
        }
        .foregroundStyle(color)
        // 印泥是半透明的，火漆是实心的蜡；篆刻章自己处理透明度
        .opacity(style == .wax || style == .yang || style == .yin ? 1 : 0.85)
    }
}

// MARK: - 预设

enum DecorPresets {
    struct Stamp: Hashable { let text: String; let hex: String; let style: StampStyle }
    struct Tape: Hashable { let hex: String; let pattern: TapePattern }

    private static let inks = ["#C8553D", "#4F8A5B", "#3D6FA8", "#B5579B", "#D9785F", "#8B6B4A", "#E0A030", "#2A9D8F"]

    static let stamps: [Stamp] = {
        let rect = ["省钱!", "超支了", "值得", "冲动消费", "开心", "吃土中", "发工资啦", "已还款", "记得报销", "下不为例",
                    "快乐水", "仪式感", "已付款", "理性消费", "剁手", "真香", "必需品", "犒劳自己", "存钱中", "不买了",
                    "好物推荐", "踩雷", "回血", "薪水到账"]
        let round = ["已记账", "OK", "赞", "爽", "满足", "心动", "加油", "打卡", "达成", "好评", "省", "穷"]
        let date = ["今日已记账", "今日无消费", "发薪日", "还款日", "账单日", "存钱日"]
        // 火漆：图案 × 蜡色一一搭配
        // 火漆：贵族徽记 × 蜡色一一搭配
        let wax: [(String, String)] = [
            ("fleur-de-lys", "#7B1E2E"), ("lion", "#C59B3A"), ("eagle-emblem", "#2E2B2A"), ("griffin-symbol", "#24406B"),
            ("imperial-crown", "#A3262A"), ("unicorn", "#5E3B7A"), ("heraldic-sun", "#B7643A"), ("stag-head", "#2E5B3F"),
            ("crowned-heart", "#A3262A"), ("laurel-crown", "#C59B3A"), ("crossed-swords", "#2E2B2A"), ("rose", "#7B1E2E"),
            ("horse-head", "#24406B"), ("pegasus", "#6F8FA8"), ("swan", "#2E5B3F"), ("dove", "#D48A9A"),
        ]
        // 篆刻：印泥红为主，夹几方深红、赭石
        let yang = ["年年有余", "知足常乐", "积少成多", "一日一记", "惜福", "小满", "福", "省"]
        let yin = ["日进斗金", "精打细算", "岁岁平安", "吉祥如意", "清欢", "随喜", "记", "存"]
        let sealInks = ["#C0392B", "#B03A2E", "#A93226", "#C0392B", "#9E2A2B", "#C0392B", "#B5452A", "#C0392B"]
        var out: [Stamp] = []
        for (i, t) in rect.enumerated() { out.append(Stamp(text: t, hex: inks[i % inks.count], style: .rect)) }
        for (i, t) in round.enumerated() { out.append(Stamp(text: t, hex: inks[(i + 3) % inks.count], style: .round)) }
        for (i, t) in date.enumerated() { out.append(Stamp(text: t, hex: inks[(i + 5) % inks.count], style: .date)) }
        for (t, hex) in wax { out.append(Stamp(text: t, hex: hex, style: .wax)) }
        for (i, t) in yang.enumerated() { out.append(Stamp(text: t, hex: sealInks[i % sealInks.count], style: .yang)) }
        for (i, t) in yin.enumerated() { out.append(Stamp(text: t, hex: sealInks[(i + 3) % sealInks.count], style: .yin)) }
        return out
    }()

    static let tapes: [Tape] = {
        let colors = ["#E5989B", "#F2C46D", "#7FA7C9", "#A7C4A0", "#B5A0C9", "#E8A87C", "#8CC7C0", "#F0A6CA",
                      "#D4B483", "#9DB4E0", "#E07A5F", "#81B29A"]
        let patterns: [TapePattern] = [.stripe, .dot, .grid, .wave, .check, .heart, .star, .flower, .zigzag, .bigDot, .plain]
        var out: [Tape] = []
        // 每种花纹配 3 个颜色，错开排列
        for (i, p) in patterns.enumerated() {
            for j in 0..<3 { out.append(Tape(hex: colors[(i * 5 + j * 4) % colors.count], pattern: p)) }
        }
        return out
    }()
}

// MARK: - 贴纸

extension StickerLibrary {
    static func assetName(_ slug: String) -> String { "st-" + slug }

    static func exists(_ slug: String) -> Bool { UIImage(named: assetName(slug)) != nil }

    /// 旧版本的贴纸存的是 emoji，换成对应的 Fluent 插画（按 emoji 字符对照）
    static func migrateLegacy(in context: ModelContext) {
        let sticker = ItemKind.sticker.rawValue
        let items = (try? context.fetch(FetchDescriptor<PageItem>(predicate: #Predicate { $0.kindRaw == sticker }))) ?? []
        guard items.contains(where: { !exists($0.content) }) else { return }
        func norm(_ s: String) -> String { s.replacingOccurrences(of: "\u{FE0F}", with: "") }
        var byGlyph: [String: String] = [:]
        for g in groups { for i in g.items { byGlyph[norm(i.glyph)] = i.slug } }
        for item in items where !exists(item.content) {
            if let slug = byGlyph[norm(item.content)] { item.content = slug }
        }
    }
}

/// 贴纸：Fluent 3D 插画加工的实物贴纸；资源里没有的（旧数据里少数对不上的 emoji）按文字显示
struct StickerView: View {
    let content: String
    var size: CGFloat = 52

    var body: some View {
        if StickerLibrary.exists(content) {
            Image(StickerLibrary.assetName(content))
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            Text(content).font(.system(size: size * 0.85))
        }
    }
}
