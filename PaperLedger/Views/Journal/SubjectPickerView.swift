import SwiftUI
import SwiftData

/// 照片做贴纸的三种方式
enum PhotoStickerMode: String, CaseIterable {
    case subject   // 点选主体抠出来，加白边
    case photo     // 整张照片加白边（和主体同一种白边）
    case polaroid  // 整张照片放进拍立得相框，下边可以写字
    var title: String {
        switch self {
        case .subject: return "主体"
        case .photo: return "原图"
        case .polaroid: return "拍立得"
        }
    }
}

/// 选主体：照片上点哪个主体就选哪个（可多选），抠出来加白边做成贴纸；也可以整张加白边，或做成拍立得
struct SubjectPickerView: View {
    let photo: UIImage
    /// 编辑已有的贴纸：恢复当时的做法、选的主体、白边、裁剪和文字，保存时原地更新（所有贴了它的页面一起变）
    var editing: UserSticker? = nil
    /// 做纸张用：按钮换成「原图铺满 / 明信片 / 用主体」，结果交给 onPaper，不进「我的贴纸」
    var onPaper: ((PaperPhotoPick) -> Void)? = nil
    /// 改已有的照片纸：恢复明信片的字和对齐
    var paperEditing: PagePaper? = nil
    var onDone: (UserSticker) -> Void = { _ in }

    /// 编辑已有贴纸 / 照片纸时，当时的做法、白边、圆角、裁剪、文字在这里就恢复好：
    /// 放到 .task 里恢复的话，打开后头几帧显示的是默认的「主体」，之后才跳回原来的做法（还要先缩一遍照片，空档更长）
    init(photo: UIImage, editing: UserSticker? = nil, onPaper: ((PaperPhotoPick) -> Void)? = nil,
         paperEditing: PagePaper? = nil, onDone: @escaping (UserSticker) -> Void = { _ in }) {
        self.photo = photo
        self.editing = editing
        self.onPaper = onPaper
        self.paperEditing = paperEditing
        self.onDone = onDone
        // 不能抠主体的设备上一开始就是「原图」，选项条从第一帧起就不变
        if !SubjectLifter.isSupported { _mode = State(initialValue: .photo) }
        if let s = editing {
            let m: PhotoStickerMode = switch s.style {
            case .cutout: .subject
            case .photo: .photo
            case .polaroid: .polaroid
            }
            _mode = State(initialValue: m)
            if let b = CutoutBorder(rawValue: s.borderRaw) { _border = State(initialValue: b) }
            _corner = State(initialValue: StickerCorner(rawValue: s.cornerRaw) ?? .none)
            _region = State(initialValue: s.style == .cutout ? Self.rect(s.region) : CropMath.full)
            _caption = State(initialValue: s.caption)
            _captionAlign = State(initialValue: CaptionAlign(rawValue: s.captionAlign) ?? .center)
            _crop = State(initialValue: Self.rect(s.crop))
            _strokes = State(initialValue: s.style == .cutout ? s.strokes : [])
            _hollow = State(initialValue: s.style == .cutout && s.hollow)
        } else if let p = paperEditing {
            _caption = State(initialValue: p.caption)
            _captionAlign = State(initialValue: CaptionAlign(rawValue: p.captionAlign) ?? .center)
        }
    }
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var mode: PhotoStickerMode = .subject
    @State private var analysis: SubjectLifter.Analysis?
    @State private var error: String?
    @State private var selected = IndexSet()
    @State private var highlight: UIImage?
    @State private var working = true
    /// 白边宽度：每次新做默认「细」，不记上次的选择；编辑已有贴纸时用它自己的
    @State private var border: CutoutBorder = .thin
    /// 抠出的主体（未裁剪）
    @State private var subjectArt: CGImage?
    /// 整张照片（转正、最长边 1200），「原图」方式用
    @State private var photoArt: CGImage?
    /// 裁剪框（0...1，相对于主体 / 整张照片）；换了主体或做法就还原
    @State private var crop = CropMath.full
    /// 裁好的图和白色剪影，小图预览现画白边用（只在主体 / 裁剪变了时重算，不每帧算）
    @State private var live: UserStickerCache.Live?
    @State private var showPreview = false
    /// 拍立得 / 明信片下边写的字和对齐方式
    @State private var caption = ""
    @State private var captionAlign: CaptionAlign = .center
    /// 抠主体前框选的范围（0...1，相对于原照片）。东西很多的图（贴纸合集、表情包大图）系统找不出主体，
    /// 框出一小块（1～4 个）再找就能分开
    @State private var region = CropMath.full
    /// 抠主体用的照片：整张，或框选的那一块
    @State private var workPhoto: UIImage?
    @State private var showRegion = false
    /// 涂抹修补：系统找的主体缺了 / 多了，用手指补上、擦掉（坐标相对于 workPhoto）
    @State private var strokes: [BrushStroke] = []
    @State private var showTouchUp = false
    /// 去底色：去掉主体里和照片底色连着的同色部分（字缝、镂空）。纯色底的图找到主体时自动打开
    @State private var hollow = false
    /// 原图 / 拍立得：裁剪整张照片
    @State private var showPhotoCrop = false
    /// 这台设备根本不能抠主体（模拟器）：不给「主体」和框选
    @State private var liftUnsupported = !SubjectLifter.isSupported
    /// 原图 / 拍立得的圆角
    @State private var corner: StickerCorner = .none
    /// 拍立得做法时照片位置显示成品（相框、字、圆角跟着改）
    @State private var polaroidPreview: UIImage?
    /// 原图做法时照片位置显示成品（裁剪、圆角跟着改）
    @State private var photoPreview: UIImage?

    private var isPaper: Bool { onPaper != nil }
    /// 照片上能点选主体：做纸张时，或贴纸选了「主体」
    private var picksSubjects: Bool { isPaper || mode == .subject }
    /// 当前做法用的原图（未裁剪）
    private var sourceArt: CGImage? {
        if !isPaper, mode == .photo { return photoArt }
        return subjectArt
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                if !isPaper {
                    PaperSegmented(selection: $mode, options: modeOptions, fontSize: 14)
                        .frame(maxWidth: 300)
                }
                photoView
                toolRow

                Text(hint)
                    .font(Theme.hand(14))
                    .foregroundStyle(error != nil && picksSubjects && subjectArt == nil ? Theme.expense : Theme.inkSoft)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)

                if sourceArt != nil, isPaper || mode != .polaroid { borderRow }
                if isPaper || mode == .polaroid { captionRow }
                if !isPaper, mode == .photo || mode == .polaroid { cornerRow }

                if isPaper {
                    paperButtons
                } else {
                    Button { saveSticker() } label: {
                        pill(mode == .subject && selected.count > 1 ? "贴上（\(selected.count)）" : "贴上", filled: true)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSave)
                    .opacity(canSave ? 1 : 0.5)
                }
            }
            .padding()
            .background(Theme.desk.ignoresSafeArea())
            .navigationTitle(isPaper ? "照片做纸张" : editing == nil ? "做贴纸" : "编辑贴纸")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            }
            .sheet(isPresented: $showPreview) {
                if let src = sourceArt { SubjectPreviewSheet(art: src, border: border, corner: photoCorner, crop: $crop) }
            }
            .sheet(isPresented: $showRegion) {
                PhotoCropSheet(title: "框选范围", hint: "框出想要的那一块，只在框里找主体；一次框 1～4 个最准。拖框的四边、四角调大小，拖动、双指缩放图片",
                               photo: UIImage(cgImage: SubjectLifter.normalized(photo, maxSide: 1600)), rect: region) { r in
                    // 换了框选范围：在新的那块里重新找主体（原来的主体和裁剪都对不上了）
                    guard r != region else { return }
                    region = r
                    crop = CropMath.full
                    strokes = []          // 涂抹的位置是相对原来那块的，换了范围就对不上了
                    workPhoto = SubjectLifter.region(photo, regionArray)
                    Task { await analyze() }
                }
            }
            .sheet(isPresented: $showTouchUp) {
                if let analysis {
                    SubjectTouchUpSheet(photo: analysis.image,
                                        base: (try? SubjectLifter.mask(analysis, instances: selected, strokes: [], hollow: hollow)) ??
                                            SubjectLifter.blankMask(analysis.image.width, analysis.image.height),
                                        strokes: strokes) { s in
                        guard s != strokes else { return }
                        strokes = s
                        crop = CropMath.full   // 主体的外框变了，原来的裁剪框对不上了
                        select(selected)
                    }
                }
            }
            .sheet(isPresented: $showPhotoCrop) {
                if let photoArt {
                    PhotoCropSheet(title: "裁剪", hint: mode == .polaroid ? "框出放进拍立得的部分，框外的会被裁掉"
                                                                      : "拖框的四边、四角调整范围，拖动、双指缩放图片；框外的部分会被裁掉",
                                   photo: UIImage(cgImage: photoArt), rect: crop) { crop = $0 }
                }
            }
            .onChange(of: mode) { _, _ in crop = CropMath.full; refreshLive(); refreshPolaroid() }
            .onChange(of: crop) { _, _ in refreshLive(); refreshPolaroid() }
            .onChange(of: corner) { _, _ in refreshLive(); refreshPolaroid() }
            .onChange(of: caption) { _, _ in refreshPolaroid() }
            .onChange(of: captionAlign) { _, _ in refreshPolaroid() }
            .task {
                photoArt = SubjectLifter.normalized(photo, maxSide: 1200)
                workPhoto = SubjectLifter.region(photo, regionArray)
                refreshLive()
                refreshPolaroid()
                await analyze()
            }
        }
        .tint(Theme.accent)
    }

    /// 没找到主体时不给「主体」选项
    private var modeOptions: [PaperSegmented<PhotoStickerMode>.Option] {
        PhotoStickerMode.allCases
            .filter { $0 != .subject || !liftUnsupported }
            .map { .init(value: $0, title: $0.title) }
    }

    private var canSave: Bool {
        switch mode {
        case .subject: return subjectArt != nil
        case .photo, .polaroid: return true
        }
    }

    private var shownPhoto: UIImage {
        if picksSubjects { return workPhoto ?? photo }
        if mode == .polaroid, let polaroidPreview { return polaroidPreview }
        if mode == .photo, let photoPreview { return photoPreview }
        return photo
    }

    private var photoView: some View {
        ZStack {
            Image(uiImage: shownPhoto)
                .resizable()
                .scaledToFit()
                .overlay { if picksSubjects, analysis != nil { Color.black.opacity(0.45) } }
                .overlay { if picksSubjects, let highlight { Image(uiImage: highlight).resizable().scaledToFit() } }
                .overlay {
                    if picksSubjects {
                        GeometryReader { geo in
                            Color.clear
                                .contentShape(Rectangle())
                                .onTapGesture(coordinateSpace: .local) { loc in
                                    toggle(at: CGPoint(x: loc.x / geo.size.width, y: loc.y / geo.size.height))
                                }
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
            if working, picksSubjects { ProgressView().tint(.white).scaleEffect(1.4) }
        }
        .frame(maxHeight: .infinity)
    }

    /// 照片下方的小按钮：抠主体时「框选范围」，拍立得时「裁剪」。
    /// 放在照片外面一行：叠在照片上会挡住拍立得下边的字。
    /// 原图做法的裁剪在白边那一行的预览里（和白边一起看），这里不重复
    @ViewBuilder private var toolRow: some View {
        if picksSubjects, !liftUnsupported, !working {
            HStack(spacing: 10) {
                toolButton(CropMath.isFull(region) ? "框选范围" : "重新框选", icon: "crop", active: !CropMath.isFull(region)) { showRegion = true }
                if analysis != nil {
                    toolButton(strokes.isEmpty ? "涂抹修补" : "已修补", icon: "paintbrush.pointed", active: !strokes.isEmpty) {
                        showTouchUp = true
                    }
                    .accessibilityLabel("涂抹修补")
                    if !selected.isEmpty {
                        toolButton("去底色", icon: hollow ? "checkmark.circle.fill" : "circle", active: hollow) {
                            hollow.toggle()
                            crop = CropMath.full   // 主体的外框可能变了
                            select(selected)
                        }
                        .accessibilityLabel("去底色")
                        .accessibilityValue(hollow ? "开" : "关")
                    }
                }
            }
        } else if !isPaper, mode == .polaroid, photoArt != nil {
            toolButton(CropMath.isFull(crop) ? "裁剪" : "已裁剪", icon: "crop", active: !CropMath.isFull(crop)) { showPhotoCrop = true }
                .accessibilityLabel("裁剪照片")
        }
    }

    private func toolButton(_ title: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 13, weight: .semibold))
                Text(title)
            }
            .font(Theme.hand(14)).foregroundStyle(active ? Theme.accent : Theme.ink)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(Theme.paper, in: Capsule())
            .shadow(color: .black.opacity(0.15), radius: 3, y: 1)
        }
        .buttonStyle(.plain)
    }

    private var hint: String {
        if !isPaper {
            switch mode {
            case .photo: return "整张照片加白边做成贴纸；点右边的小图看大图、裁剪"
            case .polaroid: return "整张照片放进拍立得相框，下边可以写字"
            case .subject: break
            }
        }
        if let error {
            if liftUnsupported { return error + (isPaper ? "。可以用原图或明信片" : "。可以换成「原图」或「拍立得」") }
            // 找不到主体：多半是图里东西太多（几十个一样显眼的，系统分不出哪个是主体）
            if subjectArt != nil { return "已用涂抹修补涂出主体；点右边的小图看大图、裁剪" }
            return CropMath.isFull(region)
                ? "没找到明显的主体。图里东西很多时，点「框选范围」框出想要的一小块再找，或用「涂抹修补」自己涂出来"
                : "这块里也没找到主体，框小一点试试（一次框 1～4 个最准），或用「涂抹修补」自己涂出来"
        }
        if working { return "正在找照片里的主体…" }
        guard let analysis else { return "" }
        return selected.isEmpty && strokes.isEmpty
            ? "找到 \(analysis.instances.count) 个主体，点照片里想要的那个（可多选）"
            : "再点主体可以取消；字缝、镂空处带着底色就点「去底色」；缺了或多了一块，点「涂抹修补」补上、擦掉"
    }

    /// 白边宽度 + 成品小图（点开看大图、裁剪）
    private var borderRow: some View {
        HStack(alignment: .bottom, spacing: 12) {
            // 标题放在分段控件上方、用小号浅色字：放在同一行里看着像第一个选项
            VStack(alignment: .leading, spacing: 4) {
                Text("白边宽度").font(Theme.hand(12)).foregroundStyle(Theme.inkSoft)
                    .padding(.leading, 4)
                PaperSegmented(selection: $border, title: \.title, fontSize: 14)
            }
            Button { showPreview = true } label: {
                Group {
                    if let live {
                        LiveDiecutFit(live: live, border: border.points, scale: 1)
                    } else {
                        Color.clear
                    }
                }
                .frame(width: 72, height: 72)
                .background(PaperView(kind: .dot))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                        .padding(4).background(Theme.ink.opacity(0.55), in: Circle())
                        .padding(4)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("预览和裁剪")
        }
    }

    /// 原图 / 拍立得的圆角
    private var cornerRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("圆角").font(Theme.hand(12)).foregroundStyle(Theme.inkSoft)
                .padding(.leading, 4)
            PaperSegmented(selection: $corner, title: \.title, fontSize: 14)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cornerRow")
    }

    /// 拍立得 / 明信片下边的字 + 左中右对齐
    private var captionRow: some View {
        HStack(spacing: 8) {
            TextField(isPaper ? "明信片下边写点字（可不填）" : "拍立得下边写点字（可不填）", text: $caption)
                .font(Theme.hand(15))
                .multilineTextAlignment(captionAlign.textAlignment)
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(Theme.paper, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityIdentifier("polaroidCaption")
            HStack(spacing: 0) {
                ForEach(CaptionAlign.allCases, id: \.self) { a in
                    Button { captionAlign = a } label: {
                        Image(systemName: a.symbol)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(captionAlign == a ? .white : Theme.ink)
                            .frame(width: 34, height: 34)
                            .background(captionAlign == a ? Theme.accent : .clear, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(a.title)
                    .accessibilityAddTraits(captionAlign == a ? .isSelected : [])
                }
            }
            .padding(3)
            .background(Theme.paper, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    /// 做纸张：原图铺满 / 拍立得明信片 / 选中的主体
    private var paperButtons: some View {
        HStack(spacing: 10) {
            Button { finishPaper(.original) } label: { pill("原图铺满", filled: false) }
            Button { finishPaper(.postcard) } label: { pill("明信片", filled: analysis == nil) }
            if analysis != nil {
                Button { finishPaper(.subject) } label: {
                    pill(selected.count > 1 ? "用主体（\(selected.count)）" : "用主体", filled: true)
                }
                .disabled(subjectArt == nil)
                .opacity(subjectArt == nil ? 0.5 : 1)
            }
        }
        .buttonStyle(.plain)
    }

    private func finishPaper(_ mode: PaperPhotoMode) {
        // 改已有照片纸时直接沿用存着的原照片：再压一次 JPEG 会掉一点画质，来回换几次做法照片就越来越糊
        let source = paperEditing?.editableSource
            ?? UIImage(cgImage: SubjectLifter.normalized(photo, maxSide: 2048)).jpegData(compressionQuality: 0.85)
        let data: Data?
        switch mode {
        case .original:
            data = source
        case .postcard:
            data = StickerBaker.png(StickerBaker.polaroid(SubjectLifter.normalized(photo, maxSide: 1200),
                                                          caption: caption, align: captionAlign))
        case .subject:
            data = croppedArt().map { StickerBaker.png(StickerBaker.diecut($0, border: border)) }
        }
        guard let data else { return }
        let text = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        onPaper?(PaperPhotoPick(mode: mode, data: data, source: source, caption: text, captionAlign: captionAlign.rawValue))
        dismiss()
    }

    private func pill(_ title: String, filled: Bool) -> some View {
        Text(title)
            .font(Theme.handBold(15))
            .foregroundStyle(filled ? .white : Theme.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.7)   // 字多时缩小，不换行，三个按钮一样高
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(filled ? Theme.accent : Theme.paper, in: RoundedRectangle(cornerRadius: 12))
    }

    /// 编辑已有贴纸：恢复做法、白边、文字；主体和裁剪等抠图结果出来后再恢复（见 analyze）
    private static func rect(_ c: [Double]) -> CGRect {
        c.count == 4 ? CGRect(x: c[0], y: c[1], width: c[2], height: c[3]) : CropMath.full
    }

    private var regionArray: [Double] {
        CropMath.isFull(region) ? [] : [region.minX, region.minY, region.width, region.height].map(Double.init)
    }

    private func analyze() async {
        let photo = workPhoto ?? self.photo
        working = true
        error = nil
        analysis = nil
        selected = IndexSet()
        let keepStrokes = strokes
        highlight = nil
        subjectArt = nil
        let result: Result<SubjectLifter.Analysis, Error> = await Task.detached {
            Result { try SubjectLifter.analyze(photo) }
        }.value
        working = false
        switch result {
        case .success(let a):
            analysis = a
            strokes = keepStrokes
            // 新做的贴纸：底色是一整片纯色（logo、截图）就默认去底色；编辑时用上次的选择
            if editing?.style != .cutout {
                hollow = await Task.detached {
                    guard let m = try? SubjectLifter.mask(a, instances: a.instances, strokes: []) else { return false }
                    return MaskHollow.suggested(mask: m, photo: StrokeSnap.Photo(a.image))
                }.value
            }
            let before = IndexSet((editing?.subjects ?? []).filter { a.instances.contains($0) })
            if !before.isEmpty {
                select(before)                                   // 编辑：恢复上次选的主体和裁剪
                if editing?.style == .cutout { crop = Self.rect(editing?.crop ?? []) }
            } else if a.instances.count == 1 {
                select(a.instances)                              // 只有一个主体就直接选上
            } else if !strokes.isEmpty {
                select(IndexSet())                               // 只涂过、没选主体
            }
        case .failure(let e):
            error = e.localizedDescription
            // 设备不支持：默认换成原图。只是没找到主体：留在「主体」，让人框一块再找
            if case SubjectLifter.LiftError.unsupported = e {
                liftUnsupported = true
                if mode == .subject { mode = .photo }
            } else {
                // 没找到主体：给一张空白的，可以用涂抹自己涂出来
                analysis = await Task.detached { SubjectLifter.blank(photo) }.value
                strokes = keepStrokes
                if !strokes.isEmpty { select(IndexSet()) }
            }
        }
    }

    private func toggle(at point: CGPoint) {
        guard let analysis, let id = SubjectLifter.instance(at: point, in: analysis) else { return }
        var s = selected
        if s.contains(id) { s.remove(id) } else { s.insert(id) }
        crop = CropMath.full   // 主体变了，原来的裁剪框对不上了
        select(s)
    }

    /// 选中的主体（加上涂抹修补）在照片上亮起来，其余部分压暗
    private func select(_ s: IndexSet) {
        selected = s
        if let analysis, !s.isEmpty || !strokes.isEmpty,
           let mask = try? SubjectLifter.mask(analysis, instances: s, strokes: strokes, hollow: hollow),
           let full = SubjectLifter.compose(analysis.image, mask: mask, cropped: false),
           let box = SubjectLifter.bounds(of: mask) {
            highlight = UIImage(cgImage: full)
            subjectArt = full.cropping(to: box)
        } else {
            highlight = nil
            subjectArt = nil
        }
        refreshLive()
    }

    /// 当前做法的图，按裁剪框裁好（未加白边）；原图做法再切圆角
    private func croppedArt() -> CGImage? {
        sourceArt.map {
            let c = StickerBaker.crop($0, crop)
            return StickerBaker.rounded(c, photoCorner)
        }
    }

    private func refreshPolaroid() {
        guard !isPaper, mode == .polaroid, let photoArt else { polaroidPreview = nil; return }
        polaroidPreview = UIImage(cgImage: StickerBaker.polaroid(StickerBaker.crop(photoArt, crop), caption: caption,
                                                                 align: captionAlign, corner: corner))
    }

    /// 圆角只用在原图做法（主体是抠出来的形状、明信片是纸）
    private var photoCorner: StickerCorner { !isPaper && mode == .photo ? corner : .none }

    private func refreshLive() {
        let art = croppedArt()
        live = art.map(UserStickerCache.Live.init(cgImage:))
        // 原图做法：大图位置显示裁好、切好圆角的成品，改圆角、裁剪马上看得到
        photoPreview = !isPaper && mode == .photo ? art.map { UIImage(cgImage: $0) } : nil
    }

    private func saveSticker() {
        switch mode {
        case .subject, .photo:
            guard let art = croppedArt() else { return }
            save(StickerBaker.diecut(art, border: border), style: mode == .subject ? .cutout : .photo,
                 subjects: mode == .subject ? Array(selected) : [], art: art)
        case .polaroid:
            save(StickerBaker.polaroid(StickerBaker.crop(SubjectLifter.normalized(photo, maxSide: 1200), crop),
                                       caption: caption, align: captionAlign, corner: corner),
                 style: .polaroid, subjects: [], art: nil)
        }
    }

    /// image：成品图（带白边 / 相框，给列表缩略图等用）；art：不带白边的主体 / 照片，页面上现画白边
    private func save(_ image: CGImage, style: UserStickerStyle, subjects: [Int], art: CGImage?) {
        let png = StickerBaker.png(image)
        let sticker: UserSticker
        if let editing {
            UserStickerCache.invalidate(editing.uid)
            editing.png = png
            editing.styleRaw = style.rawValue
            sticker = editing
        } else {
            sticker = UserSticker(png: png, style: style)
            sticker.source = UIImage(cgImage: SubjectLifter.normalized(photo, maxSide: 2048)).jpegData(compressionQuality: 0.85)
            context.insert(sticker)
        }
        let bordered = style != .polaroid
        sticker.subjects = subjects
        sticker.strokes = style == .cutout ? strokes : []
        sticker.hollow = style == .cutout && hollow
        sticker.region = style == .cutout ? regionArray : []
        sticker.cornerRaw = style == .cutout || corner == .none ? "" : corner.rawValue
        sticker.art = art.map(StickerBaker.png)
        sticker.caption = bordered ? "" : caption.trimmingCharacters(in: .whitespacesAndNewlines)
        sticker.captionAlign = bordered ? CaptionAlign.center.rawValue : captionAlign.rawValue
        sticker.borderRaw = bordered ? border.rawValue : ""
        sticker.bakeVersion = bordered ? 0 : StickerBaker.polaroidVersion
        sticker.crop = !CropMath.isFull(crop)
            ? [crop.minX, crop.minY, crop.width, crop.height].map(Double.init) : []
        onDone(sticker)
        dismiss()
    }
}

/// 显示一张「我的贴纸」。
/// 抠图贴纸用不带白边的主体现画白边：scale 是外面套的缩放，白边按 1/scale 画，缩放后在屏幕上粗细不变
struct UserStickerImage: View {
    let uidString: String
    var size: CGFloat = 120
    var scale: CGFloat = 1
    @Query private var found: [UserSticker]

    init(uidString: String, size: CGFloat = 120, scale: CGFloat = 1) {
        self.uidString = uidString
        self.size = size
        self.scale = scale
        let uid = UUID(uuidString: uidString) ?? UUID()
        _found = Query(filter: #Predicate<UserSticker> { $0.uid == uid })
    }

    var body: some View {
        if let s = found.first, let live = UserStickerCache.live(for: s) {
            LiveDiecut(art: live.art, silhouette: live.silhouette,
                       border: (CutoutBorder(rawValue: s.borderRaw) ?? .none).points, scale: scale,
                       size: size * 0.9)   // 主体占九成，加上白边后和原来烤好的成品图差不多大
        } else if let s = found.first, let img = UserStickerCache.image(for: s) {
            // 拍立得（相框本来就该跟着缩放），或没有原照片、补不出主体的老抠图贴纸
            // 按图片自身长宽比显示（最长边 = size）。放进固定正方形的话，长方形图会在两侧留空，选中框边距就不一致
            let k = size / max(img.size.width, img.size.height, 1)
            Image(uiImage: img).resizable()
                .frame(width: img.size.width * k, height: img.size.height * k)
        } else {
            Color.clear.frame(width: size, height: size)
        }
    }
}

/// 主体 + 现画的白边和阴影。白边 = 白色剪影沿两圈、每圈 16 个方向错开叠出来；
/// 用 Image 叠而不是 Canvas：外面 scaleEffect 放大时 Image 按原图分辨率重绘，Canvas 会按原尺寸位图放大变糊
struct LiveDiecut: View {
    let art: UIImage
    let silhouette: UIImage
    /// 屏幕上的白边粗细（点）
    let border: CGFloat
    let scale: CGFloat
    /// 主体最长边
    let size: CGFloat

    private static let directions: [CGSize] = (0..<16).map {
        let t = Double($0) / 16 * 2 * .pi
        return CGSize(width: cos(t), height: sin(t))
    }

    var body: some View {
        let k = size / max(art.size.width, art.size.height, 1)
        let w = art.size.width * k, h = art.size.height * k
        let s = max(scale, 0.05)
        let b = border / s
        ZStack {
            ZStack {
                Image(uiImage: silhouette).resizable().frame(width: w, height: h)
                if b > 0 {
                    ForEach([b, b * 0.5], id: \.self) { r in
                        ForEach(0..<Self.directions.count, id: \.self) { i in
                            Image(uiImage: silhouette).resizable().frame(width: w, height: h)
                                .offset(x: Self.directions[i].width * r, y: Self.directions[i].height * r)
                        }
                    }
                }
            }
            .compositingGroup()
            .shadow(color: .black.opacity(0.28), radius: 4 / s, y: 2.5 / s)
            Image(uiImage: art).resizable().frame(width: w, height: h)
        }
        .frame(width: w + b * 2, height: h + b * 2)
    }
}

/// 放进给定大小的框里（主体 + 白边一起放下）
struct LiveDiecutFit: View {
    let live: UserStickerCache.Live
    /// 屏幕上的白边粗细（点）
    let border: CGFloat
    /// 外面套的缩放（大图预览双指放大时）
    var scale: CGFloat = 1
    var padding: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            let w = max(live.art.size.width, 1), h = max(live.art.size.height, 1)
            let b = border / max(scale, 0.05)
            let k = max(0.01, min((geo.size.width - 2 * (b + padding)) / w, (geo.size.height - 2 * (b + padding)) / h))
            LiveDiecut(art: live.art, silhouette: live.silhouette, border: border, scale: scale, size: max(w, h) * k)
                .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

/// 解码过的贴纸图缓存，避免每次重绘都解一遍 PNG
enum UserStickerCache {
    private static let cache = NSCache<NSUUID, UIImage>()
    private static let liveCache = NSCache<NSUUID, Live>()

    final class Live {
        let art: UIImage
        let silhouette: UIImage
        init(art: UIImage, silhouette: UIImage) { self.art = art; self.silhouette = silhouette }
        convenience init(cgImage: CGImage) {
            self.init(art: UIImage(cgImage: cgImage), silhouette: UIImage(cgImage: StickerBaker.silhouette(cgImage)))
        }
    }

    static func image(for s: UserSticker) -> UIImage? {
        if let hit = cache.object(forKey: s.uid as NSUUID) { return hit }
        guard let img = UIImage(data: s.png) else { return nil }
        cache.setObject(img, forKey: s.uid as NSUUID)
        return img
    }

    /// 抠图贴纸的主体和白色剪影；不是抠图贴纸或还没有 art 时为 nil
    static func live(for s: UserSticker) -> Live? {
        guard s.style != .polaroid, let data = s.art else { return nil }
        if let hit = liveCache.object(forKey: s.uid as NSUUID) { return hit }
        guard let art = UIImage(data: data)?.cgImage else { return nil }
        let live = Live(cgImage: art)
        liveCache.setObject(live, forKey: s.uid as NSUUID)
        return live
    }

    static func invalidate(_ uid: UUID) {
        cache.removeObject(forKey: uid as NSUUID)
        liveCache.removeObject(forKey: uid as NSUUID)
    }
}

/// 在整张照片上拖出一块：抠主体前框选范围、原图 / 拍立得裁剪共用
struct PhotoCropSheet: View {
    let title: String
    let hint: String
    let photo: UIImage
    let rect: CGRect
    let onDone: (CGRect) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft = CropMath.full

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                CutoutCropEditor(art: photo, rect: $draft)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(PaperView(kind: .dot))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                Text(hint)
                    .font(Theme.hand(13)).foregroundStyle(Theme.inkSoft)
                    .multilineTextAlignment(.center)
                Button("还原整张") { withAnimation(.snappy(duration: 0.2)) { draft = CropMath.full } }
                    .font(Theme.hand(15))
                    .disabled(CropMath.isFull(draft))
            }
            .padding()
            .background(Theme.desk.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { onDone(draft); dismiss() }
                }
            }
            .onAppear { draft = rect }
        }
        .tint(Theme.accent)
    }
}
