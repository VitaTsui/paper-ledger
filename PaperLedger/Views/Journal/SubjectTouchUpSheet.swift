import SwiftUI

/// 编辑主体：系统找的主体缺了一块、多带了背景，或者干脆没找到，在这里改。
/// 画布直接显示成品的样子：留下的部分清楚显示，擦掉的部分只剩淡淡的影子；按住「按住看原图」对照原来的照片。
/// 四个工具：魔术擦（点背景，一片同色的都擦掉）、擦除（手指涂哪擦哪）、恢复（手指涂哪补哪）、只留这块（点一块，其余去掉）。两根手指缩放、拖动
struct SubjectTouchUpSheet: View {
    let photo: CGImage
    /// 选中主体的遮罩（还没叠涂抹）
    let base: CGImage
    let onDone: ([BrushStroke]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var strokes: [BrushStroke]
    @State private var tool: Tool
    @State private var brush: BrushSize = .medium
    /// 贴边：按照片颜色把笔画收到物体上，默认开
    @State private var snap = true
    /// base 叠上所有笔画、还没修边的遮罩；每涂一笔只在它上面画新的那笔
    @State private var painted: CGImage?
    /// 修好边的遮罩，和按它抠出的图（原图大小、透明背景）
    @State private var mask: CGImage?
    @State private var lit: UIImage?
    /// 正在涂的这一笔（画布坐标）
    @State private var current: [CGPoint] = []
    @State private var drawing = false
    @State private var showOriginal = false
    @State private var notice: String?
    @State private var view = PanZoom()
    @State private var pinchStart: PanZoom?
    private let photoImage: UIImage

    enum Tool: CaseIterable, Hashable {
        case magic, erase, restore, keep
        var title: String {
            switch self {
            case .magic: "魔术擦"
            case .erase: "擦除"
            case .restore: "恢复"
            case .keep: "只留这块"
            }
        }
        var icon: String {
            switch self {
            case .magic: "wand.and.stars"
            case .erase: "eraser"
            case .restore: "paintbrush.pointed"
            case .keep: "hand.tap"
            }
        }
        var hint: String {
            switch self {
            case .magic: "点一下背景：和它颜色相近、连成一片的都擦掉"
            case .erase: "手指涂过的地方擦掉"
            case .restore: "手指涂过的地方补回来"
            case .keep: "点想要的那块，和它连着的留下，其余都去掉。几个粘在一起的，先用细笔「擦除」（关掉贴边）沿分界线画一道分开"
            }
        }
        /// 点一下的工具（不是涂的）
        var taps: Bool { self == .magic || self == .keep }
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

    init(photo: CGImage, base: CGImage, strokes: [BrushStroke], onDone: @escaping ([BrushStroke]) -> Void) {
        self.photo = photo
        self.base = base
        self.onDone = onDone
        photoImage = UIImage(cgImage: photo)
        _strokes = State(initialValue: strokes)
        // 系统一个主体都没找到（从空白开始）时先用「恢复」涂；有主体时多半是要去掉多余的背景
        _tool = State(initialValue: SubjectLifter.bounds(of: base) == nil && strokes.isEmpty ? .restore : .magic)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                canvas
                    .background(PaperView(kind: .dot))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(alignment: .topTrailing) { originalButton }
                    .overlay(alignment: .bottom) { noticeView }

                Text(hintText)
                    .font(Theme.hand(14)).foregroundStyle(Theme.inkSoft)
                    .multilineTextAlignment(.center)
                    .frame(minHeight: 40)

                toolBar

                // 只有涂的工具才有笔粗细、贴边
                HStack(spacing: 10) {
                    if !tool.taps {
                        PaperSegmented(selection: $brush, title: \.title, fontSize: 13)
                            .frame(width: 150)
                        snapButton
                    }
                }
                .frame(height: 36)

                HStack(spacing: 10) {
                    smallButton("从整张开始", icon: "photo") { startFromWhole() }
                        .accessibilityHint("把整张照片都选上，再用魔术擦、擦除去掉背景")
                    smallButton("撤销", icon: "arrow.uturn.backward") { undo() }
                        .disabled(strokes.isEmpty)
                    smallButton("重来", icon: "arrow.counterclockwise") { clear() }
                        .disabled(strokes.isEmpty)
                }
            }
            .padding()
            .background(Theme.desk.ignoresSafeArea())
            .navigationTitle("编辑主体")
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
        var t = tool.hint
if !tool.taps && snap { t += "（贴边：只" + (tool == .erase ? "擦" : "补") + "和周围颜色不同的部分）" }
        return t + "。两根手指缩放、拖动"
    }

    // MARK: 工具

    private var toolBar: some View {
        HStack(spacing: 6) {
            ForEach(Tool.allCases, id: \.self) { t in
                let on = tool == t
                Button { tool = t } label: {
                    VStack(spacing: 3) {
                        Image(systemName: t.icon).font(.system(size: 19, weight: .semibold))
                        Text(t.title).font(Theme.hand(13)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(on ? Theme.paper : Theme.ink)
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                    .background(on ? (t == .restore ? Theme.income : t == .erase ? Theme.expense : Theme.accent) : Theme.paper,
                                in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tool-\(t.title)")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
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

    /// 按住看原图，松手回到成品
    private var originalButton: some View {
        Text("按住看原图")
            .font(Theme.hand(13)).foregroundStyle(Theme.ink)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Theme.paper.opacity(0.92), in: Capsule())
            .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
            .padding(8)
            .onLongPressGesture(minimumDuration: 0.01, perform: {}, onPressingChanged: { showOriginal = $0 })
            .accessibilityIdentifier("showOriginal")
    }

    @ViewBuilder private var noticeView: some View {
        if let notice {
            Text(notice)
                .font(Theme.hand(13)).foregroundStyle(Theme.paper)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Theme.ink.opacity(0.85), in: Capsule())
                .padding(10)
                .transition(.opacity)
                .accessibilityIdentifier("touchUpNotice")
        }
    }

    // MARK: 画布：成品的样子

    private var canvas: some View {
        GeometryReader { geo in
            let size = geo.size
            let box = Self.fit(CGSize(width: photo.width, height: photo.height), in: size)
            let r = view.apply(box, in: size)
            ZStack(alignment: .topLeading) {
                if showOriginal {
                    placed(Image(uiImage: photoImage).resizable(), r)
                } else {
                    // 擦掉的部分：淡淡的影子，知道原来那里有什么；留下的部分：原样
                    placed(Image(uiImage: photoImage).resizable().opacity(0.15), r)
                    // 留下的部分带一圈阴影，像贴在纸上的贴纸：浅色照片里留下的和擦掉的影子也分得清
                    if let lit {
                        placed(Image(uiImage: lit).resizable()
                            .shadow(color: .black.opacity(0.45), radius: 1.5)
                            .shadow(color: .black.opacity(0.25), radius: 4, y: 1), r)
                    }
                    if !current.isEmpty, !tool.taps { strokePreview(r, size: size) }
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

    /// 正在涂的这一笔马上显示结果：恢复 = 露出原图，擦除 = 变回纸面上的影子。
    /// 不描轮廓：strokedPath 是每一小段各自的轮廓叠在一起，描边会把段与段之间的接缝线都画出来
    private func strokePreview(_ r: CGRect, size: CGSize) -> some View {
        let restore = tool == .restore
        return ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                if restore {
                    placed(Image(uiImage: photoImage).resizable(), r)
                } else {
                    PaperView(kind: .dot)
                    placed(Image(uiImage: photoImage).resizable().opacity(0.15), r)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .mask(StrokeShape(points: current, width: brush.points))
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
            guard drawing, !tool.taps else { return }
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
            if drawing, r.width > 0, r.height > 0 {
                let norm = { (p: CGPoint) in CGPoint(x: (p.x - r.minX) / r.width, y: (p.y - r.minY) / r.height) }
                if tool == .magic, let p = current.first, r.contains(p) {
                    magic(at: norm(p))
                } else if tool == .keep, let p = current.first, r.contains(p) {
                    keepPiece(at: norm(p))
                } else if !tool.taps, !current.isEmpty {
                    commit(BrushStroke(erase: tool == .erase, width: Double(brush.points / r.width),
                                       points: BrushStroke.smoothed(current).map(norm), snap: snap))
                }
            }
            drawing = false
            current = []
            pinchStart = nil
        case .doubleTap:
            break
        }
    }

    /// 魔术擦：点到的地方已经不在贴纸里时没东西可擦，说明怎么办，不加一步空操作
    private func magic(at p: CGPoint) {
        guard let mask, SubjectLifter.kept(mask, at: p) else {
            say("这里已经不在贴纸里了。想从整张照片开始擦，点「从整张开始」")
            return
        }
        commit(BrushStroke(erase: true, width: 0, points: [p], fill: true))
    }

    /// 只留这块：点在已经不在贴纸里的地方没有「这块」可留，说明一下，不加一步空操作
    private func keepPiece(at p: CGPoint) {
        guard let mask, SubjectLifter.kept(mask, at: p) else {
            say("这里不在贴纸里，点想留下的那块")
            return
        }
        commit(BrushStroke(erase: false, width: 0, points: [p], keep: true))
    }

    private func startFromWhole() {
        commit(.wholePhoto)
        tool = .magic
        say("整张都选上了，点背景把它擦掉")
    }

    private func say(_ s: String) {
        withAnimation { notice = s }
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            if notice == s { withAnimation { notice = nil } }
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
        mask = m
        lit = SubjectLifter.compose(photo, mask: m, cropped: false).map(UIImage.init(cgImage:))
    }

    private func smallButton(_ t: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(t, systemImage: icon)
                .font(Theme.hand(14)).foregroundStyle(Theme.ink)
                .padding(.horizontal, 12).padding(.vertical, 8)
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
        let points = BrushStroke.smoothed(points)
        guard let first = points.first else { return Path() }
        if points.count == 1 {
            return Path(ellipseIn: CGRect(x: first.x - width / 2, y: first.y - width / 2, width: width, height: width))
        }
        var p = Path()
        p.addLines(points)
        return p.strokedPath(StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
}
