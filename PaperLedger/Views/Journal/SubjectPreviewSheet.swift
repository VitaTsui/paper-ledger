import SwiftUI

/// 裁剪框的计算（坐标都是 0...1，相对于抠出的主体图，左上原点）
/// 看图时的放大和平移：图按 zoom 以视图中心放大，再平移 pan。双指捏合以手指位置为中心放大，同时两指一起拖就是平移
struct PanZoom: Equatable {
    var zoom: CGFloat = 1
    var pan: CGSize = .zero
    /// 最多放大 20 倍：照片最长边 2048 像素，放满约 360 点宽的画布后再放 20 倍，一个像素约 3 点宽，抠边、擦缝能看清单个像素
    static let maxZoom: CGFloat = 20

    /// 原来摆在 box 的图，放大平移后在视图里的位置
    func apply(_ box: CGRect, in size: CGSize) -> CGRect {
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        return CGRect(x: c.x + (box.minX - c.x) * zoom + pan.width, y: c.y + (box.minY - c.y) * zoom + pan.height,
                      width: box.width * zoom, height: box.height * zoom)
    }

    /// 捏合中：从 start 开始，捏合倍数 m，手指从 a 移到 loc。手指下面那一点始终跟着手指。
    /// 只限制倍数（1...maxZoom），平移由调用方按自己的规则收（看成品：clamp；裁剪：cover）
    static func pinch(from start: PanZoom, magnification m: CGFloat, anchor a: CGPoint, location loc: CGPoint,
                      in size: CGSize) -> PanZoom {
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let z = min(max(start.zoom * m, 1), maxZoom)
        let k = z / start.zoom
        return PanZoom(zoom: z, pan: CGSize(width: loc.x - c.x - (a.x - c.x - start.pan.width) * k,
                                            height: loc.y - c.y - (a.y - c.y - start.pan.height) * k))
    }

    /// 平移不让图离开原来的范围（放大前图占的那块始终被图盖满）；不放大时回到原位
    mutating func clamp(box: CGRect, in size: CGSize) {
        let mx = box.width * (zoom - 1) / 2, my = box.height * (zoom - 1) / 2
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        // 图以视图中心放大：图中心相对视图中心的偏移也跟着放大
        let ox = (box.midX - c.x) * (zoom - 1), oy = (box.midY - c.y) * (zoom - 1)
        pan.width = min(max(pan.width, -mx - ox), mx - ox)
        pan.height = min(max(pan.height, -my - oy), my - oy)
    }

    /// 裁剪页：图始终盖满屏幕上的框 f（框里不会露出图外的空白）。
    /// 倍数不小于盖住框所需，平移不让图的边进到框里
    mutating func cover(_ f: CGRect, box base: CGRect, in size: CGSize) {
        guard base.width > 0, base.height > 0 else { return }
        zoom = max(min(zoom, Self.maxZoom), 1, f.width / base.width, f.height / base.height)
        let b = apply(base, in: size)
        if b.minX > f.minX { pan.width -= b.minX - f.minX } else if b.maxX < f.maxX { pan.width += f.maxX - b.maxX }
        if b.minY > f.minY { pan.height -= b.minY - f.minY } else if b.maxY < f.maxY { pan.height += f.maxY - b.maxY }
    }
}

enum CropMath {
    static let full = CGRect(x: 0, y: 0, width: 1, height: 1)
    /// 裁剪框最小边长，免得缩成一条线
    static let minSide: CGFloat = 0.1

    /// 框上能拖的地方：四个角、四条边
    enum Handle: CaseIterable { case topLeading, topTrailing, bottomLeading, bottomTrailing, top, bottom, leading, trailing }

    /// 拖某个角或某条边移动 d 之后的新框；不出 bounds（默认整张图）、宽高不小于 minSize
    static func apply(_ h: Handle, to r: CGRect, delta d: CGSize, bounds: CGRect = full,
                      minSize: CGSize = CGSize(width: minSide, height: minSide)) -> CGRect {
        var minX = r.minX, maxX = r.maxX, minY = r.minY, maxY = r.maxY
        switch h {
        case .topLeading, .bottomLeading, .leading: minX = min(max(bounds.minX, minX + d.width), maxX - minSize.width)
        case .topTrailing, .bottomTrailing, .trailing: maxX = max(min(bounds.maxX, maxX + d.width), minX + minSize.width)
        case .top, .bottom: break
        }
        switch h {
        case .topLeading, .topTrailing, .top: minY = min(max(bounds.minY, minY + d.height), maxY - minSize.height)
        case .bottomLeading, .bottomTrailing, .bottom: maxY = max(min(bounds.maxY, maxY + d.height), minY + minSize.height)
        case .leading, .trailing: break
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// 图上的框（0...1）→ 屏幕上的框（图摆在 box）
    static func screenRect(_ r: CGRect, in box: CGRect) -> CGRect {
        CGRect(x: box.minX + r.minX * box.width, y: box.minY + r.minY * box.height,
               width: r.width * box.width, height: r.height * box.height)
    }

    /// 屏幕上的框 → 图上的框（0...1）。框出了图的部分裁掉；太小就以中心撑到 minSide
    static func imageRect(_ f: CGRect, in box: CGRect) -> CGRect {
        guard box.width > 0, box.height > 0 else { return full }
        var r = CGRect(x: (f.minX - box.minX) / box.width, y: (f.minY - box.minY) / box.height,
                       width: f.width / box.width, height: f.height / box.height).intersection(full)
        if r.isNull { r = CGRect(x: 0.45, y: 0.45, width: minSide, height: minSide) }
        if r.width < minSide { r.origin.x = min(max(r.midX - minSide / 2, 0), 1 - minSide); r.size.width = minSide }
        if r.height < minSide { r.origin.y = min(max(r.midY - minSide / 2, 0), 1 - minSide); r.size.height = minSide }
        return r
    }

    /// 0...1 的框 → 图片像素框（取整，至少 1px）
    static func pixelRect(_ r: CGRect, width: Int, height: Int) -> CGRect {
        let w = CGFloat(width), h = CGFloat(height)
        let x = (r.minX * w).rounded(), y = (r.minY * h).rounded()
        return CGRect(x: x, y: y, width: max(1, (r.maxX * w).rounded() - x), height: max(1, (r.maxY * h).rounded() - y))
    }

    static func isFull(_ r: CGRect) -> Bool {
        abs(r.minX) < 0.001 && abs(r.minY) < 0.001 && abs(r.maxX - 1) < 0.001 && abs(r.maxY - 1) < 0.001
    }
}

/// 选主体后的大图：看成品（双指放大）、裁剪主体
struct SubjectPreviewSheet: View {
    /// 抠出的主体 / 整张照片（未裁剪、未加白边）
    let art: CGImage
    let border: CutoutBorder
    /// 原图贴纸的圆角：成品按裁剪框裁好再切圆角，和贴上去的一样
    let corner: StickerCorner
    @Binding var crop: CGRect
    @Environment(\.dismiss) private var dismiss

    enum Mode: String, CaseIterable { case result, crop }
    @State private var mode: Mode = .result
    @State private var draft: CGRect = CropMath.full
    /// 裁好的图 + 剪影。只在看成品时按当前裁剪框算一次：拖裁剪框时每帧重画整张贴纸（实测约 140ms 一次）会卡
    @State private var live: UserStickerCache.Live?
    /// 看成品时的放大和平移：双指捏合放大，放大后单指拖着看
    @State private var view = PanZoom()
    @State private var gestureStart: PanZoom?
    @State private var touchStart: CGPoint = .zero
    /// 裁剪页显示的原图只建一次；每次重绘新建 UIImage 会让 SwiftUI 当成新图重新上传
    private let artImage: UIImage

    init(art: CGImage, border: CutoutBorder, corner: StickerCorner = .none, crop: Binding<CGRect>) {
        self.art = art
        self.border = border
        self.corner = corner
        self._crop = crop
        self.artImage = UIImage(cgImage: art)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                PaperSegmented(selection: $mode, title: { $0 == .result ? "成品" : "裁剪" }, fontSize: 14)
                    .frame(maxWidth: 240)
                Group {
                    switch mode {
                    case .result: resultView
                    case .crop: CutoutCropEditor(art: artImage, rect: $draft)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(PaperView(kind: .dot))
                .clipShape(RoundedRectangle(cornerRadius: 12))

                Text(mode == .result ? "双指放大，放大后拖动看别处，双击还原；白边和贴在页面上一样粗" : "拖框的四边、四角调整范围；拖动图片、双指缩放，框不动")
                    .font(Theme.hand(13)).foregroundStyle(Theme.inkSoft)
                    .multilineTextAlignment(.center)
                if mode == .crop {
                    Button("还原") { withAnimation(.snappy(duration: 0.2)) { draft = CropMath.full } }
                        .font(Theme.hand(15))
                        .disabled(CropMath.isFull(draft))
                }
            }
            .padding()
            .background(Theme.desk.ignoresSafeArea())
            .navigationTitle("预览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { crop = draft; dismiss() }
                }
            }
            .onChange(of: mode) { _, m in if m == .result { render() } }
            .onAppear { draft = crop; render() }
        }
        .tint(Theme.accent)
    }

    private var resultView: some View {
        GeometryReader { geo in
            let box = CGRect(origin: .zero, size: geo.size)
            Group {
                if let live {
                    // 白边现画：按 1/缩放 画，放大看时屏幕上的白边粗细不变
                    LiveDiecutFit(live: live, border: border.points, scale: view.zoom, padding: 20)
                        .scaleEffect(view.zoom)
                        .offset(view.pan)
                } else {
                    ProgressView()
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .contentShape(Rectangle())
            // 单指（放大后拖着看别处）、双指缩放、双击还原：一个系统手势里处理，捏合不会被单指拖动抢走
            .gesture(PanPinchTouch { e in
                switch e {
                case .oneBegan(let p):
                    gestureStart = view; touchStart = p
                case .oneMoved(let p):
                    guard let s = gestureStart, s.zoom > 1.01 else { return }
                    var n = s
                    n.pan = CGSize(width: s.pan.width + p.x - touchStart.x, height: s.pan.height + p.y - touchStart.y)
                    n.clamp(box: box, in: geo.size)
                    view = n
                case .twoBegan:
                    gestureStart = view
                case .twoChanged(let m, let a, let loc):
                    guard let s = gestureStart else { return }
                    var n = PanZoom.pinch(from: s, magnification: m, anchor: a, location: loc, in: geo.size)
                    n.clamp(box: box, in: geo.size)
                    view = n
                case .ended:
                    gestureStart = nil
                case .doubleTap:
                    withAnimation(.snappy(duration: 0.2)) { view = PanZoom() }
                }
            })
            .accessibilityElement()
            .accessibilityIdentifier("subjectPreview.result")
            .accessibilityValue(String("\(Int((view.zoom * 100).rounded()))% \(Int(view.pan.width)),\(Int(view.pan.height))"))
        }
    }

    private func render() {
        live = UserStickerCache.Live(cgImage: StickerBaker.rounded(StickerBaker.crop(art, draft), corner))
    }
}

/// 裁剪编辑：两层。下面是图片，单指拖动、双指缩放移动；上面是框，固定在屏幕上，只能拖四边四角改大小。
/// 图片动的时候框不动，框住的那块图跟着变（和系统相册的裁剪一样）。图始终盖满框
struct CutoutCropEditor: View {
    let art: UIImage
    /// 框住的那块图（0...1，相对整张图）。屏幕上的框 = 它在当前图片位置上的样子
    @Binding var rect: CGRect
    private enum Drag {
        /// 拖边角：开始时的框、哪个边角
        case resize(CGRect, CropMath.Handle)
        /// 拖图片：开始时图片的位置、框在屏幕上的位置
        case pan(PanZoom, CGRect)
    }
    @State private var drag: Drag?
    @State private var view = PanZoom()
    /// 双指开始时图片的位置、框在屏幕上的位置
    @State private var pinchStart: (view: PanZoom, frame: CGRect)?
    /// 编辑中的框由这里自己存：和图片位置在同一次刷新里变，框才不会抖。
    /// 若框读外面传进来的 rect，图片位置先刷新、外面的 rect 下一次才到，中间那一帧框会错开几个点（实测 2～4pt）
    @State private var local: CGRect?
    /// 单指按下的位置
    @State private var touchStart: CGPoint = .zero
    /// 角上的手柄：按在这个距离以内就拖角（手指比圆点大，范围放宽）
    private let handleSize: CGFloat = 40
    /// 边：按在边线这个距离以内就拖边
    private let edgeReach: CGFloat = 22
    /// 屏幕上框的最小边长
    private let minFrame: CGFloat = 44

    var body: some View {
        GeometryReader { geo in
            let base = fitted(in: geo.size)
            let box = view.apply(base, in: geo.size)
            let current = local ?? rect
            let r = CropMath.screenRect(current, in: box)
            ZStack(alignment: .topLeading) {
                // 用 position 摆：放大后图比编辑区大，若按 frame 撑开 ZStack，整个坐标系会被居中挪走，
                // 压暗层、框和手指位置就对不上了。position 只占编辑区那么大
                Image(uiImage: art).resizable()
                    .frame(width: box.width, height: box.height)
                    .position(x: box.midX, y: box.midY)
                // 框外压暗（奇偶填充挖出框内）
                Path { p in p.addRect(CGRect(origin: .zero, size: geo.size)); p.addRect(r) }
                    .fill(Color.black.opacity(0.4), style: FillStyle(eoFill: true))
                    .allowsHitTesting(false)
                Rectangle().stroke(.white, lineWidth: 2)
                    .frame(width: r.width, height: r.height)
                    .position(x: r.midX, y: r.midY)
                    .shadow(color: .black.opacity(0.3), radius: 2)
                    .allowsHitTesting(false)
                ForEach([CropMath.Handle.topLeading, .topTrailing, .bottomLeading, .bottomTrailing], id: \.self) { h in
                    Circle().fill(.white)
                        .overlay(Circle().stroke(Theme.accent, lineWidth: 2))
                        .frame(width: 18, height: 18)
                        .position(point(h, of: r))
                        .allowsHitTesting(false)
                }
                // 四边中间的小横条：提示边也能拖
                ForEach([CropMath.Handle.top, .bottom, .leading, .trailing], id: \.self) { h in
                    let vertical = h == .leading || h == .trailing
                    Capsule().fill(.white)
                        .overlay(Capsule().stroke(Theme.accent, lineWidth: 1.5))
                        .frame(width: vertical ? 6 : 26, height: vertical ? 26 : 6)
                        .position(point(h, of: r))
                        .allowsHitTesting(false)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .contentShape(Rectangle())
            // 单指、双指、双击都在一个系统手势里：分开挂时单指拖动一按下就开始了，第二根手指落下系统不让捏合再开始
            .gesture(PanPinchTouch { e in
                switch e {
                case .oneBegan(let p):
                    touchStart = p
                    if let h = handle(at: p, frame: r) { drag = .resize(current, h) } else { drag = .pan(view, r) }
                case .oneMoved(let p):
                    let t = CGSize(width: p.x - touchStart.x, height: p.y - touchStart.y)
                    switch drag {
                    case .resize(let s, let h):
                        guard box.width > 0, box.height > 0 else { return }
                        let d = CGSize(width: t.width / box.width, height: t.height / box.height)
                        // 框不出图，也不出编辑区（放大时图比编辑区大）
                        let visible = CropMath.imageRect(CGRect(origin: .zero, size: geo.size).insetBy(dx: 4, dy: 4), in: box)
                        set(CropMath.apply(h, to: s, delta: d, bounds: visible,
                                           minSize: CGSize(width: min(minFrame / box.width, s.width),
                                                           height: min(minFrame / box.height, s.height))))
                    case .pan(let s, let f):
                        var n = s
                        n.pan = CGSize(width: s.pan.width + t.width, height: s.pan.height + t.height)
                        moveImage(to: n, frame: f, base: base, size: geo.size)
                    case nil: break
                    }
                case .twoBegan:
                    // 第二根手指落下前第一根已经拖了一点：放回去
                    switch drag {
                    case .resize(let s, _): set(s)
                    case .pan(let s, let f): moveImage(to: s, frame: f, base: base, size: geo.size)
                    case nil: break
                    }
                    drag = nil
                    pinchStart = (view, CropMath.screenRect(local ?? rect, in: view.apply(base, in: geo.size)))
                case .twoChanged(let m, let a, let loc):
                    guard let p = pinchStart else { return }
                    moveImage(to: PanZoom.pinch(from: p.view, magnification: m, anchor: a, location: loc, in: geo.size),
                              frame: p.frame, base: base, size: geo.size)
                case .ended:
                    drag = nil; pinchStart = nil
                case .doubleTap:
                    // 图片回到原始大小，框住的范围不变（框跟着缩回去）
                    withAnimation(.snappy(duration: 0.2)) { view = PanZoom() }
                }
            })
            // 外面改了框（「还原」按钮）：接过来，图片也放回原位，免得整张框在放大的图上撑出屏幕
            .onChange(of: rect) { _, new in
                if new != local {
                    withAnimation(.snappy(duration: 0.2)) { local = new; view = PanZoom() }
                }
            }
            // 倍数只在捏合时显示：一直挂在角上会盖住框的右上角手柄
            .overlay(alignment: .top) {
                if pinchStart != nil {
                    Text("\(Int((view.zoom * 100).rounded()))%  双击还原")
                        .font(Theme.hand(12)).foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(.black.opacity(0.45), in: Capsule())
                        .padding(8)
                        .allowsHitTesting(false)
                }
            }
            .accessibilityElement()
            .accessibilityIdentifier("subjectPreview.crop")
            // 图片在编辑区里的位置「x,y,w,h」：照片横竖不一，测试按它找角上的手柄
            .accessibilityValue(String("\(Int(box.minX)),\(Int(box.minY)),\(Int(box.width)),\(Int(box.height))"))
            .accessibilityLabel(String("框 \(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))"))
        }
    }

    private func set(_ r: CGRect) {
        local = r
        rect = r
    }

    /// 图片挪到 n（收到盖满框 f 为止），框在屏幕上不动：框住的那块图重新算
    private func moveImage(to n: PanZoom, frame f: CGRect, base: CGRect, size: CGSize) {
        var n = n
        n.cover(f, box: base, in: size)
        view = n
        set(CropMath.imageRect(f, in: n.apply(base, in: size)))
    }

    private func fitted(in size: CGSize) -> CGRect {
        let pad: CGFloat = 20
        let avail = CGSize(width: max(1, size.width - pad * 2), height: max(1, size.height - pad * 2))
        let k = min(avail.width / max(art.size.width, 1), avail.height / max(art.size.height, 1))
        let w = art.size.width * k, h = art.size.height * k
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }

    private func point(_ h: CropMath.Handle, of r: CGRect) -> CGPoint {
        switch h {
        case .topLeading: return CGPoint(x: r.minX, y: r.minY)
        case .topTrailing: return CGPoint(x: r.maxX, y: r.minY)
        case .bottomLeading: return CGPoint(x: r.minX, y: r.maxY)
        case .bottomTrailing: return CGPoint(x: r.maxX, y: r.maxY)
        case .top: return CGPoint(x: r.midX, y: r.minY)
        case .bottom: return CGPoint(x: r.midX, y: r.maxY)
        case .leading: return CGPoint(x: r.minX, y: r.midY)
        case .trailing: return CGPoint(x: r.maxX, y: r.midY)
        }
    }

    /// 按在角附近就拖角，按在边线附近就拖边，别处拖的是图片（nil）
    private func handle(at p: CGPoint, frame r: CGRect) -> CropMath.Handle? {
        let corners: [CropMath.Handle] = [.topLeading, .topTrailing, .bottomLeading, .bottomTrailing]
        if let c = corners.min(by: { dist($0, r, p) < dist($1, r, p) }), dist(c, r, p) <= handleSize { return c }
        let inX = p.x > r.minX - edgeReach && p.x < r.maxX + edgeReach
        let inY = p.y > r.minY - edgeReach && p.y < r.maxY + edgeReach
        let edges: [(CropMath.Handle, CGFloat, Bool)] = [
            (.top, abs(p.y - r.minY), inX), (.bottom, abs(p.y - r.maxY), inX),
            (.leading, abs(p.x - r.minX), inY), (.trailing, abs(p.x - r.maxX), inY)]
        return edges.filter { $0.2 && $0.1 <= edgeReach }.min { $0.1 < $1.1 }?.0
    }

    private func dist(_ h: CropMath.Handle, _ r: CGRect, _ p: CGPoint) -> CGFloat {
        let c = point(h, of: r)
        return hypot(c.x - p.x, c.y - p.y)
    }
}

/// 编辑区的全部触摸：单指拖、双指捏合平移、双击，在一个系统手势里按手指数分派。
/// 分成 SwiftUI 拖动 + 另一个双指手势时，第一根手指一按下拖动就开始了，第二根手指落下时系统不让双指手势再开始，
/// 只有两指几乎同时落下才捏得动。一个手势自己数手指就没有谁抢谁
struct PanPinchTouch: UIGestureRecognizerRepresentable {
    enum Event {
        /// 一根手指按下 / 移动（编辑区坐标）
        case oneBegan(CGPoint), oneMoved(CGPoint)
        /// 第二根手指落下；之后：倍数、开始时两指中点、当前两指中点
        case twoBegan, twoChanged(CGFloat, CGPoint, CGPoint)
        case ended, doubleTap
    }
    let handle: (Event) -> Void

    final class Recognizer: UIGestureRecognizer {
        fileprivate var active: [UITouch] = []
        fileprivate private(set) var scale: CGFloat = 1
        private var startDistance: CGFloat = 1
        /// 已经报出去的阶段：0 没开始，1 单指，2 双指，3 双指松开一根后等全部抬起（剩下那根不再拖，免得位置跳）
        fileprivate var phase = 0
        fileprivate var anchor: CGPoint = .zero
        /// 这次触摸是不是一下轻点（单指、几乎没动）
        private var tapStart: CGPoint?
        private var tapMoved = false
        private var lastTap: (time: TimeInterval, at: CGPoint)?
        fileprivate private(set) var isDoubleTap = false

        private func distance() -> CGFloat {
            let a = active[0].location(in: view), b = active[1].location(in: view)
            return max(hypot(a.x - b.x, a.y - b.y), 1)
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            active.append(contentsOf: touches)
            if active.count == 1, let t = active.first { tapStart = t.location(in: view); tapMoved = false } else { tapMoved = true }
            if active.count >= 2 { startDistance = distance(); scale = 1 }
            state = state == .possible ? .began : .changed
        }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            if active.count >= 2 { scale = distance() / startDistance }
            if let s = tapStart, let t = active.first, hypot(t.location(in: view).x - s.x, t.location(in: view).y - s.y) > 10 {
                tapMoved = true
            }
            state = .changed
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            active.removeAll { touches.contains($0) }
            guard active.isEmpty else { state = .changed; return }
            isDoubleTap = false
            if !tapMoved, let s = tapStart {
                if let l = lastTap, event.timestamp - l.time < 0.35, hypot(l.at.x - s.x, l.at.y - s.y) < 40 {
                    isDoubleTap = true; lastTap = nil
                } else {
                    lastTap = (event.timestamp, s)
                }
            } else {
                lastTap = nil
            }
            state = .ended
        }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
            active.removeAll { touches.contains($0) }
            if active.isEmpty { isDoubleTap = false; state = .cancelled } else { state = .changed }
        }
        override func reset() { active = []; scale = 1; phase = 0; tapStart = nil }
    }

    func makeUIGestureRecognizer(context: Context) -> Recognizer { Recognizer() }

    func handleUIGestureRecognizerAction(_ r: Recognizer, context: Context) {
        // 系统手势的位置 = 所有手指的中点
        let loc = context.converter.localLocation
        switch r.state {
        case .began, .changed:
            let n = min(r.active.count, 2)
            switch (r.phase, n) {
            case (0, 1):
                r.phase = 1; handle(.oneBegan(loc))
            case (1, 1):
                handle(.oneMoved(loc))
            case (0, 2), (1, 2):
                r.phase = 2; r.anchor = loc; handle(.twoBegan)
            case (2, 2):
                handle(.twoChanged(r.scale, r.anchor, loc))
            case (2, 1):
                r.phase = 3; handle(.ended)
            default:
                break
            }
        default:
            if r.phase == 1 || r.phase == 2 { handle(.ended) }
            if r.state == .ended, r.isDoubleTap { handle(.doubleTap) }
            r.phase = 0
        }
    }
}

