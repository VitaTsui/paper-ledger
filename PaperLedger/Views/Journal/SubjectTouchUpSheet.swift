import SwiftUI

/// 涂抹修补：系统找的主体缺了一块、或者把旁边的东西也带上了，用手指修。
/// 已经要的部分亮着、其余压暗；一根手指涂（「补上」把涂到的地方加进贴纸，「擦掉」去掉），两根手指缩放、拖动照片
struct SubjectTouchUpSheet: View {
    let photo: CGImage
    /// 选中主体的遮罩（还没叠涂抹）
    let base: CGImage
    let onDone: ([BrushStroke]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var strokes: [BrushStroke]
    @State private var erase = false
    @State private var brush: BrushSize = .medium
    /// 贴边：按照片颜色把笔画收到物体上，默认开
    @State private var snap = true
    @State private var tool: Tool = .brush
    /// base 叠上所有笔画、还没修边的遮罩；每涂一笔只在它上面画新的那笔
    @State private var painted: CGImage?
    /// 正在涂的这一笔（画布坐标）
    @State private var current: [CGPoint] = []
    @State private var drawing = false
    /// base 叠上所有笔画后的遮罩，和按它抠出的图（原图大小、透明背景）
    @State private var lit: UIImage?
    @State private var view = PanZoom()
    @State private var pinchStart: PanZoom?
    private let photoImage: UIImage

    /// 涂抹：手指涂到哪改哪；点选同色：点一下，把点到的那一整块同色区域补上 / 去掉（比如字缝里的底色）
    enum Tool: CaseIterable, Hashable {
        case brush, pick
        var title: String { self == .brush ? "涂抹" : "点选同色" }
    }

    enum BrushSize: CaseIterable, Hashable {
        case small, medium, large
        var title: String {
            switch self {
            case .small: "细"
            case .medium: "中"
            case .large: "粗"
            }
        }
        /// 屏幕上的笔宽（点）；放大照片后涂得更细
        var points: CGFloat {
            switch self {
            case .small: 10
            case .medium: 22
            case .large: 40
            }
        }
    }

    /// magic：魔术擦——先整张选上（已经整张选过就不再加），工具直接是「点选同色 · 擦掉」，点背景把它擦掉，剩下的就是贴纸
    init(photo: CGImage, base: CGImage, strokes: [BrushStroke], magic: Bool = false, onDone: @escaping ([BrushStroke]) -> Void) {
        self.photo = photo
        self.base = base
        self.onDone = onDone
        photoImage = UIImage(cgImage: photo)
        _strokes = State(initialValue: magic && !strokes.contains(where: \.all) ? strokes + [.wholePhoto] : strokes)
        if magic {
            _tool = State(initialValue: .pick)
            _erase = State(initialValue: true)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                canvas
                    .background(PaperView(kind: .dot))
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                Text(hintText)
                    .font(Theme.hand(13)).foregroundStyle(Theme.inkSoft)
                    .multilineTextAlignment(.center)

                HStack(spacing: 10) {
                    PaperSegmented(selection: $erase, options: [.init(value: false, title: "补上"), .init(value: true, title: "擦掉")],
                                   color: { $0 ? Theme.expense : Theme.income }, fontSize: 14)
                    PaperSegmented(selection: $tool, title: \.title, fontSize: 14)
                }

                if tool == .brush {
                    HStack(spacing: 10) {
                        Text("笔粗细").font(Theme.hand(13)).foregroundStyle(Theme.inkSoft)
                        PaperSegmented(selection: $brush, title: \.title, fontSize: 13)
                            .frame(width: 150)
                        snapButton
                    }
                }

                HStack(spacing: 12) {
                    smallButton("整张选上", icon: "rectangle.dashed") { commit(.wholePhoto) }
                    smallButton("撤销", icon: "arrow.uturn.backward") { undo() }
                        .disabled(strokes.isEmpty)
                    smallButton("全部重来", icon: "arrow.counterclockwise") { clear() }
                        .disabled(strokes.isEmpty)
                }
            }
            .padding()
            .background(Theme.desk.ignoresSafeArea())
            .navigationTitle("涂抹修补")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { onDone(strokes); dismiss() }
                }
            }
            .task { rebuild() }
        }
        .tint(Theme.accent)
    }

    private var hintText: String {
        if tool == .pick {
            return erase
                ? "魔术擦：点背景，和点到的颜色相近、连成一片的都擦掉，剩下的就是贴纸（不够就先点「整张选上」）。被别的颜色隔开的地方不受影响；两根手指缩放、拖动照片"
                : "点一下：把点到的那一整块同色、连在一起的区域补上；被别的颜色隔开的地方不受影响。两根手指缩放、拖动照片"
        }
        return snap ? "「贴边」开着：涂的时候盖过物体边一点，会按颜色收到物体边上，被轮廓围住的地方一起补上；两根手指缩放、拖动照片"
                    : "一根手指涂：「补上」把涂到的地方加进贴纸，「擦掉」去掉，涂到哪算哪；两根手指缩放、拖动照片"
    }

    private var snapButton: some View {
        Button { snap.toggle() } label: {
            Label("贴边", systemImage: snap ? "checkmark.circle.fill" : "circle")
                .font(Theme.hand(14)).foregroundStyle(snap ? Theme.paper : Theme.ink)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(snap ? Theme.accent : Theme.paper, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("snapToggle")
        .accessibilityValue(snap ? "开" : "关")
    }

    private var canvas: some View {
        GeometryReader { geo in
            let size = geo.size
            let box = Self.fit(CGSize(width: photo.width, height: photo.height), in: size)
            let r = view.apply(box, in: size)
            ZStack(alignment: .topLeading) {
                placed(Image(uiImage: photoImage).resizable(), r)
                placed(Color.black.opacity(0.5), r)
                if let lit { placed(Image(uiImage: lit).resizable(), r) }
                // 正在涂的这一笔马上显示结果：补上 = 露出原图，擦掉 = 压暗
                if tool == .brush, !current.isEmpty {
                    ZStack(alignment: .topLeading) {
                        placed(Image(uiImage: photoImage).resizable(), r)
                        if erase { placed(Color.black.opacity(0.5), r) }
                    }
                    .frame(width: size.width, height: size.height, alignment: .topLeading)
                    .mask(StrokeShape(points: current, width: brush.points))
                    StrokeShape(points: current, width: brush.points)
                        .stroke(erase ? Theme.expense : Theme.income, lineWidth: 1.5)
                        .opacity(0.8)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
            .contentShape(Rectangle())
            .gesture(PanPinchTouch { handle($0, box: box, rect: r, size: size) })
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("touchUpCanvas")
            .accessibilityValue("\(strokes.count)笔")
        }
    }

    private func placed(_ v: some View, _ r: CGRect) -> some View {
        v.frame(width: r.width, height: r.height).position(x: r.midX, y: r.midY)
    }

    private func handle(_ e: PanPinchTouch.Event, box: CGRect, rect r: CGRect, size: CGSize) {
        switch e {
        case .oneBegan(let p):
            drawing = true
            current = [p]
        case .oneMoved(let p):
            guard drawing, tool == .brush else { return }
            if let last = current.last, hypot(p.x - last.x, p.y - last.y) < 1.5 { return }
            current.append(p)
        case .twoBegan:
            // 第二根手指落下：这一笔不算，改成缩放、拖动
            drawing = false
            current = []
            pinchStart = view
        case .twoChanged(let m, let a, let loc):
            guard let s = pinchStart else { return }
            var v = PanZoom.pinch(from: s, magnification: m, anchor: a, location: loc, in: size)
            v.clamp(box: box, in: size)
            view = v
        case .ended:
            if drawing, tool == .pick, let p = current.first, r.width > 0, r.height > 0, r.contains(p) {
                commit(BrushStroke(erase: erase, width: 0, points: [CGPoint(x: (p.x - r.minX) / r.width, y: (p.y - r.minY) / r.height)],
                                   fill: true))
            } else if drawing, tool == .brush, !current.isEmpty, r.width > 0, r.height > 0 {
                commit(BrushStroke(erase: erase, width: Double(brush.points / r.width),
                                   points: BrushStroke.smoothed(current).map { CGPoint(x: ($0.x - r.minX) / r.width, y: ($0.y - r.minY) / r.height) },
                                   snap: snap))
            }
            drawing = false
            current = []
            pinchStart = nil
        case .doubleTap:
            break
        }
    }

    private func commit(_ s: BrushStroke) {
        strokes.append(s)
        show(SubjectLifter.painted([s], onto: painted ?? base, photo: photo))
    }

    private func undo() {
        strokes.removeLast()
        rebuild()
    }

    private func clear() {
        strokes = []
        rebuild()
    }

    private func rebuild() {
        show(SubjectLifter.painted(strokes, onto: base, photo: photo))
    }

    /// 修边是看整片涂过的地方一起修的，所以每次都对全部笔画修一遍
    private func show(_ raw: CGImage) {
        painted = raw
        let m = SubjectLifter.finished(raw, strokes: strokes)
        lit = SubjectLifter.compose(photo, mask: m, cropped: false).map(UIImage.init(cgImage:))
    }

    private func smallButton(_ t: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(t, systemImage: icon)
                .font(Theme.hand(14)).foregroundStyle(Theme.ink)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Theme.paper, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    static func fit(_ s: CGSize, in size: CGSize) -> CGRect {
        let k = min(size.width / max(s.width, 1), size.height / max(s.height, 1))
        let w = s.width * k, h = s.height * k
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }
}

/// 涂抹的笔迹：圆头粗线；只有一个点时是个圆
private struct StrokeShape: Shape {
    let points: [CGPoint]
    let width: CGFloat

    func path(in rect: CGRect) -> Path {
        guard let first = points.first else { return Path() }
        let points = BrushStroke.smoothed(points)
        if points.count == 1 {
            return Path(ellipseIn: CGRect(x: first.x - width / 2, y: first.y - width / 2, width: width, height: width))
        }
        var p = Path()
        p.addLines(points)
        return p.strokedPath(StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
}
