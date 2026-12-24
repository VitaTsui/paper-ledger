import SwiftUI
import CoreText

/// 手写便签的装饰样式。存在 PageItem.variant 里
enum TextFrame: String, CaseIterable, Identifiable {
    // 旧数据里的 speech / thought / tag / banner 原样保留，对应每类的第一种
    case plain, sticky, border, dashed
    case speech, speechCandy, speechSketch
    case thought, thoughtLine, thoughtDots
    case tag, tagHang, tagTicket
    case banner, bannerTape, bannerFlag
    case marker
    var id: String { rawValue }

    /// 有描边线的样式：可以选边框粗细（便利贴、缎带这些没有线的不给选）
    var hasStroke: Bool {
        switch self {
        case .border, .dashed, .speech, .speechSketch, .thoughtLine, .thoughtDots,
             .tag, .tagHang, .tagTicket, .bannerFlag: return true
        default: return false
        }
    }

    var title: String {
        switch self {
        case .plain: return "无"
        case .sticky: return "便利贴"
        case .border: return "边框"
        case .dashed: return "虚线框"
        case .speech: return "对话气泡"
        case .speechCandy: return "糖果气泡"
        case .speechSketch: return "手绘气泡"
        case .thought: return "思考云"
        case .thoughtLine: return "线条云"
        case .thoughtDots: return "点点气泡"
        case .tag: return "布标签"
        case .tagHang: return "吊牌"
        case .tagTicket: return "票根"
        case .banner: return "缎带"
        case .bannerTape: return "纸胶带"
        case .bannerFlag: return "标题旗"
        case .marker: return "荧光笔"
        }
    }
}

/// 带装饰的手写文字。气泡、标签、横幅的装饰色：默认深色墨水时用主题珊瑚色（黑色装饰太沉），选了彩色墨水就跟墨水
struct DecoratedText: View {
    let text: String
    let inkHex: String
    var frame: TextFrame = .plain
    var fontSize: CGFloat = 18
    var maxWidth: CGFloat = 220
    var pen: PenKind = .none
    var penWeight: Double = 0.4
    /// 边框线粗细倍数（FrameWeight）
    var frameWeight: Double = 1
    /// 字本身的描边粗细（TextOutline.rawValue，0 = 无）和颜色
    var outlineWidth: Double = 0
    var outlineHex: String = "#FFFFFF"

    private var outlineSpec: (width: CGFloat, color: Color)? {
        outlineWidth > 0 ? (CGFloat(outlineWidth), Color(hex: outlineHex)) : nil
    }

    var body: some View {
        let ink = Color(hex: inkHex)
        // 按实际字体和宽度断好行再逐行显示：宽度等于最长那一行。
        // 不用 .frame(maxWidth:)，那样在画布上会被撑满到 maxWidth，短文字右边留一大片空白
        let lines = TextLines.split(text, font: pen.uiFont(fontSize), width: maxWidth)
        let label = lineStack(lines, color: ink)
        let tone = inkHex.uppercased() == "#3A3631" ? Theme.accent : ink
        let w = CGFloat(frameWeight)
        let k = fontSize / 17   // 间距跟字号走：样式预览用小字号时整体等比缩小

        switch frame {
        case .plain:
            label
        case .sticky:
            label
                .padding(fontSize * 0.8)
                // 最小尺寸跟着字号走（预览用小字号时也就小），不会超出预览格子
                .frame(minWidth: fontSize * 6, minHeight: fontSize * 5, alignment: .topLeading)
                .background(Color(hex: "#FFF1A8"))
                .shadow(color: .black.opacity(0.14), radius: 2, x: 1, y: 3)
                .padding(.top, 8) // 胶带算进自身大小
                .overlay(alignment: .top) {
                    WashiTape(colorHex: "#E5989B", pattern: .stripe)
                        .frame(width: 52, height: 15)
                        .rotationEffect(.degrees(-4))
                }
        case .border:
            label
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Theme.paper.opacity(0.9), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(ink, lineWidth: 1.8 * w))
                .padding(3)
                .overlay(RoundedRectangle(cornerRadius: 13).stroke(ink.opacity(0.5), lineWidth: 0.8 * w))
        case .dashed:
            label
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10)
                    .stroke(ink.opacity(0.8), style: StrokeStyle(lineWidth: 1.5 * w, dash: [6 * w, 4 * w])))
        case .speech:
            // 淡彩底 + 细描边
            label
                .padding(.horizontal, 16 * k).padding(.top, 10 * k).padding(.bottom, 10 * k + SoftBubble.tail)
                .background(SoftBubble().fill(Theme.paper).overlay(SoftBubble().fill(tone.opacity(0.14))))
                .overlay(SoftBubble().stroke(tone.opacity(0.8), lineWidth: 1.3 * w))
        case .speechCandy:
            // 实心糖果色，白字
            lineStack(lines, color: .white)
                .padding(.horizontal, 18 * k).padding(.top, 10 * k).padding(.bottom, 10 * k + SoftBubble.tail)
                .background(SoftBubble(radius: 40).fill(tone.opacity(0.9)).shadow(color: tone.opacity(0.35), radius: 4, y: 2))
        case .speechSketch:
            // 白底 + 两遍略错开的墨线，像手画的
            label
                .padding(.horizontal, 16 * k).padding(.top, 10 * k).padding(.bottom, 10 * k + SoftBubble.tail)
                .background(SoftBubble().fill(.white))
                .overlay(SoftBubble().stroke(ink, lineWidth: 1.4 * w))
                .overlay(SoftBubble().stroke(ink.opacity(0.35), lineWidth: 1 * w).rotationEffect(.degrees(-1.2)).offset(x: 1.5, y: 1))
        case .thought:
            // 一圈圆泡泡拼成的云，纯淡彩
            label
                .padding(.horizontal, 26 * k).padding(.vertical, 22 * k)
                .background(PuffCloud(fill: tone, alpha: 0.2).background(PuffCloud(fill: Theme.paper)))
                .overlay(alignment: .bottomLeading) {
                    ZStack(alignment: .topLeading) {
                        Circle().fill(tone.opacity(0.2)).frame(width: 12, height: 12)
                        Circle().fill(tone.opacity(0.2)).frame(width: 7, height: 7).offset(x: -9, y: 13)
                    }
                    .offset(x: 22 * k, y: 8)
                }
                .padding(.bottom, 20).padding(.leading, 6)
        case .thoughtLine:
            // 白底云朵 + 细线
            label
                .padding(.horizontal, 24 * k).padding(.vertical, 20 * k)
                .background(CloudShape(bump: 6).fill(.white))
                .overlay(CloudShape(bump: 6).stroke(tone, style: StrokeStyle(lineWidth: 1.3 * w, lineJoin: .round)))
                .overlay(alignment: .bottomLeading) {
                    ZStack(alignment: .topLeading) {
                        Circle().fill(.white).overlay(Circle().stroke(tone, lineWidth: 1.2 * w)).frame(width: 11, height: 11)
                        Circle().fill(.white).overlay(Circle().stroke(tone, lineWidth: 1.1 * w)).frame(width: 6, height: 6).offset(x: -8, y: 12)
                    }
                    .offset(x: 20 * k, y: 10)
                }
                .padding(.bottom, 20).padding(.leading, 6)
        case .thoughtDots:
            // 胶囊 + 虚线 + 三个渐小的点
            label
                .padding(.horizontal, 18 * k).padding(.vertical, 10 * k)
                .background(Capsule().fill(Theme.paper).overlay(Capsule().fill(tone.opacity(0.12))))
                .overlay(Capsule().stroke(tone.opacity(0.8), style: StrokeStyle(lineWidth: 1.3 * w, dash: [4 * w, 3 * w])))
                .overlay(alignment: .bottomLeading) {
                    HStack(alignment: .top, spacing: 3) {
                        Circle().frame(width: 8, height: 8)
                        Circle().frame(width: 5, height: 5).offset(y: 7)
                        Circle().frame(width: 3, height: 3).offset(y: 12)
                    }
                    .foregroundStyle(tone.opacity(0.6))
                    .offset(x: 18 * k, y: 12)
                }
                .padding(.bottom, 18)
        case .tag:
            // 布标：淡彩底 + 内圈白色缝线
            label
                .padding(.horizontal, 16 * k).padding(.vertical, 9 * k)
                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.paper).overlay(RoundedRectangle(cornerRadius: 6).fill(tone.opacity(0.28))))
                .overlay(RoundedRectangle(cornerRadius: 4).inset(by: 3.5)
                    .stroke(.white.opacity(0.95), style: StrokeStyle(lineWidth: 1.2 * w, dash: [4 * w, 3 * w])))
                .shadow(color: .black.opacity(0.08), radius: 1, y: 1)
        case .tagHang:
            // 吊牌：左端尖角 + 孔眼
            label
                .padding(.leading, 30 * k).padding(.trailing, 16 * k).padding(.vertical, 9 * k)
                .background(TagShape().fill(Theme.paper).overlay(TagShape().fill(tone.opacity(0.3))))
                .overlay(alignment: .leading) {
                    Circle().fill(Theme.paper).overlay(Circle().stroke(tone.opacity(0.7), lineWidth: 1.5 * w))
                        .frame(width: 9, height: 9).padding(.leading, 14 * k)
                }
                .shadow(color: .black.opacity(0.08), radius: 1, y: 1)
        case .tagTicket:
            // 票根：两侧半圆缺口 + 左边一道虚线
            label
                .padding(.leading, 30 * k).padding(.trailing, 18 * k).padding(.vertical, 10 * k)
                .background(TicketShape().fill(Theme.paper).overlay(TicketShape().fill(tone.opacity(0.26))))
                .overlay(alignment: .leading) {
                    DashedVLine().stroke(tone.opacity(0.6), style: StrokeStyle(lineWidth: 1.2 * w, dash: [3 * w, 3 * w]))
                        .frame(width: 1).padding(.vertical, 5).padding(.leading, 18 * k)
                }
        case .banner:
            // 彩色缎带：主带 + 两端燕尾尾巴绕到后面 + 折角
            lineStack(lines, color: .white)
                .padding(.horizontal, 18 * k).padding(.vertical, 7 * k)
                .background(Rectangle().fill(tone))
                .background(alignment: .bottomLeading) {
                    RibbonTail(notchOnLeft: true).fill(tone.opacity(0.75)).frame(width: 24).offset(x: -14, y: 7)
                        .overlay(alignment: .topTrailing) { RibbonFold().fill(Color.black.opacity(0.25)).frame(width: 10, height: 7).offset(x: -14, y: 7) }
                }
                .background(alignment: .bottomTrailing) {
                    RibbonTail(notchOnLeft: false).fill(tone.opacity(0.75)).frame(width: 24).offset(x: 14, y: 7)
                        .overlay(alignment: .topLeading) { RibbonFold().scale(x: -1).fill(Color.black.opacity(0.25)).frame(width: 10, height: 7).offset(x: 14, y: 7) }
                }
                .padding(.horizontal, 14).padding(.bottom, 7) // 尾巴算进自身大小
        case .bannerTape:
            // 纸胶带：半透明彩条 + 白色斜纹 + 两端撕口
            label
                .padding(.horizontal, 20 * k).padding(.vertical, 8 * k)
                .background {
                    ZStack {
                        TornStrip().fill(tone.opacity(0.35))
                        Canvas { c, size in
                            var x: CGFloat = -size.height
                            while x < size.width {
                                var p = Path()
                                p.move(to: CGPoint(x: x, y: size.height)); p.addLine(to: CGPoint(x: x + size.height, y: 0))
                                c.stroke(p, with: .color(.white.opacity(0.35)), lineWidth: 3)
                                x += 9
                            }
                        }
                        .mask(TornStrip())
                    }
                }
                .rotationEffect(.degrees(-2))
        case .bannerFlag:
            // 标题旗：两端 V 口，淡彩底 + 内圈虚线
            label
                .padding(.horizontal, 26 * k).padding(.vertical, 9 * k)
                .background(BannerShape().fill(Theme.paper).overlay(BannerShape().fill(tone.opacity(0.22))))
                .overlay(BannerShape().stroke(tone.opacity(0.85), lineWidth: 1.3 * w))
                .overlay(BannerShape(inset: 4).stroke(tone.opacity(0.45), style: StrokeStyle(lineWidth: 1 * w, dash: [3 * w, 2 * w])))
        case .marker:
            // 每一行各涂一道：先按实际字体和宽度算出断行，再逐行显示
            let lines = TextLines.split(text, font: pen.uiFont(fontSize), width: maxWidth)
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                    PenText(line: line, font: pen.uiFont(fontSize), kind: pen, weight: penWeight, color: ink,
                            isDefaultInk: inkHex.uppercased() == "#3A3631", outline: outlineSpec)
                        .padding(.horizontal, 3)
                        .background(alignment: .bottom) {
                            if !line.trimmingCharacters(in: .whitespaces).isEmpty {
                                GeometryReader { geo in
                                    Rectangle()
                                        .fill(Color(hex: "#FFE066").opacity(0.75))
                                        .frame(height: geo.size.height * 0.5)
                                        .frame(maxHeight: .infinity, alignment: .bottom)
                                        .rotationEffect(.degrees(i % 2 == 0 ? -1.2 : 0.8))
                                }
                            }
                        }
                }
            }
        }
    }
}

/// 对话气泡：圆角框 + 底边偏左一条圆润的小尾巴，一笔连成，描边在尾巴处不断开
struct SoftBubble: Shape {
    static let tail: CGFloat = 10
    var radius: CGFloat = 16

    func path(in r: CGRect) -> Path {
        let b = r.maxY - Self.tail
        let rad = min(radius, (b - r.minY) / 2)
        let tx = r.minX + max(26, r.width * 0.22)
        var p = Path()
        p.move(to: CGPoint(x: r.minX + rad, y: r.minY))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: b), radius: rad)
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: b), tangent2End: CGPoint(x: r.minX, y: b), radius: rad)
        p.addLine(to: CGPoint(x: tx + 9, y: b))
        p.addCurve(to: CGPoint(x: tx - 4, y: r.maxY), control1: CGPoint(x: tx + 4, y: b + 4), control2: CGPoint(x: tx, y: r.maxY))
        p.addCurve(to: CGPoint(x: tx - 6, y: b), control1: CGPoint(x: tx - 3, y: b + 5), control2: CGPoint(x: tx - 4, y: b + 2))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: b), tangent2End: CGPoint(x: r.minX, y: r.minY), radius: rad)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY), radius: rad)
        p.closeSubpath()
        return p
    }
}

/// 用一圈大小相近的圆拼出的云（圆心在内框边上），只填色不描边。
/// 先实色拼好再整体变淡，圆和圆重叠处不会更深
struct PuffCloud: View {
    let fill: Color
    var alpha: Double = 1

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height, r: CGFloat = min(14, h / 3)
            let inner = CGRect(x: r, y: r, width: max(w - 2 * r, 1), height: max(h - 2 * r, 1))
            let nx = max(2, Int(inner.width / (r * 1.3))), ny = max(1, Int(inner.height / (r * 1.3)))
            let pts = Self.rim(inner, nx: nx, ny: ny)
            ZStack {
                Rectangle().fill(fill).frame(width: inner.width, height: inner.height).position(x: w / 2, y: h / 2)
                ForEach(Array(pts.enumerated()), id: \.offset) { i, pt in
                    Circle().fill(fill).frame(width: r * 2 * (i % 2 == 0 ? 1 : 0.85)).position(pt)
                }
            }
            .compositingGroup()
            .opacity(alpha)
        }
    }

    /// 内框四条边上等分的点：上边、下边、左边、右边依次排（圆的大小按序号交替）。
    /// 写成一个函数逐段算：原来四段 map 用 + 拼成一个表达式，Xcode 26 的编译器类型推断超时，编不过
    static func rim(_ inner: CGRect, nx: Int, ny: Int) -> [CGPoint] {
        var pts: [CGPoint] = []
        for y in [inner.minY, inner.maxY] {
            for i in 0...nx { pts.append(CGPoint(x: inner.minX + inner.width * CGFloat(i) / CGFloat(nx), y: y)) }
        }
        for x in [inner.minX, inner.maxX] {
            for i in 0...ny { pts.append(CGPoint(x: x, y: inner.minY + inner.height * CGFloat(i) / CGFloat(ny))) }
        }
        return pts
    }
}

/// 票根：圆角矩形，左右中间各挖一个半圆缺口
struct TicketShape: Shape {
    func path(in r: CGRect) -> Path {
        let n: CGFloat = 6
        return Path(roundedRect: r, cornerRadius: 5)
            .subtracting(Path(ellipseIn: CGRect(x: r.minX - n, y: r.midY - n, width: 2 * n, height: 2 * n)))
            .subtracting(Path(ellipseIn: CGRect(x: r.maxX - n, y: r.midY - n, width: 2 * n, height: 2 * n)))
    }
}

/// 竖直的一条线（配虚线描边用）
struct DashedVLine: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        return p
    }
}

/// 纸胶带条：两端锯齿撕口
struct TornStrip: Shape {
    func path(in r: CGRect) -> Path {
        let teeth = max(3, Int(r.height / 5)), d: CGFloat = 3.5
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        for i in 1...teeth * 2 {
            p.addLine(to: CGPoint(x: r.maxX - (i % 2 == 1 ? d : 0), y: r.minY + r.height * CGFloat(i) / CGFloat(teeth * 2)))
        }
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        for i in (0..<teeth * 2).reversed() {
            p.addLine(to: CGPoint(x: r.minX + (i % 2 == 1 ? d : 0), y: r.minY + r.height * CGFloat(i) / CGFloat(teeth * 2)))
        }
        p.closeSubpath()
        return p
    }
}

/// 云朵：沿圆角矩形四边排一圈向外鼓的弧（个数按边长自动算）
struct CloudShape: Shape {
    var bump: CGFloat = 7

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: bump, dy: bump)
        let nx = max(3, Int(r.width / 26)), ny = max(2, Int(r.height / 24))
        var corners: [CGPoint] = []
        // 顺时针：上边、右边、下边、左边上的点
        for i in 0...nx { corners.append(CGPoint(x: r.minX + r.width * CGFloat(i) / CGFloat(nx), y: r.minY)) }
        for i in 1...ny { corners.append(CGPoint(x: r.maxX, y: r.minY + r.height * CGFloat(i) / CGFloat(ny))) }
        for i in (0..<nx).reversed() { corners.append(CGPoint(x: r.minX + r.width * CGFloat(i) / CGFloat(nx), y: r.maxY)) }
        for i in (1..<ny).reversed() { corners.append(CGPoint(x: r.minX, y: r.minY + r.height * CGFloat(i) / CGFloat(ny))) }
        let c = CGPoint(x: r.midX, y: r.midY)
        var p = Path()
        p.move(to: corners[0])
        for k in 0..<corners.count {
            let a = corners[k], b = corners[(k + 1) % corners.count]
            let m = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            // 控制点从中心往外推，弧向外鼓
            let dx = m.x - c.x, dy = m.y - c.y
            let len = max(hypot(dx, dy), 1)
            let ctrl = CGPoint(x: m.x + dx / len * bump * 2.2, y: m.y + dy / len * bump * 2.2)
            p.addQuadCurve(to: b, control: ctrl)
        }
        p.closeSubpath()
        return p
    }
}

/// 横幅尾巴：一截带燕尾剪口的带子
struct RibbonTail: Shape {
    let notchOnLeft: Bool
    func path(in r: CGRect) -> Path {
        let n: CGFloat = 8
        var p = Path()
        if notchOnLeft {
            p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX + n, y: r.midY))
        } else {
            p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - n, y: r.midY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        }
        p.closeSubpath()
        return p
    }
}

/// 横幅主带和尾巴交界处的小三角（折痕）
struct RibbonFold: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// 吊牌：左端尖角，右侧圆角
struct TagShape: Shape {
    func path(in r: CGRect) -> Path {
        let point: CGFloat = 16, radius: CGFloat = 8
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY))
        p.addLine(to: CGPoint(x: r.minX + point, y: r.minY))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: radius)
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY), radius: radius)
        p.addLine(to: CGPoint(x: r.minX + point, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// 标题旗：两端 V 口。inset > 0 时画在里面一圈（内框虚线用）
struct BannerShape: Shape {
    var inset: CGFloat = 0
    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset * 1.6, dy: inset)
        let notch: CGFloat = 12
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - notch, y: r.midY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + notch, y: r.midY))
        p.closeSubpath()
        return p
    }
}

extension DecoratedText {
    func lineStack(_ lines: [String], color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                PenText(line: line, font: pen.uiFont(fontSize), kind: pen, weight: penWeight, color: color,
                        isDefaultInk: inkHex.uppercased() == "#3A3631", outline: outlineSpec)
            }
        }
    }
}

/// 按实际字体和宽度把文字分成显示时的各行（手动换行处也会断开）
enum TextLines {
    static func split(_ text: String, font: UIFont, width: CGFloat) -> [String] {
        var out: [String] = []
        for para in text.components(separatedBy: "\n") {
            guard !para.isEmpty else { out.append(""); continue }
            let attr = NSAttributedString(string: para, attributes: [.font: font])
            let typesetter = CTTypesetterCreateWithAttributedString(attr)
            let ns = para as NSString
            var start = 0
            while start < ns.length {
                let count = max(CTTypesetterSuggestLineBreak(typesetter, start, Double(width)), 1)
                out.append(ns.substring(with: NSRange(location: start, length: count)))
                start += count
            }
        }
        return out
    }
}

/// 文字样式的边框粗细：在各样式原来的线宽上乘倍数
enum FrameWeight: Double, CaseIterable, Identifiable {
    case thin = 1, medium = 1.8, thick = 2.8
    var id: Double { rawValue }
    var title: String {
        switch self {
        case .thin: return "细"
        case .medium: return "中"
        case .thick: return "粗"
        }
    }
}

/// 字本身的描边粗细（点）
enum TextOutline: Double, CaseIterable, Identifiable {
    case none = 0, thin = 1.5, medium = 2.5, thick = 4
    var id: Double { rawValue }
    var title: String {
        switch self {
        case .none: return "无"
        case .thin: return "细"
        case .medium: return "中"
        case .thick: return "粗"
        }
    }
}
