import SwiftUI

/// 手绘涂鸦风图标。全部在 24×24 的坐标里用「带轻微抖动的线」画出，替代系统 SF Symbols
enum Doodle: Int, CaseIterable {
    case book, chart, wallet
    case smile, stamp, text, tape
    case pencil, zoomOut, zoomIn, rotate, trash, check, plus
    case chevronLeft, chevronRight, arrowOut, arrowIn
    case list, grid, calendar, backspace
    case photo, repeatCycle, paper
    case rotateLeft // 新图标加在最后：rawValue 是手绘抖动的种子，插在中间会让后面的图标全变样
    case flipH, flipV
    case multiSelect, selectAll
    case cardStyle
    case export
}

/// 画图标的显示组件：颜色跟随 foregroundStyle
struct DoodleIcon: View {
    let doodle: Doodle
    var size: CGFloat = 22
    var weight: CGFloat = 1.8 // 24 坐标下的线宽

    init(_ doodle: Doodle, size: CGFloat = 22, weight: CGFloat = 1.8) {
        self.doodle = doodle
        self.size = size
        self.weight = weight
    }

    var body: some View {
        DoodleShape(doodle: doodle)
            .stroke(style: StrokeStyle(lineWidth: weight * size / 24, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
    }
}

struct DoodleShape: Shape {
    let doodle: Doodle

    func path(in rect: CGRect) -> Path {
        var pen = Pen(seed: UInt64(doodle.rawValue) &* 2_654_435_761 &+ 97)
        pen.draw(doodle)
        let s = min(rect.width, rect.height) / 24
        let t = CGAffineTransform(translationX: rect.midX - 12 * s, y: rect.midY - 12 * s).scaledBy(x: s, y: s)
        return pen.path.applying(t)
    }
}

private func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

/// 简单的「手抖」画笔：直线画成微弯的二次曲线，圆画成略不圆、首尾稍微重叠的样子
struct Pen {
    var path = Path()
    var seed: UInt64

    /// 固定种子的伪随机数，-1...1；同一个图标每次画出来都一样
    private mutating func rnd() -> CGFloat {
        seed ^= seed << 13
        seed ^= seed >> 7
        seed ^= seed << 17
        return CGFloat(seed % 2001) / 1000 - 1
    }

    private mutating func seg(_ a: CGPoint, _ b: CGPoint, _ wobble: CGFloat) {
        let dx = b.x - a.x, dy = b.y - a.y
        let len = max(hypot(dx, dy), 0.001)
        let o = rnd() * wobble * min(len / 8, 1)
        let control = pt((a.x + b.x) / 2 - dy / len * o, (a.y + b.y) / 2 + dx / len * o)
        path.addQuadCurve(to: b, control: control)
    }

    mutating func line(_ a: CGPoint, _ b: CGPoint, wobble: CGFloat = 0.6) {
        path.move(to: a)
        seg(a, b, wobble)
    }

    mutating func poly(_ pts: [CGPoint], closed: Bool = false, wobble: CGFloat = 0.6) {
        guard let first = pts.first else { return }
        path.move(to: first)
        for i in 1..<pts.count { seg(pts[i - 1], pts[i], wobble) }
        if closed { seg(pts[pts.count - 1], first, wobble) }
    }

    /// 穿过各点中点的平滑曲线
    mutating func curve(_ pts: [CGPoint]) {
        guard pts.count > 2 else { poly(pts); return }
        path.move(to: pts[0])
        path.addLine(to: mid(pts[0], pts[1]))
        for i in 1..<(pts.count - 1) {
            path.addQuadCurve(to: mid(pts[i], pts[i + 1]), control: pts[i])
        }
        path.addLine(to: pts[pts.count - 1])
    }

    mutating func circle(_ c: CGPoint, _ r: CGFloat, wobble: CGFloat = 0.35) {
        let n = 8
        let a0 = rnd() * .pi
        var pts: [CGPoint] = []
        for i in 0..<n {
            let a = a0 + CGFloat(i) * 2 * .pi / CGFloat(n)
            let rr = r + rnd() * wobble
            pts.append(pt(c.x + rr * cos(a), c.y + rr * sin(a)))
        }
        // 收尾时多画一点，像手画的圆首尾交叠
        let endA = a0 + 2 * .pi + 0.5
        pts.append(pts[0])
        pts.append(pts[1])
        let rr = r - wobble
        let last = pt(c.x + rr * cos(endA), c.y + rr * sin(endA))
        path.move(to: mid(pts[0], pts[1]))
        for i in 1..<(pts.count - 1) {
            path.addQuadCurve(to: mid(pts[i], pts[i + 1]), control: pts[i])
        }
        path.addLine(to: last)
    }

    mutating func dot(_ c: CGPoint) {
        path.addEllipse(in: CGRect(x: c.x - 0.6, y: c.y - 0.6, width: 1.2, height: 1.2))
    }

    mutating func roundRect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, wobble: CGFloat = 0.5) {
        path.move(to: pt(x + r, y))
        seg(pt(x + r, y), pt(x + w - r, y), wobble)
        path.addQuadCurve(to: pt(x + w, y + r), control: pt(x + w, y))
        seg(pt(x + w, y + r), pt(x + w, y + h - r), wobble)
        path.addQuadCurve(to: pt(x + w - r, y + h), control: pt(x + w, y + h))
        seg(pt(x + w - r, y + h), pt(x + r, y + h), wobble)
        path.addQuadCurve(to: pt(x, y + h - r), control: pt(x, y + h))
        seg(pt(x, y + h - r), pt(x, y + r), wobble)
        path.addQuadCurve(to: pt(x + r + 0.4, y - 0.2), control: pt(x, y))
    }

    /// 圆弧上的点；角度为度，y 轴向下，所以角度增大是顺时针
    func arc(_ c: CGPoint, _ r: CGFloat, _ from: CGFloat, _ to: CGFloat, steps: Int = 10) -> [CGPoint] {
        (0...steps).map { i in
            let a = (from + (to - from) * CGFloat(i) / CGFloat(steps)) * .pi / 180
            return pt(c.x + r * cos(a), c.y + r * sin(a))
        }
    }

    /// 箭头：tip 为尖端，dir 为箭头朝向（度）
    mutating func arrowHead(_ tip: CGPoint, _ dir: CGFloat, _ len: CGFloat = 4) {
        for side in [CGFloat(150), -150] {
            let a = (dir + side) * .pi / 180
            line(tip, pt(tip.x + len * cos(a), tip.y + len * sin(a)), wobble: 0.2)
        }
    }

    private func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { pt((a.x + b.x) / 2, (a.y + b.y) / 2) }

    // MARK: - 各图标

    mutating func draw(_ d: Doodle) {
        switch d {
        case .book:
            roundRect(5, 3, 15, 18, 2)
            line(pt(8.5, 3.5), pt(8.5, 20.5), wobble: 0.3)
            poly([pt(13.5, 3), pt(13.5, 9.5), pt(15, 8.2), pt(16.5, 9.5), pt(16.5, 3)], wobble: 0.2)
        case .chart:
            let c = pt(10.5, 13.5)
            curve(arc(c, 7.5, 0, 270))
            line(c, pt(18, 13.5), wobble: 0.3)
            line(c, pt(10.5, 6), wobble: 0.3)
            let c2 = pt(13, 11)
            curve(arc(c2, 7.5, 270, 360, steps: 4))
            line(c2, pt(13, 3.5), wobble: 0.3)
            line(c2, pt(20.5, 11), wobble: 0.3)
        case .wallet:
            roundRect(3, 7.5, 18, 13, 2.5)
            poly([pt(5.5, 7.5), pt(15, 3.5), pt(17, 7.5)], wobble: 0.3)
            roundRect(14, 11.5, 7, 5, 1.5, wobble: 0.2)
            dot(pt(17, 14))
        case .smile:
            circle(pt(12, 12), 9)
            line(pt(9, 9.2), pt(9, 10.8), wobble: 0)
            line(pt(15, 9.2), pt(15, 10.8), wobble: 0)
            curve([pt(7.8, 13.8), pt(10, 16.6), pt(12, 17.2), pt(14, 16.6), pt(16.2, 13.8)])
        case .stamp:
            circle(pt(12, 5.5), 2.6, wobble: 0.15)
            poly([pt(10.6, 8), pt(10.2, 12), pt(13.8, 12), pt(13.4, 8)], wobble: 0.2)
            roundRect(5, 12, 14, 4.5, 1.2)
            line(pt(5, 20), pt(19, 20))
        case .text:
            line(pt(5, 5.8), pt(19, 5.2))
            line(pt(5, 5.8), pt(5.2, 7.6), wobble: 0)
            line(pt(19, 5.2), pt(19.1, 7.2), wobble: 0)
            line(pt(12, 5.5), pt(12.2, 19.5))
            line(pt(9.4, 19.6), pt(14.8, 19.4), wobble: 0.3)
        case .tape:
            circle(pt(9.5, 11), 6.5)
            circle(pt(9.5, 11), 2.6, wobble: 0.15)
            poly([pt(16, 11.5), pt(16, 20.5), pt(17.3, 19.6), pt(18.6, 20.5), pt(20, 19.6), pt(20, 13)], wobble: 0.2)
            line(pt(20, 13), pt(14.5, 6.5), wobble: 0.4)
        case .pencil:
            poly([pt(4.5, 19.5), pt(5.6, 15.2), pt(15.8, 5), pt(19, 8.2), pt(8.8, 18.4)], closed: true, wobble: 0.3)
            line(pt(13.6, 7.2), pt(16.8, 10.4), wobble: 0.2)
            line(pt(5.6, 15.2), pt(8.8, 18.4), wobble: 0.2)
        case .zoomOut, .zoomIn:
            circle(pt(10.5, 10.5), 6.5)
            line(pt(15.3, 15.3), pt(20, 20), wobble: 0.3)
            line(pt(7.6, 10.5), pt(13.4, 10.5), wobble: 0.3)
            if d == .zoomIn { line(pt(10.5, 7.6), pt(10.5, 13.4), wobble: 0.3) }
        case .rotate:
            let pts = arc(pt(12, 12.5), 7.5, 30, 295, steps: 12)
            curve(pts)
            arrowHead(pts[pts.count - 1], 295 + 90, 4.2)
        case .rotateLeft:
            // 「rotate」左右镜像：逆时针
            let pts = arc(pt(12, 12.5), 7.5, 150, -115, steps: 12)
            curve(pts)
            arrowHead(pts[pts.count - 1], -115 - 90, 4.2)
        case .flipH:
            // 中间一条对称轴，两边一对镜像的三角
            line(pt(12, 3), pt(12, 21), wobble: 0.3)
            poly([pt(9.5, 6.5), pt(9.5, 17.5), pt(3, 17.5)], closed: true)
            poly([pt(14.5, 6.5), pt(14.5, 17.5), pt(21, 17.5)], closed: true)
        case .flipV:
            line(pt(3, 12), pt(21, 12), wobble: 0.3)
            poly([pt(6.5, 9.5), pt(17.5, 9.5), pt(17.5, 3)], closed: true)
            poly([pt(6.5, 14.5), pt(17.5, 14.5), pt(17.5, 21)], closed: true)
        case .multiSelect:
            // 两张叠着的卡片，前面那张打勾
            roundRect(3, 3, 12, 12, 2.5)
            roundRect(9, 9, 12, 12, 2.5)
            poly([pt(12, 15.2), pt(14.3, 17.5), pt(18.3, 12.8)], wobble: 0.3)
        case .cardStyle:
            // 两张叠着的卡片，前面那张贴着胶带
            roundRect(7.5, 3.5, 13, 10, 1.5)
            roundRect(3.5, 9, 13, 11.5, 1.5)
            line(pt(7, 9.3), pt(12.5, 8.4), wobble: 0.2)
            line(pt(6.5, 14.5), pt(13, 14.5), wobble: 0.2)
            line(pt(6.5, 17.5), pt(11, 17.5), wobble: 0.2)
        case .export:
            // 托盘里一支朝上的箭头
            poly([pt(8, 10), pt(5, 10), pt(5, 20), pt(19, 20), pt(19, 10), pt(16, 10)], wobble: 0.4)
            line(pt(12, 15), pt(12.1, 3.5), wobble: 0.3)
            poly([pt(8.5, 7), pt(12.1, 3.5), pt(15.5, 7)], wobble: 0.2)
        case .selectAll:
            // 四张小卡片都打勾
            roundRect(3.5, 3.5, 7.5, 7.5, 2)
            roundRect(13, 3.5, 7.5, 7.5, 2)
            roundRect(3.5, 13, 7.5, 7.5, 2)
            roundRect(13, 13, 7.5, 7.5, 2)
            poly([pt(14.8, 16.8), pt(16.3, 18.3), pt(19, 15)], wobble: 0.2)
            poly([pt(5.3, 7.3), pt(6.8, 8.8), pt(9.5, 5.5)], wobble: 0.2)
        case .trash:
            line(pt(4.5, 6.5), pt(19.5, 6.5))
            poly([pt(9.5, 6.5), pt(10, 3.8), pt(14, 3.8), pt(14.5, 6.5)], wobble: 0.2)
            poly([pt(6, 6.5), pt(7.3, 20), pt(16.7, 20), pt(18, 6.5)], wobble: 0.4)
            line(pt(10, 10), pt(10.3, 16.5), wobble: 0.2)
            line(pt(14, 10), pt(13.7, 16.5), wobble: 0.2)
        case .check:
            poly([pt(4.5, 12.5), pt(9.8, 17.8), pt(19.5, 6)], wobble: 0.8)
        case .plus:
            line(pt(12, 4.5), pt(12.2, 19.5))
            line(pt(4.5, 12.2), pt(19.5, 11.8))
        case .chevronLeft:
            poly([pt(15, 4.5), pt(8, 12), pt(15, 19.5)], wobble: 0.5)
        case .chevronRight:
            poly([pt(9, 4.5), pt(16, 12), pt(9, 19.5)], wobble: 0.5)
        case .arrowOut:
            line(pt(6, 18), pt(18, 6))
            arrowHead(pt(18, 6), -45, 6)
        case .arrowIn:
            line(pt(18, 6), pt(6, 18))
            arrowHead(pt(6, 18), 135, 6)
        case .list:
            for y in [CGFloat(6.5), 12, 17.5] {
                circle(pt(5, y), 0.9, wobble: 0.05)
                line(pt(9, y), pt(19.5, y), wobble: 0.5)
            }
        case .grid:
            roundRect(3.5, 3.5, 7.5, 7.5, 2)
            roundRect(13, 3.5, 7.5, 7.5, 2)
            roundRect(3.5, 13, 7.5, 7.5, 2)
            roundRect(13, 13, 7.5, 7.5, 2)
        case .calendar:
            roundRect(3.5, 5.5, 17, 15, 2.5)
            line(pt(3.5, 10), pt(20.5, 10), wobble: 0.3)
            line(pt(8, 3.3), pt(8, 7.5), wobble: 0)
            line(pt(16, 3.3), pt(16, 7.5), wobble: 0)
            for p in [pt(8, 14), pt(12, 14), pt(16, 14), pt(8, 17.3), pt(12, 17.3)] { dot(p) }
        case .photo:
            roundRect(3, 5, 18, 14, 2.5)
            poly([pt(5, 17), pt(10, 11.5), pt(13.5, 15), pt(15.5, 13), pt(19, 17)], wobble: 0.3)
            circle(pt(16, 9.2), 1.6, wobble: 0.1)
        case .repeatCycle:
            let top = arc(pt(12, 12), 7, 195, 330, steps: 8)
            curve(top)
            arrowHead(top[top.count - 1], 330 + 90, 3.6)
            let bottom = arc(pt(12, 12), 7, 15, 150, steps: 8)
            curve(bottom)
            arrowHead(bottom[bottom.count - 1], 150 + 90, 3.6)
        case .paper:
            // 一张右上角折起的纸，上面几道横线
            poly([pt(5, 3.5), pt(14.5, 3.5), pt(19.5, 8.5), pt(19.5, 20.5), pt(5, 20.5)], closed: true, wobble: 0.3)
            poly([pt(14.5, 3.5), pt(14.5, 8.5), pt(19.5, 8.5)], wobble: 0.2)
            line(pt(8, 12), pt(16.5, 12), wobble: 0.3)
            line(pt(8, 15.5), pt(16.5, 15.5), wobble: 0.3)
        case .backspace:
            poly([pt(9, 5.5), pt(20.5, 5.5), pt(20.5, 18.5), pt(9, 18.5), pt(3.5, 12)], closed: true, wobble: 0.4)
            line(pt(12, 9.5), pt(17, 14.5), wobble: 0.2)
            line(pt(17, 9.5), pt(12, 14.5), wobble: 0.2)
        }
    }
}
