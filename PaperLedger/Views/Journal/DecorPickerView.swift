import SwiftUI
import SwiftData
import PhotosUI

enum DecorTab: String, CaseIterable, Identifiable {
    // 顺序和底栏一致：贴纸、印章、图片、（记一笔、文字）、胶带、纸张
    case sticker, stamp, image, tape, paper
    var id: String { rawValue }
    var title: String {
        switch self {
        case .sticker: return "贴纸"
        case .image: return "图片"
        case .stamp: return "印章"
        case .tape: return "胶带"
        case .paper: return "纸张"
        }
    }
}

/// 选中的装饰：贴到页面上的元素，或者换这一页的纸
enum DecorPick {
    case item(kind: ItemKind, content: String, style: String, variant: String)
    case paper(PaperKind, makeDefault: Bool)
    /// 用照片做这一页的纸（原图 / 主体 / 明信片）
    case paperPhoto(PaperPhotoPick)
}

struct DecorPickerView: View {
    let currentPaper: PaperKind
    /// 这一页的照片纸（有原照片时显示「换做法」）
    var photoPaper: PagePaper? = nil
    let onPick: (DecorPick) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var tab: DecorTab
    @State private var makeDefault = false
    /// 按住后再滑动时，列表跟着手指走，手指始终停在最初按下的那一项上，松手会被当成点了它。
    /// 所以记下「按下时刻」和「最近一次滚动时刻」：记录到了按下、且按下之后列表动过，这次就不算选中。
    /// 很快的点击可能来不及报告「按下」（pressedAt 为 nil），这种点击中间不可能夹着滑动，直接放行
    @State private var pressedAt: Date?
    @State private var lastScroll = Date.distantPast
    @Query(sort: \UserSticker.createdAt, order: .reverse) private var myStickers: [UserSticker]
    @Environment(\.modelContext) private var context
    @State private var photoItem: PhotosPickerItem?
    @State private var pickedPhoto: PickedPhoto?
    @State private var pendingRemove: UserSticker?
    @State private var pendingRemoveUses = 0
    @State private var longPressedSticker = false
    @State private var managing = false

    struct PickedPhoto: Identifiable {
        let id = UUID(); let image: UIImage; var forPaper = false
        /// 改这一页已有的照片纸
        var paper: PagePaper? = nil
    }
    @State private var paperPhotoItem: PhotosPickerItem?

    init(initialTab: DecorTab, currentPaper: PaperKind, photoPaper: PagePaper? = nil, onPick: @escaping (DecorPick) -> Void) {
        self.currentPaper = currentPaper
        self.photoPaper = photoPaper
        self.onPick = onPick
        _tab = State(initialValue: initialTab)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                PaperSegmented(selection: $tab, title: \.title, fontSize: 14)
                .padding(.horizontal)

                // 四页同一结构：顶部一排跳转标签 + 下面可滚动的分组内容，切换时内容起点不变
                switch tab {
                case .sticker: JumpList(onScroll: { lastScroll = .now }, sections: StickerLibrary.groups.map { ($0.title, $0.title) }) { stickers }
                case .image: imageTab
                case .stamp: JumpList(onScroll: { lastScroll = .now }, sections: [("合计", "合计")] + stampSections.map { ($0.1, $0.1) }) { stampGrid }
                case .tape: JumpList(onScroll: { lastScroll = .now }, sections: tapeSections.map { ($0.title, $0.title) }) { tapeGrid }
                case .paper: paperTab
                }
            }
            .padding(.top, 8)
            .background(Theme.paper.ignoresSafeArea())
            .navigationTitle("装饰")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
        }
        // 选图后的选主体页挂在整个面板上：挂在某一页上的话，从别的页（如纸张页）选图时它不在界面里，弹不出来
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                    pickedPhoto = PickedPhoto(image: img)
                }
                photoItem = nil
            }
        }
        .fullScreenCover(item: $pickedPhoto) { p in
            if p.forPaper {
                SubjectPickerView(photo: p.image, onPaper: { pick(.paperPhoto($0)) }, paperEditing: p.paper)
            } else {
                SubjectPickerView(photo: p.image) { sticker in
                    pick(.item(kind: .image, content: sticker.uid.uuidString, style: "", variant: ""))
                }
            }
        }
        .onChange(of: paperPhotoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                    pickedPhoto = PickedPhoto(image: img, forPaper: true)
                }
                paperPhotoItem = nil
            }
        }
        .presentationDetents([.medium]) // 选择面板固定半屏，内容在里面滚动
        // 内容区的手势默认是「先调整面板大小再滚动」，滚动时面板会被拉大；选择面板只滚动内容
        .presentationContentInteraction(.scrolls)
    }

    private func pick(_ p: DecorPick) {
        defer { pressedAt = nil } // 每次判断完清掉，旧的按下时刻不影响下一次
        if let pressedAt, lastScroll > pressedAt { return }
        onPick(p)
        dismiss()
    }

    // MARK: 图片：从相册抠主体 / 做拍立得，存进「我的贴纸」

    private var imageTab: some View {
        VStack(spacing: 8) {
            HStack {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    HStack(spacing: 5) {
                        DoodleIcon(.photo, size: 15)
                        Text("从相册选图片").font(Theme.hand(14))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .background(Theme.accent, in: Capsule())
                }
                Spacer()
                if !myStickers.isEmpty {
                    Button { withAnimation(.snappy) { managing.toggle() } } label: {
                        Text(managing ? "完成" : "管理").font(Theme.hand(14))
                            .foregroundStyle(managing ? .white : Theme.ink)
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(managing ? Theme.accent : Theme.desk, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
            .frame(height: 32)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    sectionTitle("我的贴纸 · \(myStickers.count)", id: "mine")
                    if myStickers.isEmpty {
                        Text("从相册选一张照片，点照片里的主体就能抠出来做成贴纸；抠过的都会存在这里，可以重复用")
                            .font(Theme.hand(13)).foregroundStyle(Theme.inkSoft)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 12) {
                        ForEach(myStickers) { st in
                            Button {
                                // 长按松手时按钮也会触发一次点击，这次不算选中
                                if longPressedSticker { longPressedSticker = false; return }
                                if !managing { pick(.item(kind: .image, content: st.uid.uuidString, style: "", variant: "")) }
                            } label: {
                                UserStickerImage(uidString: st.uid.uuidString, size: 72)
                                    .opacity(managing ? 0.85 : 1)
                            }
                            .buttonStyle(NoPressDimStyle { pressedAt = .now })
                            // 长按删除：弹纸质确认框（不用系统菜单，和 App 里其他删除确认一个样子）
                            .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                                guard !managing else { return }
                                longPressedSticker = true
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                requestRemove(st, confirmAlways: true)
                            })
                            .accessibilityAction(named: "删除") { requestRemove(st, confirmAlways: true) }
                            .accessibilityLabel(st.style == .polaroid ? "拍立得" : st.style == .photo ? "原图贴纸" : "抠图贴纸")
                            // 管理状态：右上角圆形删除钮
                            .overlay(alignment: .topTrailing) {
                                if managing {
                                    Button { requestRemove(st) } label: {
                                        DoodleIcon(.plus, size: 12, weight: 3)
                                            .rotationEffect(.degrees(45))
                                            .foregroundStyle(.white)
                                            .frame(width: 24, height: 24)
                                            .background(Theme.expense, in: Circle())
                                            .overlay(Circle().stroke(Theme.paper, lineWidth: 2))
                                            .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                                    }
                                    .buttonStyle(.plain)
                                    .offset(x: 4, y: -4)
                                    .transition(.scale.combined(with: .opacity))
                                    .accessibilityLabel("删除这张贴纸")
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom)
            }
        }
        .paperConfirm(Binding(get: { pendingRemove != nil }, set: { if !$0 { pendingRemove = nil } }),
                      title: "删除这张贴纸？",
                      message: pendingRemoveUses > 0
                          ? "它已经贴在 \(pendingRemoveUses) 个地方，删除后页面上的也会一起移除。"
                          : "还没有贴在页面上，删除后不能恢复。") {
            if let st = pendingRemove { remove(st) }
            pendingRemove = nil
        }
        .onChange(of: myStickers.isEmpty) { _, empty in if empty { managing = false } }
    }

    /// 「管理」里的 ×：没贴在任何页面上就直接删，贴过的先确认。长按删除总是先确认（长按容易误触）
    private func requestRemove(_ st: UserSticker, confirmAlways: Bool = false) {
        let n = uses(of: st)
        if n == 0 && !confirmAlways {
            withAnimation(.snappy) { remove(st) }
        } else {
            pendingRemoveUses = n
            pendingRemove = st
        }
    }

    private func uses(of st: UserSticker) -> Int {
        let kind = ItemKind.image.rawValue, uid = st.uid.uuidString
        return (try? context.fetchCount(FetchDescriptor<PageItem>(
            predicate: #Predicate { $0.kindRaw == kind && $0.content == uid }))) ?? 0
    }

    private func remove(_ st: UserSticker) {
        let kind = ItemKind.image.rawValue, uid = st.uid.uuidString
        let used = (try? context.fetch(FetchDescriptor<PageItem>(
            predicate: #Predicate { $0.kindRaw == kind && $0.content == uid }))) ?? []
        used.forEach(context.delete)
        context.delete(st)
    }

    // MARK: 各页内容（分组标题带 id，供顶部标签跳转）

    private func sectionTitle(_ text: String, id: String) -> some View {
        Text(text).font(Theme.handBold(15)).foregroundStyle(Theme.inkSoft).id(id)
    }

    private var stickers: some View {
        LazyVStack(alignment: .leading, spacing: 14) {
            ForEach(StickerLibrary.groups, id: \.title) { g in
                sectionTitle("\(g.title) · \(g.items.count)", id: g.title)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                    ForEach(g.items, id: \.slug) { item in
                        Button { pick(.item(kind: .sticker, content: item.slug, style: "", variant: "")) } label: {
                            StickerView(content: item.slug, size: 52)
                        }
                        .buttonStyle(NoPressDimStyle { pressedAt = .now })
                    }
                }
            }
        }
    }

    private let stampSections: [(StampStyle, String)] = [(.rect, "方章"), (.round, "圆章"), (.date, "日期章"), (.wax, "火漆"), (.yang, "阳刻"), (.yin, "阴刻")]

    private var stampGrid: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 当日合计：金额按这一页的账实时算，这里用示例数字预览
            sectionTitle("合计", id: "合计")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 16) {
                ForEach(TotalStyle.allCases) { s in
                    Button {
                        pick(.item(kind: .total, content: "", style: "", variant: s.rawValue))
                    } label: {
                        TotalFace(expense: 12800, income: 0, style: s).scaleEffect(0.8)
                            .frame(height: 70)
                    }
                    .buttonStyle(NoPressDimStyle { pressedAt = .now })
                    .accessibilityLabel("合计\(s.title)")
                }
            }
            ForEach(stampSections, id: \.0) { style, title in
                sectionTitle(title, id: title)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: style == .rect ? 3 : (style == .date ? 2 : 4)),
                          spacing: 16) {
                    ForEach(DecorPresets.stamps.filter { $0.style == style }, id: \.self) { stamp in
                        Button {
                            pick(.item(kind: .stamp, content: stamp.text, style: stamp.hex, variant: stamp.style.rawValue))
                        } label: {
                            StampView(text: stamp.text, colorHex: stamp.hex, style: stamp.style)
                                .scaleEffect(style == .round ? 0.85 : 1)
                                .rotationEffect(.degrees(-6))
                        }
                        .buttonStyle(NoPressDimStyle { pressedAt = .now })
                    }
                }
            }
        }
    }

    /// 胶带按花纹分组（预设里每种花纹 3 个颜色，顺序排好）
    private var tapeSections: [(title: String, tapes: [DecorPresets.Tape])] {
        var out: [(String, [DecorPresets.Tape])] = []
        for t in DecorPresets.tapes {
            if let i = out.firstIndex(where: { $0.0 == t.pattern.title }) { out[i].1.append(t) }
            else { out.append((t.pattern.title, [t])) }
        }
        return out.map { (title: $0.0, tapes: $0.1) }
    }

    private var tapeGrid: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(tapeSections, id: \.title) { section in
                sectionTitle(section.title, id: section.title)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: 2), spacing: 14) {
                    ForEach(section.tapes, id: \.self) { tape in
                        Button { pick(.item(kind: .tape, content: tape.pattern.rawValue, style: tape.hex, variant: "")) } label: {
                            WashiTape(colorHex: tape.hex, pattern: tape.pattern)
                                .frame(height: 30)
                        }
                        .buttonStyle(NoPressDimStyle { pressedAt = .now })
                    }
                }
            }
        }
    }

    private let paperSections: [(title: String, kinds: [PaperKind])] = [
        ("基础", [.dot, .grid, .lined, .blank, .graph]),
        ("彩色", [.sakura, .mint, .sky, .memo]),
        ("特别", [.kraft]),
    ]

    /// 纸张：和其他页同样的结构；「用照片做纸张」是第一组里的第一格（不单独占一行，内容起点和其他页一致）
    private var paperTab: some View {
        JumpList(onScroll: { lastScroll = .now }, sections: paperSections.map { ($0.title, $0.title) }) { paperGrid }
    }

    /// 这种纸是不是这一页正在用的底纸。原图铺满时照片把底纸整个盖住，不算（和页面上的纸张条一致）
    private func isCurrent(_ kind: PaperKind) -> Bool {
        kind == currentPaper && photoPaper?.photoMode != .original
    }

    private var paperGrid: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(paperSections, id: \.title) { section in
                sectionTitle(section.title, id: section.title)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3), spacing: 14) {
                    if section.title == paperSections.first?.title {
                        PhotosPicker(selection: $paperPhotoItem, matching: .images) {
                            VStack(spacing: 6) {
                                VStack(spacing: 6) {
                                    DoodleIcon(.photo, size: 26)
                                    Text("原图 · 主体 · 明信片").font(Theme.hand(11)).foregroundStyle(Theme.inkSoft)
                                }
                                .foregroundStyle(Theme.accent)
                                .frame(maxWidth: .infinity).frame(height: 120)
                                .background(Theme.desk.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10)
                                    .stroke(Theme.accent.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                                Text("用照片").font(Theme.hand(13)).foregroundStyle(Theme.ink)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("用照片做纸张")
                        // 这页已经是照片纸：用它的原照片换成原图铺满 / 明信片 / 主体，不用重新挑照片
                        if let p = photoPaper, let src = p.editableSource, let img = UIImage(data: src) {
                            Button { pickedPhoto = PickedPhoto(image: img, forPaper: true, paper: p) } label: {
                                VStack(spacing: 6) {
                                    FilledThumb(image: img, height: 120)
                                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.accent, lineWidth: 2.5))
                                        .overlay(alignment: .bottom) {
                                            Text(p.photoMode?.title ?? "").font(Theme.hand(11)).foregroundStyle(.white)
                                                .padding(.horizontal, 6).padding(.vertical, 2)
                                                .background(.black.opacity(0.45), in: Capsule())
                                                .padding(6)
                                        }
                                    Text("换做法").font(Theme.hand(13)).foregroundStyle(Theme.ink)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("照片纸换做法")
                        }
                    }
                    ForEach(section.kinds) { kind in
                        Button { pick(.paper(kind, makeDefault: makeDefault)) } label: {
                            VStack(spacing: 6) {
                                PaperView(kind: kind)
                                    .frame(height: 120)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10)
                                        .stroke(isCurrent(kind) ? Theme.accent : Theme.paperLine,
                                                lineWidth: isCurrent(kind) ? 2.5 : 1))
                                    .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
                                Text(kind.title).font(Theme.hand(13)).foregroundStyle(Theme.ink)
                            }
                        }
                        .buttonStyle(NoPressDimStyle { pressedAt = .now })
                        .accessibilityAddTraits(isCurrent(kind) ? .isSelected : [])
                    }
                }
            }
            Toggle(isOn: $makeDefault) {
                Text("以后的新页面也用这种纸").font(Theme.hand(15))
            }
            .tint(Theme.accent)
            .padding(.top, 4)
        }
    }
}

/// 顶部一排跳转标签 + 下面可滚动内容。所有页结构相同，切换时内容起点一致。
/// ScrollViewReader 只包住纵向内容：它里面如果还有横向的标签栏，scrollTo 会被标签栏接走，什么也不发生
private struct JumpList<Content: View>: View {
    let onScroll: () -> Void
    let sections: [(id: String, title: String)]
    @ViewBuilder let content: () -> Content
    @State private var current: String?
    /// 每次点标签都换一个 token，连续点同一个标签也会再跳一次
    @State private var jump: Jump?

    struct Jump: Equatable { let id: String; let token = UUID() }

    var body: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(sections, id: \.id) { s in
                        let isOn = s.id == (current ?? sections.first?.id)
                        Button {
                            current = s.id
                            jump = Jump(id: s.id)
                        } label: {
                            Text(s.title).font(Theme.hand(14))
                                .foregroundStyle(isOn ? .white : Theme.ink)
                                .padding(.horizontal, 12).padding(.vertical, 5)
                                .background(isOn ? Theme.accent : Theme.desk, in: Capsule())
                        }
                        .buttonStyle(NoPressDimStyle())
                    }
                }
                .padding(.horizontal)
            }
            .frame(height: 32)

            ScrollViewReader { proxy in
                ScrollView {
                    content()
                        .padding(.horizontal)
                        .padding(.bottom)
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .scrollView).minY } action: { _ in onScroll() }
                }
                .onChange(of: jump) { _, j in
                    guard let j else { return }
                    withAnimation { proxy.scrollTo(j.id, anchor: .top) }
                }
            }
        }
    }
}

/// 不做「按下变暗」：在滚动区域里，手指一碰到按钮就会先变暗、确认是滑动后才恢复，看起来像闪了一下。
/// 这些按钮点了就直接贴上并关闭面板，不需要按下反馈。onPress 在按下那一刻回调，用来判断按下后是否滚动过
struct NoPressDimStyle: ButtonStyle {
    var onPress: () -> Void = {}

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .onChange(of: configuration.isPressed) { _, pressed in if pressed { onPress() } }
    }
}

/// 新建 / 编辑手写便签
struct TextNoteSheet: View {
    let item: PageItem?
    struct Note {
        let text: String
        let color: String
        let frame: TextFrame
        let pen: PenKind
        let penWeight: Double
        let frameWeight: FrameWeight
        let outline: TextOutline
        let outlineHex: String
    }
    let onSave: (Note) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var color: String
    @State private var frame: TextFrame
    @State private var pen: PenKind
    @State private var penWeight: Double
    @State private var frameWeight: FrameWeight
    @State private var outline: TextOutline
    @State private var outlineHex: String
    /// 拖粗细滑块时的实时值：只有顶部预览和滑块旁的小样读它，拖动时整块面板不重画
    @State private var liveWeight: LiveValue
    @State private var detent: PresentationDetent = .large
    @FocusState private var focused: Bool

    /// 墨水：前 6 个是原来的（老便签的颜色都在里面），后面加的按色相排
    /// 描边色：白色最常用放第一个，后面是墨水色
    static var outlineInks: [String] { ["#FFFFFF", "#FFF1A8"] + inks }

    static let inks = ["#3A3631", "#C8553D", "#3D6FA8", "#4F8A5B", "#B5579B", "#D9785F",
                       "#7A746C", "#8E2C3A", "#E88FA8", "#E0A030", "#8B6B4A", "#8A9A3B",
                       "#2A9D8F", "#6FA8DC", "#2C3E66", "#8E7CC3"]

    init(item: PageItem?, onSave: @escaping (Note) -> Void) {
        self.item = item
        self.onSave = onSave
        _text = State(initialValue: item?.content ?? "")
        _color = State(initialValue: item?.styleHex ?? Self.inks[0])
        _frame = State(initialValue: TextFrame(rawValue: item?.variant ?? "") ?? .plain)
        _pen = State(initialValue: PenKind(rawValue: item?.penRaw ?? "") ?? .none)
        _penWeight = State(initialValue: item?.penWeight ?? 0.4)
        _frameWeight = State(initialValue: FrameWeight(rawValue: item?.frameWeight ?? 1) ?? .thin)
        _outline = State(initialValue: TextOutline(rawValue: item?.outlineWidth ?? 0) ?? .none)
        _outlineHex = State(initialValue: item?.outlineHex ?? "#FFFFFF")
        _liveWeight = State(initialValue: LiveValue(item?.penWeight ?? 0.4))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
            // 实时预览固定在顶上，不跟着下面滚走：往下翻着调墨水、笔触、样式时一直看得到贴上去的样子
            TextNotePreview(text: text, inkHex: color, frame: frame, pen: pen, weight: liveWeight,
                            frameWeight: frameWeight, outline: outline, outlineHex: outlineHex)
                .frame(height: 104)
                .background(PaperView(kind: .dot))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal).padding(.top, 8).padding(.bottom, 4)
            // 键盘弹出时下半屏被挡住：设置部分可滚动并收紧间距，墨水 / 笔触 / 样式都能在键盘上方看到
            ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                TextEditor(text: $text)
                    .font(Theme.hand(18))
                    .foregroundStyle(Theme.ink)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(height: 64)
                    .background(PaperView(kind: .dot))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .focused($focused)

                VStack(alignment: .leading, spacing: 8) {
                    Text("墨水").font(Theme.hand(15))
                    // 两排，每排 8 色
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 8), spacing: 10) {
                        ForEach(Self.inks, id: \.self) { hex in
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 28, height: 28)
                                .overlay(Circle().stroke(.white, lineWidth: color == hex ? 3 : 0))
                                .shadow(color: .black.opacity(color == hex ? 0.3 : 0), radius: 2)
                                .frame(width: 40, height: 40)
                                .contentShape(Circle())
                                .onTapGesture { color = hex }
                                .accessibilityElement()
                                .accessibilityLabel("墨水\(hex)")
                                .accessibilityAddTraits(color == hex ? [.isButton, .isSelected] : .isButton)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("笔触").font(Theme.hand(15))
                    // 笔种多，横向滑动选；每格用当前墨水和粗细预览
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(PenKind.allCases) { p in
                                let isOn = p == pen
                                Button { pen = p } label: {
                                    VStack(spacing: 4) {
                                        DecoratedText(text: "手账", inkHex: color, fontSize: 16, maxWidth: 60,
                                                      pen: p, penWeight: penWeight,
                                                      outlineWidth: outline.rawValue, outlineHex: outlineHex)
                                            .frame(width: 58, height: 34)
                                            .background(Theme.paper, in: RoundedRectangle(cornerRadius: 10))
                                            .overlay(RoundedRectangle(cornerRadius: 10)
                                                .stroke(isOn ? Theme.accent : Theme.paperLine, lineWidth: isOn ? 2.5 : 1))
                                        Text(p.title).font(Theme.hand(11)).foregroundStyle(Theme.ink)
                                    }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("笔触\(p.title)")
                                .accessibilityAddTraits(isOn ? .isSelected : [])
                            }
                        }
                        .padding(.vertical, 4).padding(.horizontal, 2)
                    }
                    if pen != .none {
                        PenWeightRow(weight: $penWeight, live: liveWeight, pen: pen, inkHex: color)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    // 字本身的描边：每个字外面包一圈（白色描边像贴纸字，放在深色照片纸上也看得清）
                    HStack(spacing: 10) {
                        Text("描边").font(Theme.hand(15))
                        PaperSegmented(selection: $outline,
                                       options: TextOutline.allCases.map { .init(value: $0, title: $0.title) },
                                       fontSize: 14)
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("outlineRow")
                    if outline != .none {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Self.outlineInks, id: \.self) { hex in
                                    Circle()
                                        .fill(Color(hex: hex))
                                        .overlay(Circle().stroke(Theme.paperLine, lineWidth: 1))
                                        .frame(width: 26, height: 26)
                                        .overlay(Circle().stroke(Theme.accent, lineWidth: outlineHex == hex ? 2.5 : 0).padding(-4))
                                        .frame(width: 38, height: 38)
                                        .contentShape(Circle())
                                        .onTapGesture { outlineHex = hex }
                                        .accessibilityElement()
                                        .accessibilityLabel("描边色\(hex)")
                                        .accessibilityAddTraits(outlineHex == hex ? [.isButton, .isSelected] : .isButton)
                                }
                            }
                            .padding(.horizontal, 2)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("样式").font(Theme.hand(15))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .center, spacing: 12) {
                            ForEach(TextFrame.allCases) { f in
                                let isOn = f == frame
                                Button { frame = f } label: {
                                    VStack(spacing: 6) {
                                        DecoratedText(text: "手账", inkHex: color, frame: f, fontSize: 13, maxWidth: 70,
                                                      pen: pen, penWeight: penWeight, frameWeight: frameWeight.rawValue,
                                                      outlineWidth: outline.rawValue, outlineHex: outlineHex)
                                            // 高度按最高的样式定：思考云 75、便利贴 73、线条云 72（13 号字「手账」实测），留出余量
                                            .frame(width: 88, height: 84)
                                            .clipped()
                                            .background(Theme.paper, in: RoundedRectangle(cornerRadius: 12))
                                            .overlay(RoundedRectangle(cornerRadius: 12)
                                                .stroke(isOn ? Theme.accent : Theme.paperLine, lineWidth: isOn ? 2.5 : 1))
                                        Text(f.title).font(Theme.hand(12)).foregroundStyle(Theme.ink)
                                    }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("样式\(f.title)")
                                .accessibilityAddTraits(isOn ? .isSelected : [])
                            }
                        }
                        .padding(.vertical, 6)
                        .padding(.horizontal, 2)
                    }
                    if frame.hasStroke {
                        HStack(spacing: 10) {
                            Text("边框").font(Theme.hand(13)).foregroundStyle(Theme.inkSoft)
                            PaperSegmented(selection: $frameWeight,
                                           options: FrameWeight.allCases.map { .init(value: $0, title: $0.title) },
                                           fontSize: 14)
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("frameWeightRow")
                    }
                }
            }
            .padding()
            }
            .scrollDismissesKeyboard(.interactively)
            }
            .background(Theme.desk.ignoresSafeArea())
            .navigationTitle(item == nil ? "写点什么" : "编辑便签")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("贴上") {
                        onSave(Note(text: text.trimmingCharacters(in: .whitespacesAndNewlines), color: color,
                                    frame: frame, pen: pen, penWeight: penWeight, frameWeight: frameWeight,
                                    outline: outline, outlineHex: outlineHex))
                        dismiss()
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear { focused = true }
            // 开始调墨水、笔触、描边、样式就收起键盘：键盘挡着时下面的设置只剩一小条，滑块这些够不着。
            // 要接着写字点一下输入框就回来
            .onChange(of: color) { _, _ in focused = false }
            .onChange(of: pen) { _, _ in focused = false }
            .onChange(of: outline) { _, _ in focused = false }
            .onChange(of: outlineHex) { _, _ in focused = false }
            .onChange(of: frame) { _, _ in focused = false }
            .onChange(of: frameWeight) { _, _ in focused = false }
        }
        // 默认全高：顶部有实时预览，不用再露出后面的页面；半高时收起键盘后设置只剩一小截，滑块在屏幕外
        .presentationDetents([.medium, .large], selection: $detent)
    }
}

/// 照片铺满一个格子（多出的裁掉）。格子的宽由外面定，照片不参与排版：
/// 直接给 scaledToFill 的图加 frame(maxWidth: .infinity) 时，宽图会按铺满后的宽度排版，撑出格子盖住旁边
struct FilledThumb: View {
    let image: UIImage
    let height: CGFloat
    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity).frame(height: height)
            .overlay { Image(uiImage: image).resizable().scaledToFill() }
            .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

/// 拖动中不停变化的值。只有读它的视图跟着重画（Observation 按视图追踪），持有它的面板不重画
@Observable final class LiveValue {
    var value: Double
    init(_ v: Double) { value = v }
}

/// 笔触粗细滑块。拖动时只写 live（顶部预览和旁边小样跟着变），松手才写回外面：
/// 外面的值一变，整个文字面板（笔触、样式两排共 30 个预览，每个都要重算加粗后的字形）都要重画，
/// 实测一次 52～65ms，跟手拖动时一秒只剩十几帧
struct PenWeightRow: View {
    @Binding var weight: Double
    let live: LiveValue
    let pen: PenKind
    let inkHex: String

    var body: some View {
        @Bindable var live = live
        HStack(spacing: 10) {
            Text("细").font(Theme.hand(13)).foregroundStyle(Theme.inkSoft)
            PaperSlider(value: $live.value, range: 0...1, accessibilityStep: 0.1, onRelease: { weight = live.value })
                .frame(height: 30)
                .accessibilityLabel("笔触粗细")
            Text("粗").font(Theme.hand(13)).foregroundStyle(Theme.inkSoft)
            DecoratedText(text: "手账", inkHex: inkHex, fontSize: 16, maxWidth: 60, pen: pen, penWeight: live.value)
                .frame(width: 50, height: 30)
                .accessibilityHidden(true)
        }
    }
}

/// 文字面板顶部的实时预览：和页面上同样的换行宽度，整体等比缩放到填满预览框
struct TextNotePreview: View {
    let text: String
    let inkHex: String
    let frame: TextFrame
    let pen: PenKind
    let weight: LiveValue
    let frameWeight: FrameWeight
    let outline: TextOutline
    let outlineHex: String
    @State private var size: CGSize = .zero

    var body: some View {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        GeometryReader { geo in
            // 按框的大小等比放大（最多 3 倍）或缩小：字、描边、样式框一起缩放，比例和贴在页面上一样。
            // 只缩不放的话「冬至」这种短字在宽框里只有页面上的 18 号字那么小
            let k = size == .zero ? 1 : min(3, (geo.size.width - 24) / size.width, (geo.size.height - 20) / size.height)
            ZStack {
                if t.isEmpty {
                    Text("在下面写字，这里是贴上去的样子").font(Theme.hand(14)).foregroundStyle(Theme.inkSoft)
                } else {
                    DecoratedText(text: t, inkHex: inkHex, frame: frame, pen: pen, penWeight: weight.value,
                                  frameWeight: frameWeight.rawValue, outlineWidth: outline.rawValue, outlineHex: outlineHex)
                        .fixedSize()
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                        .scaleEffect(max(k, 0.1))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("textPreview")
        .accessibilityLabel(t.isEmpty ? "预览" : t)
        .accessibilityValue("笔触\(pen.title) 样式\(frame.title) 描边\(outline.title)")
    }
}
