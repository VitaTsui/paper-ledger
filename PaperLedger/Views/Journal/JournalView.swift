import SwiftUI
import SwiftData
import PhotosUI

struct JournalView: View {
    @State private var day = Date.now.startOfDay

    var body: some View {
        // 翻页的滑动由 DayPageView 自己做（相邻三页连成一条），这里只换日期，不加动画
        DayPageView(day: day) { new in day = new.startOfDay }
            .sensoryFeedback(.selection, trigger: day)
    }
}

/// 装饰物 / 文字便签的弹窗
enum DecorSheet: Identifiable {
    case picker(DecorTab)
    case text(PageItem?)
    case totalStyle(PageItem)
    case cardStyle(PageItem)

    var id: String {
        switch self {
        case .picker(let tab): return "picker-\(tab.rawValue)"
        case .text(let item): return "text-\(item?.uid.uuidString ?? "new")"
        case .totalStyle(let item): return "total-\(item.uid.uuidString)"
        case .cardStyle(let item): return "card-\(item.uid.uuidString)"
        }
    }
}

/// 左右滑动换日期的判定（纸面和日期栏共用）
enum DaySwipe {
    /// 拖过 30% 页宽，或按松手速度推算能甩出 180pt 以上就翻：返回 +1（向左，下一天）/ -1（向右，前一天）/ nil（回原位）
    static func step(x: CGFloat, velocity: CGFloat, width: CGFloat) -> Int? {
        let projected = x + velocity * 0.25
        if abs(x) > width * 0.3 { return x < 0 ? 1 : -1 }
        if abs(projected) > 180, (projected < 0) == (x < 0) { return projected < 0 ? 1 : -1 }
        return nil
    }
}

/// 手账页外壳：日期栏、工具栏、弹窗。翻页时外壳不动，只有中间的纸面（PageCanvas）滑动
struct DayPageView: View {
    let day: Date
    let onChangeDay: (Date) -> Void

    @Environment(\.modelContext) private var context
    @Query private var entries: [LedgerEntry]
    @Query private var papers: [PagePaper]

    @State private var selected: PageItem?
    /// 多选模式：选中的元素（nil = 不在多选模式）。拖其中任意一个，整组一起移动
    @State private var group: Set<UUID>?
    /// 多选一起拖时的实时位移（松手后写进各元素位置再清零）
    @State private var groupDrag: CGSize = .zero
    /// 多选外框手柄拖动中的实时缩放 / 旋转（松手后写进各元素再清零）
    @State private var groupHandle = GroupTransform()
    /// 各元素内容（未缩放）的大小，算多选外框用
    @State private var itemSizes: [UUID: CGSize] = [:]
    /// 纸面大小（画布坐标 ↔ 0...1 位置换算）
    @State private var canvasSize: CGSize = .zero
    /// 多选外框的角度：开始多选 / 换组员时回到 0（竖直），整组转多少它跟着转多少
    @State private var groupAngle: Double = 0
    /// 多选提示条：进入多选 / 组员变化时显示一会儿，之后收起，免得一直压在纸面顶上挡住卡片
    @State private var showGroupHint = false
    @State private var showNewEntry = false
    @State private var editingEntry: LedgerEntry?
    @State private var decorSheet: DecorSheet?
    @State private var showCalendar = false
    @State private var showExport = false
    @State private var pendingDelete: PageItem?
    @State private var photos: [PhotosPickerItem] = []
    @State private var cutoutPhoto: CutoutPhoto?

    struct CutoutPhoto: Identifiable {
        let id = UUID()
        let image: UIImage
        var editing: UserSticker? = nil
        /// 选来做纸张的照片
        var forPaper = false
        /// 改这一页已有的照片纸（换做法）
        var paper: PagePaper? = nil
    }
    @State private var paperPhotoItem: PhotosPickerItem?
    @State private var showPaperStrip = false
    /// 翻页：手指拖动的位移，和松手后的动画位移
    @State private var dragX: CGFloat = 0
    @State private var settleX: CGFloat = 0
    @State private var pageStep: CGFloat = 400
    /// 双指缩放 / 旋转的实时值（作用于选中的元素）
    @GestureState private var pinch: CGFloat = 1
    @State private var showFlip = false
    @GestureState private var twist: Angle = .zero
    @State private var bottomBarHeight: CGFloat = 0
    @AppStorage(Period.startDayKey) private var startDay = 1
    @AppStorage(PaperKind.defaultKey) private var defaultPaperRaw = PaperKind.dot.rawValue
    @Environment(ImportCenter.self) private var importer

    init(day: Date, onChangeDay: @escaping (Date) -> Void) {
        self.day = day
        self.onChangeDay = onChangeDay
        let start = day
        let end = day.adding(days: 1)
        _entries = Query(filter: #Predicate<LedgerEntry> { $0.date >= start && $0.date < end },
                         sort: \LedgerEntry.date)
        _papers = Query(filter: #Predicate<PagePaper> { $0.day == start })
    }

    /// 这一页单独选过纸就用它，否则用默认纸
    private var paper: PaperKind {
        papers.first.flatMap { PaperKind(rawValue: $0.paperRaw) } ?? PaperKind(rawValue: defaultPaperRaw) ?? .dot
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            pageArea
                .padding(.horizontal, 12)
            bottomBar
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bottomBarHeight = $0 }
        }
        .background(Theme.desk.ignoresSafeArea())
        // 纸张栏展开时：点它以外的任何地方都收起
        .overlay {
            if showPaperStrip {
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .onTapGesture { closePaperStrip() }
            }
        }
        .overlay(alignment: .bottom) {
            if showPaperStrip {
                paperStrip
                    .padding(.horizontal, 12)
                    .padding(.bottom, bottomBarHeight + 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.25), value: showPaperStrip)
        .onChange(of: day) { _, _ in
            selected = nil
            group = nil
            showPaperStrip = false
        }
        .onChange(of: photos) { _, items in
            guard !items.isEmpty else { return }
            Task {
                var images: [UIImage] = []
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                        images.append(img)
                    }
                }
                photos = []
                importer.recognize(images: images)
            }
        }
        .onChange(of: paperPhotoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                    showPaperStrip = false
                    cutoutPhoto = CutoutPhoto(image: img, forPaper: true)
                }
                paperPhotoItem = nil
            }
        }
        .fullScreenCover(item: $cutoutPhoto) { p in
            if p.forPaper {
                SubjectPickerView(photo: p.image, onPaper: { setPhotoPaper($0) }, paperEditing: p.paper)
            } else {
                SubjectPickerView(photo: p.image, editing: p.editing) { sticker in
                    if p.editing == nil { addDecor(kind: .image, content: sticker.uid.uuidString, style: "") }
                }
            }
        }
        .sheet(isPresented: $showNewEntry) {
            EntryEditorView(entry: nil, defaultDate: day.isToday ? .now : day.addingTimeInterval(12 * 3600))
        }
        .sheet(item: $editingEntry) { entry in
            EntryEditorView(entry: entry, defaultDate: entry.date)
        }
        .sheet(item: $decorSheet) { sheet in
            switch sheet {
            case .picker(let tab):
                DecorPickerView(initialTab: tab, currentPaper: paper, photoPaper: papers.first) { pick in
                    switch pick {
                    case let .item(kind, content, style, variant):
                        addDecor(kind: kind, content: content, style: style, variant: variant)
                    case let .paper(kind, makeDefault):
                        setPaper(kind, makeDefault: makeDefault)
                    case let .paperPhoto(pick):
                        setPhotoPaper(pick)
                    }
                }
            case .text(let item):
                TextNoteSheet(item: item) { note in
                    let target = item ?? addDecor(kind: .text, content: note.text, style: note.color, variant: note.frame.rawValue)
                    target.content = note.text
                    target.styleHex = note.color
                    target.variant = note.frame.rawValue
                    target.penRaw = note.pen.rawValue
                    target.penWeight = note.penWeight
                    target.frameWeight = note.frameWeight.rawValue
                    target.outlineWidth = note.outline.rawValue
                    target.outlineHex = note.outlineHex
                }
            case .totalStyle(let item):
                TotalStyleSheet(item: item)
            case .cardStyle(let item):
                CardStyleSheet(item: item)
            }
        }
        .sheet(isPresented: $showExport) {
            ExportSheet(day: day, page: canvasSize == .zero ? CGSize(width: 378, height: 567) : canvasSize)
        }
        .sheet(isPresented: $showCalendar) {
            CalendarSheet(day: day, todayLabel: "回到今天") { onChangeDay($0) }
        }
        .paperConfirm(Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                      title: "删除这笔账？",
                      message: "卡片和账目会一起删除，统计里也不再计入。") {
            if let item = pendingDelete { delete(item) }
            pendingDelete = nil
        }
    }

    // MARK: 页眉

    private var header: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                Button { turn(-1) } label: {
                    DoodleIcon(.chevronLeft, size: 18).padding(10)
                }
                .accessibilityLabel("前一天")
                Button { showCalendar = true } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(Fmt.string(day, "M月d日")).font(Theme.handBold(26)).lineLimit(1).fixedSize()
                            .contentTransition(.numericText())
                        Text(Fmt.string(day, "EEE")).font(Theme.hand(16)).foregroundStyle(Theme.inkSoft)
                    }
                }
                Button { turn(1) } label: {
                    DoodleIcon(.chevronRight, size: 18).padding(10)
                }
                .accessibilityLabel("后一天")
                Spacer()
                Button { showExport = true } label: {
                    DoodleIcon(.export, size: 18).padding(8)
                }
                .accessibilityLabel("导出图片")
                // 识图记账：可一次选多张，识别出一笔直接进「记一笔」，多笔进批量确认
                PhotosPicker(selection: $photos, maxSelectionCount: 20, matching: .images) {
                    HStack(spacing: 4) {
                        DoodleIcon(.photo, size: 18)
                        Text("识图").font(Theme.hand(14))
                    }
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Theme.paper, in: Capsule())
                }
            }
            .foregroundStyle(Theme.ink)

            HStack(spacing: 12) {
                HStack(spacing: 3) {
                    DoodleIcon(.arrowOut, size: 12, weight: 2.4)
                    Text(Money.format(Stats.total(entries, kind: .expense)))
                }
                .foregroundStyle(Theme.expense)
                HStack(spacing: 3) {
                    DoodleIcon(.arrowIn, size: 12, weight: 2.4)
                    Text(Money.format(Stats.total(entries, kind: .income)))
                }
                .foregroundStyle(Theme.income)
                Spacer()
                PeriodBudgetHint(day: day, startDay: startDay)
                    .id(startDay)
            }
            .font(Theme.hand(13))
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .contentShape(Rectangle())
        // 页面贴满时，在日期栏上左右滑也能换日期（纸面跟着手指走）
        .gesture(HorizontalPan(isEnabled: selected == nil && group == nil) { x in swipeChanged(x) }
                 onEnded: { x, v in swipeEnded(x, v) })
    }

    // MARK: 纸面区域：只有这里随翻页滑动

    /// 前一天、当天、后一天三页无缝并排成一条，手指拖到哪整条跟到哪；拖过 30% 或甩得快就翻过去。
    /// 圆角裁在固定不动的取景框上：相邻页紧贴着进来，四个角始终是圆的，中间只有一条细分隔线。
    /// 分两层画：先画三页的纸，再画三页的贴纸和卡片。并排的视图后画的盖住先画的，
    /// 如果每页自带纸和贴纸，伸出右边的贴纸会被后一天的纸盖住、伸出左边的却能露出来；分层后两边都能跨页显示
    private var pageArea: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack(alignment: .topLeading) {
                pageStrip(.paper, w: w, h: h)
                pageStrip(.items, w: w, h: h)
            }
            .offset(x: -w + dragX + settleX)
            .onAppear { pageStep = w; canvasSize = geo.size }
            .onChange(of: w) { _, nw in pageStep = nw }
            .onChange(of: geo.size) { _, ns in canvasSize = ns }
        }
        // 左右滑翻页：挂在整个纸面区域上，按在空白处、卡片、贴纸上都能滑（未选中的元素本来就拖不动）。
        // 选中元素时关掉，拖动交给选中的元素和它的四角控制柄。
        // 用 UIKit 平移手势（HorizontalPan）：按窗口坐标量位移（纸面跟着手指动，用自身坐标量会来回跳）；
        // 位移从手势认出那一刻算起，起手不会先跳一截；起手时竖向为主的不认
        // 和卡片、贴纸自己的点按 / 长按手势同时识别，否则按在它们上面时翻页手势根本不会开始
        .gesture(HorizontalPan(isEnabled: selected == nil && group == nil, simultaneous: true) { x in swipeChanged(x) }
                 onEnded: { x, v in swipeEnded(x, v) })
        // 双指缩放 / 旋转只作用于选中（编辑中）的元素，手指不必按在元素上。
        // 两指按住不动 0.5 秒会先触发长按选中，之后的缩放作用于它，这是预期的
        .simultaneousGesture(
            MagnifyGesture()
                .updating($pinch) { v, s, _ in s = GestureReading.magnification(v.magnification) }
                .onEnded { v in
                    let m = GestureReading.magnification(v.magnification)
                    if group != nil { commitGroup(GroupTransform(scale: m)); return }
                    guard let sel = selected else { return }
                    sel.scale = ItemScale.clamp(sel.scale * m)
                }
        )
        .simultaneousGesture(
            RotateGesture()
                .updating($twist) { v, s, _ in s = GestureReading.rotation(v.rotation) }
                .onEnded { v in
                    let r = GestureReading.rotation(v.rotation).degrees
                    if group != nil { commitGroup(GroupTransform(rotation: r)); return }
                    guard let sel = selected else { return }
                    sel.rotation = AngleMath.normalized(sel.rotation + r)
                }
        )
        .overlay(alignment: .top) {
            if let g = group, showGroupHint {
                Text(g.isEmpty ? "点元素加入多选" : "已选 \(g.count) 个 · 拖框内移动，拖四角缩放旋转")
                    .font(Theme.hand(12)).foregroundStyle(Theme.ink)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Theme.paper.opacity(0.92), in: Capsule())
                    .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                    .padding(.top, 8)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: showGroupHint)
        .task(id: group) {
            guard group != nil else { showGroupHint = false; return }
            showGroupHint = true
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { showGroupHint = false }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.paper).shadow(color: .black.opacity(0.08), radius: 4, x: 0, y: 3))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pageCanvas")
    }

    /// 三页并排的一层（纸，或贴纸和卡片）。
    /// 纸只有当天那页接收触摸；贴纸和卡片三页都接收：前一天 / 后一天的贴纸伸进当天的部分也能选中、编辑（还是原来那一天的同一个元素）。
    /// 相邻页其余部分在取景框外，看不见也点不到。多选只管当天，多选时相邻页不接收
    private func pageStrip(_ layer: PageCanvas.Layer, w: CGFloat, h: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach([-1, 0, 1], id: \.self) { k in
                let d = day.adding(days: k)
                PageCanvas(
                    day: d,
                    viewingDay: day,
                    layer: layer,
                    selected: $selected,
                    group: k == 0 ? group : nil,
                    groupTransform: k == 0 ? groupLive : GroupTransform(),
                    groupBox: k == 0 ? groupBox : nil,
                    groupLiveBox: k == 0 ? groupLiveBox : nil,
                    liveScale: pinch,
                    liveRotation: twist,
                    onTap: tapItem,
                    onDragBegan: dragBegan,
                    onLongPressItem: select,
                    onLongPressBlank: { showPaperStrip = true },
                    onTapBlank: { selected = nil; group = nil },
                    onGroupDrag: groupDragChanged,
                    onGroupDragEnd: { _ in commitGroup(GroupTransform(offset: groupDrag)) },
                    onGroupHandle: { groupHandle = $0 },
                    onGroupHandleEnd: { commitGroup(groupHandle) },
                    onItemSize: { uid, sz in if itemSizes[uid] != sz { itemSizes[uid] = sz } }
                )
                .frame(width: w, height: h)
                .overlay(alignment: .trailing) {
                    if layer == .paper && k != 1 { Rectangle().fill(Theme.ink.opacity(0.08)).frame(width: 1) }
                }
                .zIndex(k == 0 ? 1 : 0) // 相邻页伸过来的贴纸压在当天的贴纸下面
                .allowsHitTesting(k == 0 || (layer == .items && group == nil))
                // 相邻两页读屏读不到（实测 VoiceOver 遍历的元素里没有它们）。
                // 注意 XCUITest 的元素树不认这个标记，在 UI 测试里仍查得到相邻页的元素，不能拿来判断读屏
                .accessibilityHidden(k != 0)
                .id(d) // 按日期认页：翻页后原来的「后一天」直接变成当天，不重建、不闪
            }
        }
    }

    // MARK: 翻页

    private func swipeChanged(_ x: CGFloat) {
        dragX = x
    }

    private func swipeEnded(_ x: CGFloat, _ velocity: CGFloat) {
        // 把手指拖出的位移交给 settleX，再从这里动画到翻页位置或回原位
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { settleX += dragX; dragX = 0 }
        if let step = DaySwipe.step(x: x, velocity: velocity, width: pageStep) {
            turn(step)
        } else {
            withAnimation(.snappy(duration: 0.28)) { settleX = 0 }
        }
    }

    /// 滑到相邻那页，停稳后再真正换日期（此时三页按日期重新排好，画面不变）
    private func turn(_ step: Int) {
        withAnimation(.snappy(duration: 0.3), completionCriteria: .logicallyComplete) {
            settleX = -CGFloat(step) * pageStep
        } completion: {
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) {
                settleX = 0
                onChangeDay(day.adding(days: step))
            }
        }
    }

    /// 纸张快捷栏：点一下立刻换；点外面任意处收起
    private var paperStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    // 用照片做纸张：原图 / 主体 / 明信片
                    PhotosPicker(selection: $paperPhotoItem, matching: .images) {
                        VStack(spacing: 3) {
                            DoodleIcon(.photo, size: 22)
                                .foregroundStyle(Theme.accent)
                                .frame(width: 44, height: 56)
                                .background(Theme.paper, in: RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6)
                                    .stroke(papers.first?.photoMode != nil ? Theme.accent : Theme.paperLine,
                                            lineWidth: papers.first?.photoMode != nil ? 2.5 : 1))
                            Text("照片").font(Theme.hand(11)).foregroundStyle(Theme.ink)
                        }
                    }
                    .accessibilityLabel("用照片做纸张")
                    // 这页已经是照片纸：重新打开它的原照片，换成原图铺满 / 明信片 / 主体
                    if let p = papers.first, let src = p.editableSource, let img = UIImage(data: src) {
                        Button {
                            showPaperStrip = false
                            cutoutPhoto = CutoutPhoto(image: img, forPaper: true, paper: p)
                        } label: {
                            VStack(spacing: 3) {
                                DoodleIcon(.pencil, size: 22)
                                    .foregroundStyle(Theme.accent)
                                    .frame(width: 44, height: 56)
                                    .background(Theme.paper, in: RoundedRectangle(cornerRadius: 6))
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.paperLine, lineWidth: 1))
                                Text("换做法").font(Theme.hand(11)).foregroundStyle(Theme.ink)
                            }
                        }
                        .accessibilityLabel("照片纸换做法")
                    }
                    ForEach(PaperKind.allCases) { kind in
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { setPaper(kind, makeDefault: false) }
                        } label: {
                            VStack(spacing: 3) {
                                PaperView(kind: kind)
                                    .frame(width: 44, height: 56)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                    .overlay(RoundedRectangle(cornerRadius: 6)
                                        .stroke(kind == paper && papers.first?.photoMode != .original ? Theme.accent : Theme.paperLine,
                                                lineWidth: kind == paper && papers.first?.photoMode != .original ? 2.5 : 1))
                                Text(kind.title).font(Theme.hand(11)).foregroundStyle(Theme.ink)
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
            }
            Button {
                defaultPaperRaw = paper.rawValue
            } label: {
                Text(defaultPaperRaw == paper.rawValue ? "已是新页面的默认纸张" : "设为新页面的默认纸张")
                    .font(Theme.hand(12))
            }
            .disabled(defaultPaperRaw == paper.rawValue)
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 12)
        }
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.1), radius: 6, y: 2)
    }

    private func closePaperStrip() { showPaperStrip = false }

    // MARK: 底栏

    /// 底栏固定高度：默认状态有 60pt 的「记一笔」，编辑状态只有 52pt 的普通按钮，
    /// 不固定的话切换时底栏变矮、纸面跟着变高，会跳一下
    private static let barHeight: CGFloat = 60

    @ViewBuilder
    private var bottomBar: some View {
        Group {
            if let g = group {
                // 多选：整组当一个整体缩放、旋转（以外框中心为基准）
                HStack(spacing: 0) {
                    barButton(.zoomOut, "缩小") { animateGroup(GroupTransform(scale: 1 / 1.15)) }
                    barButton(.zoomIn, "放大") { animateGroup(GroupTransform(scale: 1.15)) }
                    let deg = "外框\(Int(groupAngle.rounded()))度"
                    barButton(.rotateLeft, "左转") { animateGroup(GroupTransform(rotation: -15)) }.accessibilityValue(deg)
                    barButton(.rotate, "右转") { animateGroup(GroupTransform(rotation: 15)) }.accessibilityValue(deg)
                    barButton(.selectAll, "全选") {
                        setGroup(Set(JournalLayout.items(on: day, in: context).map(\.uid)))
                    }
                    barButton(.check, "完成") { group = nil }
                }

            } else if let sel = selected {
                HStack(spacing: 0) {
                    if sel.kind == .entry || sel.kind == .text || sel.kind == .total || editableSticker(sel) != nil {
                        barButton(.pencil, "编辑") { open(sel) }
                    }
                    if sel.kind == .entry {
                        barButton(.cardStyle, "样式") { decorSheet = .cardStyle(sel) }
                    }
                    barButton(.zoomOut, "缩小") { sel.scale = ItemScale.clamp(sel.scale / 1.15) }
                    barButton(.zoomIn, "放大") { sel.scale = ItemScale.clamp(sel.scale * 1.15) }
                    // 读屏报当前角度（UI 测试也从这里读）
                    let deg = "\(Int(AngleMath.normalized(sel.rotation).rounded()))度"
                    barButton(.rotateLeft, "左转") { rotate(sel, by: -15) }.accessibilityValue(deg)
                    barButton(.rotate, "右转") { rotate(sel, by: 15) }.accessibilityValue(deg)
                    if sel.kind == .sticker || sel.kind == .image {
                        Button { showFlip = true } label: { barLabel(.flipH, "翻转") }
                            .popover(isPresented: $showFlip, arrowEdge: .bottom) { flipMenu(sel) }
                    }
                    barButton(.multiSelect, "多选") { startGroup(with: sel) }
                    barButton(.trash, "删除") { requestDelete(sel) }
                    barButton(.check, "完成") { selected = nil }
                }
            } else {
                // 左右各 3 个，「记一笔」在正中、固定宽度；「图片」「纸张」也放这里，纸面上不再有悬浮按钮挡内容
                HStack(spacing: 0) {
                    barButton(.smile, "贴纸") { decorSheet = .picker(.sticker) }
                    barButton(.stamp, "印章") { decorSheet = .picker(.stamp) }
                    barButton(.photo, "图片") { decorSheet = .picker(.image) }
                    Button { showNewEntry = true } label: {
                        VStack(spacing: 2) {
                            DoodleIcon(.plus, size: 24, weight: 2.6)
                            Text("记一笔").font(Theme.handBold(13))
                        }
                        .foregroundStyle(.white)
                        .frame(width: 72, height: Self.barHeight)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 18))
                        .shadow(color: Theme.accent.opacity(0.35), radius: 5, y: 3)
                    }
                    .padding(.horizontal, 4)
                    barButton(.text, "文字") { decorSheet = .text(nil) }
                    barButton(.tape, "胶带") { decorSheet = .picker(.tape) }
                    barButton(.paper, "纸张") { decorSheet = .picker(.paper) }
                }
            }
        }
        .frame(height: Self.barHeight)
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .animation(.snappy(duration: 0.2), value: selected?.uid)
        .animation(.snappy(duration: 0.2), value: group == nil)
    }

    /// 翻转的小菜单：纸色气泡里两个选项，点完收起
    private func flipMenu(_ item: PageItem) -> some View {
        HStack(spacing: 4) {
            Button { flip(item, horizontal: true); showFlip = false } label: { barLabel(.flipH, "左右翻转") }
                .frame(width: 76)
            Button { flip(item, horizontal: false); showFlip = false } label: { barLabel(.flipV, "上下翻转") }
                .frame(width: 76)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .presentationCompactAdaptation(.popover)
        .presentationBackground(Theme.paper)
    }

    /// 按屏幕方向镜像：元素自身的轴翻转 + 角度取反。
    /// 只翻自身轴的话，转过角度的贴纸「左右翻转」会沿它自己歪着的轴翻，看起来像斜着翻
    private func flip(_ item: PageItem, horizontal: Bool) {
        withAnimation(.snappy(duration: 0.2)) {
            if horizontal { item.flipX.toggle() } else { item.flipY.toggle() }
            item.rotation = AngleMath.normalized(-item.rotation)
        }
    }

    /// 每次转 15°；细调用选中框的角手柄或双指旋转
    private func rotate(_ item: PageItem, by deg: Double) {
        withAnimation(.snappy(duration: 0.2)) { item.rotation = AngleMath.normalized(item.rotation + deg) }
    }

    private func barButton(_ icon: Doodle, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { barLabel(icon, title) }
    }

    private func barLabel(_ icon: Doodle, _ title: String) -> some View {
        VStack(spacing: 3) {
            DoodleIcon(icon, size: 22)
            Text(title).font(Theme.hand(12)).lineLimit(1)
        }
        .foregroundStyle(Theme.ink)
        .frame(maxWidth: .infinity, minHeight: 52)
        .contentShape(Rectangle())
    }

    // MARK: 操作

    /// 从当前选中的元素进入多选
    private func startGroup(with item: PageItem) {
        selected = nil
        setGroup([item.uid])
    }

    /// 换组员：外框回到水平，进行中的变换清零
    private func setGroup(_ g: Set<UUID>) {
        group = g
        groupAngle = 0
        groupDrag = .zero
        groupHandle = GroupTransform()
    }

    /// 整组当前的实时变换：拖动位移 + 手柄 / 双指的缩放和旋转（缩放限制在每个元素都不越界）
    private var groupLive: GroupTransform {
        guard group != nil else { return GroupTransform() }
        let scale = GroupBox.clampScale(groupHandle.scale * pinch, itemScales: groupItems().map(\.scale))
        return GroupTransform(offset: groupDrag, scale: scale, rotation: groupHandle.rotation + twist.degrees)
    }

    private var groupMembers: [GroupBox.Member] {
        guard canvasSize.width > 0, canvasSize.height > 0 else { return [] }
        return groupItems().compactMap { it -> GroupBox.Member? in
            guard let sz = itemSizes[it.uid] else { return nil }
            // 元素框 = 内容 × 缩放 + 四周 8pt，和单选框一样
            return GroupBox.Member(center: CGPoint(x: it.x * canvasSize.width, y: it.y * canvasSize.height),
                                   size: CGSize(width: sz.width * it.scale + 16, height: sz.height * it.scale + 16),
                                   rotation: it.rotation)
        }
    }

    /// 整组静止时的外框：它的中心是缩放、旋转的基准点
    private var groupBox: GroupBox? { GroupBox.around(groupMembers, angle: groupAngle) }

    /// 显示用的外框：按实时变换后的元素重算，始终竖直、贴着内容（旋转中也不跟着歪）
    private var groupLiveBox: GroupBox? {
        guard let box = groupBox else { return nil }
        return box.transformed(groupLive, pivot: box.center)
    }

    private func groupItems() -> [PageItem] {
        guard let group else { return [] }
        return JournalLayout.items(on: day, in: context).filter { group.contains($0.uid) }
    }

    private func groupDragChanged(_ d: CGSize, _ size: CGSize) {
        groupDrag = JournalLayout.clampGroupMove(d, positions: groupItems().map { CGPoint(x: $0.x, y: $0.y) }, size: size)
    }

    private func animateGroup(_ t: GroupTransform) {
        withAnimation(.snappy(duration: 0.2)) { commitGroup(t) }
    }

    /// 把整组变换写进各元素：位置绕外框中心缩放、旋转再平移，各自的大小和角度跟着变。
    /// 写完如果有元素中心出了纸面，整组平移回来
    private func commitGroup(_ t: GroupTransform) {
        defer {
            groupDrag = .zero
            groupHandle = GroupTransform()
        }
        let W = canvasSize.width, H = canvasSize.height
        guard W > 0, H > 0, let box = groupBox else { return }
        let items = groupItems()
        let scale = GroupBox.clampScale(t.scale, itemScales: items.map(\.scale))
        let tt = GroupTransform(offset: t.offset, scale: scale, rotation: t.rotation)
        for it in items {
            let p = tt.apply(CGPoint(x: it.x * W, y: it.y * H), pivot: box.center)
            it.x = p.x / W
            it.y = p.y / H
            it.scale = ItemScale.clamp(it.scale * Double(scale))
            it.rotation = AngleMath.normalized(it.rotation + t.rotation)
        }
        let shift = JournalLayout.shiftInside(items.map { CGPoint(x: $0.x, y: $0.y) })
        for it in items {
            it.x += shift.width
            it.y += shift.height
        }
        groupAngle = AngleMath.normalized(groupAngle + t.rotation)
    }

    /// 选中的元素开始被拖（单选时提到最上层）。多选时什么都不做：只有组员能直接拖，拖动不改变组员。
    /// 这个回调来自 isDragging 的 onChange，会晚一帧才到：快速点一下时它落在「点一下移出这一组」之后，
    /// 如果这里也去加组员，刚移出的又被加回来，看起来就是点了没反应
    private func dragBegan(_ item: PageItem) {
        guard group == nil else { return }
        select(item)
    }

    private func select(_ item: PageItem) {
        // 多选模式：长按的元素加入这一组
        if let g = group {
            if !g.contains(item.uid) { setGroup(g.union([item.uid])) }
            return
        }
        guard selected?.uid != item.uid else { return }
        selected = item
        // 按元素自己那一天比层级：选中的可能是相邻页伸过来的贴纸
        let maxZ = JournalLayout.items(on: item.day, in: context).map(\.z).max() ?? 0
        if item.z < maxZ { item.z = maxZ + 1 }
    }

    /// 单击元素不选中（选中 = 进入编辑状态，要长按）；正在编辑别的元素时，单击就退出编辑，和点空白处一样
    private func tapItem(_ item: PageItem) {
        // 多选模式：点一下加入 / 移出
        if var g = group {
            if g.contains(item.uid) { g.remove(item.uid) } else { g.insert(item.uid) }
            setGroup(g)
            return
        }
        if selected?.uid != item.uid { selected = nil }
    }

    private func open(_ item: PageItem) {
        switch item.kind {
        case .entry: editingEntry = item.entry
        case .text: decorSheet = .text(item)
        case .total: decorSheet = .totalStyle(item)
        case .image:
            if let st = editableSticker(item), let data = st.source, let img = UIImage(data: data) {
                cutoutPhoto = CutoutPhoto(image: img, editing: st)
            }
        default: break
        }
    }

    /// 图片贴纸存了原照片才能再编辑（重新选主体、改白边、换成拍立得）
    private func editableSticker(_ item: PageItem) -> UserSticker? {
        guard item.kind == .image, let uid = UUID(uuidString: item.content) else { return nil }
        let st = try? context.fetch(FetchDescriptor<UserSticker>(predicate: #Predicate { $0.uid == uid })).first
        return st?.source == nil ? nil : st
    }

    /// 选普通纸：同时去掉这页的照片纸
    private func setPaper(_ kind: PaperKind, makeDefault: Bool) {
        if makeDefault { defaultPaperRaw = kind.rawValue }
        if let existing = papers.first {
            existing.paperRaw = kind.rawValue
            existing.photo = nil
            existing.photoModeRaw = ""
            existing.source = nil
            existing.caption = ""
        } else {
            context.insert(PagePaper(day: day, paper: kind.rawValue))
        }
    }

    /// 照片纸只属于这一页，不能设为新页面的默认
    private func setPhotoPaper(_ pick: PaperPhotoPick) {
        let p = papers.first ?? {
            let n = PagePaper(day: day, paper: paper.rawValue)
            context.insert(n)
            return n
        }()
        p.photo = pick.data
        p.photoModeRaw = pick.mode.rawValue
        p.source = pick.source
        p.caption = pick.mode == .postcard ? pick.caption : p.caption
        p.captionAlign = pick.mode == .postcard ? pick.captionAlign : p.captionAlign
    }

    @discardableResult
    private func addDecor(kind: ItemKind, content: String, style: String, variant: String = "") -> PageItem {
        let item = PageItem(
            day: day, kind: kind,
            x: 0.5 + Double.random(in: -0.15...0.15),
            y: 0.45 + Double.random(in: -0.15...0.15),
            rotation: kind == .tape ? Double.random(in: -25...25) : Double.random(in: -8...8),
            z: JournalLayout.nextZ(on: day, in: context),
            content: content, styleHex: style, variant: variant)
        context.insert(item)
        selected = item
        return item
    }

    private func requestDelete(_ item: PageItem) {
        if item.kind == .entry { pendingDelete = item } else { delete(item) }
    }

    private func delete(_ item: PageItem) {
        selected = nil
        if item.kind == .entry, let entry = item.entry {
            context.delete(entry) // 级联删除卡片
        } else {
            context.delete(item)
        }
    }
}

// MARK: - 纸面

/// 某一天的纸面：自己按日期查这一页的元素和纸张。翻页时新旧两页各显示各的内容。
/// 分「纸」和「贴纸卡片」两层，外壳先排三页的纸、再排三页的贴纸，贴纸才能伸到相邻页上
struct PageCanvas: View {
    enum Layer { case paper, items }

    let day: Date
    let viewingDay: Date
    let layer: Layer
    @Binding var selected: PageItem?
    let group: Set<UUID>?
    /// 多选整组的实时变换和外框（只有当天那页有）
    let groupTransform: GroupTransform
    /// 静止外框（基准点用）和显示用的实时外框
    let groupBox: GroupBox?
    let groupLiveBox: GroupBox?
    /// 双指缩放 / 旋转的实时值，只作用于选中的元素
    let liveScale: CGFloat
    let liveRotation: Angle
    let onTap: (PageItem) -> Void
    let onDragBegan: (PageItem) -> Void
    let onLongPressItem: (PageItem) -> Void
    let onLongPressBlank: () -> Void
    let onTapBlank: () -> Void
    let onGroupDrag: (CGSize, CGSize) -> Void
    let onGroupDragEnd: (CGSize) -> Void
    let onGroupHandle: (GroupTransform) -> Void
    let onGroupHandleEnd: () -> Void
    let onItemSize: (UUID, CGSize) -> Void

    @Query private var items: [PageItem]
    @Query private var papers: [PagePaper]
    @AppStorage(PaperKind.defaultKey) private var defaultPaperRaw = PaperKind.dot.rawValue

    init(day: Date, viewingDay: Date, layer: Layer, selected: Binding<PageItem?>, group: Set<UUID>?,
         groupTransform: GroupTransform, groupBox: GroupBox?, groupLiveBox: GroupBox?,
         liveScale: CGFloat, liveRotation: Angle,
         onTap: @escaping (PageItem) -> Void,
         onDragBegan: @escaping (PageItem) -> Void, onLongPressItem: @escaping (PageItem) -> Void,
         onLongPressBlank: @escaping () -> Void, onTapBlank: @escaping () -> Void,
         onGroupDrag: @escaping (CGSize, CGSize) -> Void, onGroupDragEnd: @escaping (CGSize) -> Void,
         onGroupHandle: @escaping (GroupTransform) -> Void, onGroupHandleEnd: @escaping () -> Void,
         onItemSize: @escaping (UUID, CGSize) -> Void) {
        self.day = day
        self.viewingDay = viewingDay
        self.layer = layer
        _selected = selected
        self.group = group
        self.groupTransform = groupTransform
        self.groupBox = groupBox
        self.groupLiveBox = groupLiveBox
        self.onGroupHandle = onGroupHandle
        self.onGroupHandleEnd = onGroupHandleEnd
        self.onItemSize = onItemSize
        self.onTapBlank = onTapBlank
        self.onGroupDrag = onGroupDrag
        self.onGroupDragEnd = onGroupDragEnd
        self.liveScale = liveScale
        self.liveRotation = liveRotation
        self.onTap = onTap
        self.onDragBegan = onDragBegan
        self.onLongPressItem = onLongPressItem
        self.onLongPressBlank = onLongPressBlank
        let start = day
        _items = Query(filter: #Predicate<PageItem> { $0.day == start }, sort: \PageItem.z)
        _papers = Query(filter: #Predicate<PagePaper> { $0.day == start })
    }

    private var paper: PaperKind {
        papers.first.flatMap { PaperKind(rawValue: $0.paperRaw) } ?? PaperKind(rawValue: defaultPaperRaw) ?? .dot
    }

    var body: some View {
        GeometryReader { geo in
            switch layer {
            case .paper:
                ZStack {
                    PageBackground(paper: paper, photo: papers.first)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .contentShape(Rectangle())
                        .onTapGesture(perform: onTapBlank)
                        .onLongPressGesture(perform: onLongPressBlank) // 长按空白处：展开纸张快捷栏

                    if items.isEmpty && papers.first?.photoMode == nil {
                        VStack(spacing: 8) {
                            StickerView(content: "pencil", size: 64)
                            Text("这一页还是空白的").font(Theme.handBold(18))
                            Text("点下面的「记一笔」，账目会贴在这页上\n贴纸、印章、胶带随便摆").font(Theme.hand(14))
                                .multilineTextAlignment(.center)
                        }
                        .foregroundStyle(Theme.inkSoft)
                        .allowsHitTesting(false)
                    }

                }
            case .items:
                // 没有背景：空白处的触摸穿到下面的纸那层（点按、长按、左右滑）
                ZStack {
                    // 多选外框里的空白处：按住拖整组（放在元素下面，点在元素上仍是加入 / 移出）
                    if let box = groupLiveBox {
                        GroupBodyDrag(box: box,
                                      onDrag: { onGroupDrag($0, geo.size) }, onEnd: { onGroupDragEnd(geo.size) },
                                      onTap: onTapBlank)
                    }
                    // 按 uid 认元素，不按 SwiftData 的 persistentModelID：新建的元素在第一次保存前是临时 ID，
                    // 自动保存时换成永久 ID，ForEach 会当成另一个元素把视图拆掉重建——正按着的手势跟着丢掉
                    ForEach(items, id: \.uid) { item in
                        let isSel = item.uid == selected?.uid
                        let inGroup = group?.contains(item.uid) == true
                        CanvasItemView(
                            item: item,
                            size: geo.size,
                            viewingDay: viewingDay,
                            isSelected: isSel,
                            inGroup: inGroup,
                            groupTransform: inGroup ? groupTransform : GroupTransform(),
                            groupPivot: groupBox?.center ?? .zero,
                            onContentSize: { onItemSize(item.uid, $0) },
                            onGroupDrag: { onGroupDrag($0, geo.size) },
                            onGroupDragEnd: { onGroupDragEnd(geo.size) },
                            liveScale: isSel ? liveScale : 1,
                            liveRotation: isSel ? liveRotation : .zero,
                            onTap: { onTap(item) },
                            onDragBegan: { onDragBegan(item) },
                            onLongPress: { onLongPressItem(item) }
                        )
                    }
                    // 多选：整组一个外框，四角拖动缩放 + 旋转整组
                    if let box = groupLiveBox, let rest = groupBox {
                        GroupFrame(box: box,
                                   pivot: CGPoint(x: rest.center.x + groupTransform.offset.width,
                                                  y: rest.center.y + groupTransform.offset.height),
                                   restAngle: rest.angle,
                                   onChange: onGroupHandle, onEnd: onGroupHandleEnd)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .coordinateSpace(.named("canvas"))
            }
        }
    }
}

// MARK: - 画布上的单个元素

struct CanvasItemView: View {
    @Bindable var item: PageItem
    let size: CGSize
    /// 正在看的那一天（三页里中间那页）：相邻页伸过来的元素被整个拖进这一页时，改成属于这一天
    let viewingDay: Date
    @Environment(\.modelContext) private var context
    let isSelected: Bool
    /// 多选模式下被选中：拖它整组一起动（位移交给外面统一管）
    let inGroup: Bool
    /// 整组的实时变换和基准点（外框中心）；不在组里时是单位变换
    let groupTransform: GroupTransform
    let groupPivot: CGPoint
    /// 报告内容大小（算多选外框用）
    let onContentSize: (CGSize) -> Void
    let onGroupDrag: (CGSize) -> Void
    let onGroupDragEnd: () -> Void
    let liveScale: CGFloat
    let liveRotation: Angle
    let onTap: () -> Void
    let onDragBegan: () -> Void
    /// 长按：选中（进入编辑状态）
    let onLongPress: () -> Void
    @State private var longPressed = 0

    /// 拖动中元素相对原位的偏移（只在拖动时非零）。
    /// 真机上手指按下和抬起时，接触面的中心会自己挪几个点（指腹压下去、离开屏幕时的滚动），
    /// 实测录屏里按下一瞬间元素先窜 ~6pt、松手一瞬间再窜 ~3pt，手指其实没在拖。所以：
    /// - 手指离按下点超过 dragSlop 才开始跟，并且从那一刻的位置算起（减掉这段距离），不会补一下跳过去；
    /// - 松手时落在最后显示的位置，不用抬起那一下的坐标。
    @State private var drag: CGSize = .zero
    /// 开始跟手那一刻的位移；nil = 还在死区里
    @State private var dragAnchor: CGSize?
    private let dragSlop: CGFloat = 6
    /// 手势进行中的标记用 @GestureState：手势结束或被取消都会自动清零。
    /// 用普通 @State 的话，「长按后没拖就松手」不会走 onEnded，标记会一直卡住，下一次长按就选不中
    @GestureState private var pressActivated = false
    @GestureState private var isDragging = false
    /// 未选中时的手势（单击、长按后拖）是否启用。它们和「选中后直接拖」只能开一个：
    /// 两个都开时长按优先，它那 0.5 秒还没成败，直接拖就收不到事件——手指慢慢起步时元素先不动，
    /// 之后要么长按成立接管（元素落后手指、再震一下），要么长按失败、直接拖从按下点算起一下补上（跳一下）。
    /// 切换只在手指离开时做：长按成立会立刻选中，这时关掉长按手势，正在进行的拖动会被取消
    @State private var longPressArmed = true
    /// 内容本身（未缩放）的大小，用来画选中框：选中框 = 内容 × 缩放 + 四周固定边距
    @State private var contentSize: CGSize = .zero
    private let pad: CGFloat = 8

    /// 选中（单选）或在多选组里：手指一按就直接拖
    private var directDrag: Bool { isSelected || inGroup }
    private var center: CGPoint {
        let base = CGPoint(x: item.x * size.width, y: item.y * size.height)
        if inGroup { return groupTransform.apply(base, pivot: groupPivot) }
        return CGPoint(x: base.x + drag.width, y: base.y + drag.height)
    }
    private var scale: CGFloat { item.scale * liveScale * (inGroup ? groupTransform.scale : 1) }
    private var angle: Angle { .degrees(item.rotation + (inGroup ? groupTransform.rotation : 0)) + liveRotation }

    /// 松手落位。相邻页的元素中心被拖进正在看的这一页 → 换成这一天的元素（坐标换到这一页、放到最上层）。
    /// 其余情况中心限制在自己那页里：当天的元素拖到边上不会跑到看不见的别的日期去
    private func commitMove(_ t: CGSize) {
        var nx = item.x + t.width / size.width
        let k = item.day.startOfDay == viewingDay.startOfDay ? 0 : (item.day < viewingDay ? 1 : -1)
        if k != 0, item.kind.canChangeDay, (k == 1 ? nx > 1 : nx < 0) {
            nx -= Double(k)
            item.z = JournalLayout.nextZ(on: viewingDay, in: context)
            item.day = viewingDay.startOfDay
        }
        item.x = min(max(nx, 0.02), 0.98)
        item.y = min(max(item.y + t.height / size.height, 0.02), 0.98)
    }

    private func follow(_ t: CGSize) {
        if dragAnchor == nil, hypot(t.width, t.height) >= dragSlop { dragAnchor = t }
        guard let a = dragAnchor else { return }
        let d = CGSize(width: t.width - a.width, height: t.height - a.height)
        if inGroup { onGroupDrag(d) } else { drag = d }
    }

    /// 松手：落在最后显示的位置
    private func finishDrag() {
        if inGroup {
            if dragAnchor != nil { onGroupDragEnd() }
        } else if drag != .zero {
            commitMove(drag)
        }
        drag = .zero
        dragAnchor = nil
    }

    /// 手势被系统取消（没有 onEnded）：放回原位
    private func cancelDrag() {
        if inGroup, dragAnchor != nil { onGroupDrag(.zero) }
        drag = .zero
        dragAnchor = nil
    }

    /// 已选中的元素：直接拖动。
    /// minimumDistance 0 让手势从按下就开始收事件（默认 10pt 时识别那一刻会从按下点一下补上 10pt），
    /// 起步的死区由 follow 自己做，并且减掉死区距离，所以不会跳。选中的元素上单击 / 长按本来就没有动作，不用让给它们
    private var selectedDrag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("canvas"))
            .updating($isDragging) { _, s, _ in s = true }
            .onChanged { follow($0.translation) }
            .onEnded { _ in
                // 多选组里的元素关掉了单击手势（见 longPressArmed），没拖动就松手当作单击：移出这一组
                if inGroup, dragAnchor == nil { onTap() }
                finishDrag()
            }
    }

    /// 未选中的元素：长按 0.5 秒选中（震一下），不松手可以接着拖
    private var longPressThenDrag: some Gesture {
        LongPressGesture(minimumDuration: 0.5)
            // 长按成立后手指已经按住了，拖动从 0 开始跟手（同上，避免起拖时卡一下再跳 10pt）
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named("canvas")))
            .updating($pressActivated) { v, s, _ in
                if case .second(true, _) = v { s = true }
            }
            .onChanged { v in
                if case .second(true, let d?) = v { follow(d.translation) }
            }
            .onEnded { _ in finishDrag() }
    }

    var body: some View {
        ZStack {
            PageItemContent(item: item, scale: scale)
                .scaleEffect(x: item.flipX ? -1 : 1, y: item.flipY ? -1 : 1)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { contentSize = $0; onContentSize($0) }
                .padding(pad)
                .contentShape(Rectangle())
                .scaleEffect(scale)
                .rotationEffect(angle)
                // 单击：只在未选中时有用（编辑别的元素时点它 = 退出编辑）。选中后关掉：
                // 开着的话直接拖要等单击判定失败才开始，实测按下后约 0.75 秒才动，然后一下补上
                .gesture(TapGesture().onEnded(onTap), including: longPressArmed ? .all : .subviews)
                // 长按 0.5 秒选中（进入编辑状态），不松手接着拖就能挪动。
                // 选中后、手指离开时才关掉它（见 longPressArmed），换成直接拖
                .gesture(longPressThenDrag, including: longPressArmed ? .all : .subviews)
                // 已选中：手指一动就直接拖
                .gesture(selectedDrag, including: longPressArmed ? .subviews : .all)
                .sensoryFeedback(.impact(weight: .medium), trigger: longPressed)
                .onChange(of: pressActivated) { _, on in
                    if on { longPressed += 1; onLongPress() } else { longPressArmed = !directDrag; cancelDrag() }
                }
                .onChange(of: directDrag) { _, on in
                    if !pressActivated { longPressArmed = !on }
                }
                .onAppear { longPressArmed = !directDrag }
                // 正常松手时 onEnded 已经落位并清零；这里只处理被取消的情况
                .onChange(of: isDragging) { _, on in if on { onDragBegan() } else { cancelDrag() } }
                // 显式做成容器：不然没选中时（ZStack 里只剩这一个子视图）SwiftUI 会把动作并进文字元素，
                // 并按 .position 之后的整张纸算它的范围——读屏焦点框住整页，点按位置也跟着偏
                .accessibilityElement(children: .contain)
                .accessibilityAction(named: "选中编辑") { onLongPress() }
                .position(center)

            if isSelected, contentSize != .zero {
                SelectionFrame(item: item,
                               boxSize: CGSize(width: contentSize.width * scale + pad * 2,
                                               height: contentSize.height * scale + pad * 2),
                               center: CGPoint(x: item.x * size.width, y: item.y * size.height))
                    .rotationEffect(angle)
                    .position(center)
            } else if inGroup, contentSize != .zero {
                // 多选：组员右上角一个小勾（框只有整组一个），分清框里哪些选上了
                let w = contentSize.width * scale + pad * 2, h = contentSize.height * scale + pad * 2
                let a = angle.radians
                // 小勾看起来就能点：点它也是移出这一组。不接住的话，勾露在外框外的那半边会点穿到纸上，直接退出多选
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(.white, Theme.accent)
                    .frame(width: 32, height: 32)
                    .contentShape(Circle())
                    .onTapGesture(perform: onTap)
                    .position(x: center.x + w / 2 * cos(a) + h / 2 * sin(a), y: center.y + w / 2 * sin(a) - h / 2 * cos(a))
                    .accessibilityHidden(true)
            }
        }
    }
}

// MARK: - 选中框和控制柄

/// 选中框：虚线框 + 四个圆角手柄。拖任意一角同时缩放和旋转（以元素中心为基准：
/// 手指离中心远近决定大小，绕中心转多少元素就转多少，靠近 0°/90°/180° 时吸附）。
/// 单独一层画，不跟着内容缩放，所以线宽和边距固定。
/// 页面上的贴纸和导出图上的日期共用：只管改缩放和角度，改的是谁由外面给
struct SelectionFrame: View {
    @Binding var scale: Double
    @Binding var rotation: Double
    let boxSize: CGSize
    /// 元素中心（画布坐标 .named("canvas")），缩放和旋转都以它为基准
    let center: CGPoint
    var clamp: (Double) -> Double = ItemScale.clamp

    init(scale: Binding<Double>, rotation: Binding<Double>, boxSize: CGSize, center: CGPoint,
         clamp: @escaping (Double) -> Double = ItemScale.clamp) {
        _scale = scale
        _rotation = rotation
        self.boxSize = boxSize
        self.center = center
        self.clamp = clamp
    }

    init(item: PageItem, boxSize: CGSize, center: CGPoint) {
        let b = Bindable(item)
        self.init(scale: b.scale, rotation: b.rotation, boxSize: boxSize, center: center)
    }

    @State private var start: (scale: Double, rotation: Double, dist: CGFloat, angle: Double)?
    /// 起步死区：和拖动元素一样，真机上指腹按下时接触点会自己挪几个点，
    /// 手柄按下就跟的话元素会先抖一下（大小、角度跟着变）。超过这段距离才开始，并且从那一刻的位置算起
    private let slop: CGFloat = 6
    /// 手势被系统取消时没有 onEnded，靠它清掉 start，免得下一次拿旧的起点算
    @GestureState private var active = false
    static let arm: CGFloat = 13   // 角手柄每边长
    static let cornerRadius: CGFloat = 10
    static let gap: CGFloat = 6    // 手柄离开虚线框的距离

    /// 四角手柄的线（单选框和多选外框共用）
    static func handles(_ w: CGFloat, _ h: CGFloat) -> Path {
        Path { p in
            for (cx, cy, dx, dy) in corners(w, h) {
                p.move(to: CGPoint(x: cx, y: cy + dy * arm))
                p.addArc(tangent1End: CGPoint(x: cx, y: cy), tangent2End: CGPoint(x: cx + dx * arm, y: cy),
                         radius: cornerRadius)
                p.addLine(to: CGPoint(x: cx + dx * arm, y: cy))
            }
        }
    }

    var body: some View {
        let w = boxSize.width, h = boxSize.height
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Theme.ink.opacity(0.45), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                .frame(width: w, height: h)
                .allowsHitTesting(false)

            Self.handles(w, h)
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .frame(width: w, height: h)
                .allowsHitTesting(false)

            // 四角的触摸区（比画出来的手柄大，好按）
            ForEach(Array(Self.corners(w, h).enumerated()), id: \.offset) { _, c in
                Color.clear
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
                    .position(x: c.0, y: c.1)
                    .gesture(transformDrag)
            }
        }
        .frame(width: w, height: h)
        .onChange(of: active) { _, on in if !on { start = nil } }
        .accessibilityHidden(true) // 读屏用底栏的缩放 / 旋转按钮
    }

    /// 四个角的位置（框外 gap 处）和朝内的方向
    static func corners(_ w: CGFloat, _ h: CGFloat) -> [(CGFloat, CGFloat, CGFloat, CGFloat)] {
        let o = gap
        return [(-o, -o, 1, 1), (w + o, -o, -1, 1), (-o, h + o, 1, -1), (w + o, h + o, -1, -1)]
    }

    private func dist(_ p: CGPoint) -> CGFloat { hypot(p.x - center.x, p.y - center.y) }
    private func ang(_ p: CGPoint) -> Double { atan2(Double(p.y - center.y), Double(p.x - center.x)) * 180 / .pi }

    /// 拖角：离中心的距离变化 → 等比缩放；绕中心转过的角度 → 旋转
    private var transformDrag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("canvas"))
            .onChanged { v in
                if start == nil {
                    guard hypot(v.translation.width, v.translation.height) >= slop else { return }
                    start = (scale, rotation, max(dist(v.location), 1), ang(v.location))
                }
                guard let s = start else { return }
                scale = clamp(s.scale * Double(dist(v.location) / s.dist))
                var r = AngleMath.normalized(s.rotation + ang(v.location) - s.angle)
                for snap in [-180.0, -90, 0, 90, 180] where abs(r - snap) < 4 { r = snap }
                rotation = r
            }
            .updating($active) { _, s, _ in s = true }
            .onEnded { _ in start = nil }
    }
}

/// 多选的整组外框：虚线框 + 四角手柄。拖任意一角：离基准点（开始时外框中心）的远近决定整组大小，
/// 绕它转多少整组转多少，框跟着一起转（初始是竖直的）
struct GroupFrame: View {
    /// 显示用的外框（已含实时变换）
    let box: GroupBox
    /// 缩放、旋转的基准点
    let pivot: CGPoint
    /// 这次拖动开始前外框的角度（吸附到水平 / 竖直用）
    let restAngle: Double
    let onChange: (GroupTransform) -> Void
    let onEnd: () -> Void

    @State private var start: (dist: CGFloat, angle: Double)?
    @GestureState private var active = false
    private let slop: CGFloat = 6

    var body: some View {
        let w = box.size.width, h = box.size.height
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Theme.accent.opacity(0.9), style: StrokeStyle(lineWidth: 1.6, dash: [6, 4]))
                .frame(width: w, height: h)
                .allowsHitTesting(false)
            SelectionFrame.handles(w, h)
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .frame(width: w, height: h)
                .allowsHitTesting(false)
            ForEach(Array(SelectionFrame.corners(w, h).enumerated()), id: \.offset) { _, c in
                Color.clear
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .position(x: c.0, y: c.1)
                    .gesture(handleDrag)
            }
        }
        .frame(width: w, height: h)
        .rotationEffect(.degrees(box.angle))
        .position(box.center)
        .onChange(of: active) { _, on in if !on, start != nil { start = nil; onChange(GroupTransform()) } }
        .accessibilityHidden(true) // 读屏用底栏的缩放 / 旋转按钮
    }

    private func dist(_ p: CGPoint) -> CGFloat { hypot(p.x - pivot.x, p.y - pivot.y) }
    private func ang(_ p: CGPoint) -> Double { atan2(Double(p.y - pivot.y), Double(p.x - pivot.x)) * 180 / .pi }

    private var handleDrag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("canvas"))
            .updating($active) { _, s, _ in s = true }
            .onChanged { v in
                if start == nil {
                    guard hypot(v.translation.width, v.translation.height) >= slop else { return }
                    start = (max(dist(v.location), 1), ang(v.location))
                }
                guard let s = start else { return }
                var rot = AngleMath.normalized(ang(v.location) - s.angle)
                // 只想缩放时手指难免带一点角度：转角很小时不转；整组转到接近水平 / 竖直时吸附
                if abs(rot) < 4 { rot = 0 }
                let total = restAngle + rot
                for snap in [-180.0, -90, 0, 90, 180] where abs(total - snap) < 4 { rot += snap - total }
                onChange(GroupTransform(scale: dist(v.location) / s.dist, rotation: rot))
            }
            .onEnded { _ in
                if start != nil { onEnd() }
                start = nil
            }
    }
}

/// 多选外框里的空白处：按住拖动整组。和拖元素一样有 6pt 起步死区、从越过那一刻算起
struct GroupBodyDrag: View {
    /// 显示用的外框（已含实时变换）
    let box: GroupBox
    let onDrag: (CGSize) -> Void
    let onEnd: () -> Void
    /// 点一下外框里的空白（没拖动）：和点纸面空白一样退出多选。
    /// 全选后外框几乎盖满整页，不接这个的话纸面上大部分空白点了都没反应，只能找底栏的「完成」
    let onTap: () -> Void
    @State private var anchor: CGSize?
    @GestureState private var active = false

    var body: some View {
        Color.clear
            .contentShape(Rectangle())
            .frame(width: box.size.width, height: box.size.height)
            .rotationEffect(.degrees(box.angle))
            .position(box.center)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("canvas"))
                    .updating($active) { _, s, _ in s = true }
                    .onChanged { v in
                        let t = v.translation
                        if anchor == nil, hypot(t.width, t.height) >= 6 { anchor = t }
                        guard let a = anchor else { return }
                        onDrag(CGSize(width: t.width - a.width, height: t.height - a.height))
                    }
                    .onEnded { _ in
                        if anchor != nil { onEnd() }
                        anchor = nil
                    }
            )
            // 单指点按（手指一动就不算），和上面的拖动同时识别；双指缩放 / 旋转时不会触发
            .simultaneousGesture(TapGesture().onEnded(onTap))
            .onChange(of: active) { _, on in if !on, anchor != nil { anchor = nil; onDrag(.zero) } }
            .accessibilityHidden(true)
    }
}

struct PageItemContent: View {
    let item: PageItem
    /// 外面套的缩放；抠图贴纸据此让白边在屏幕上粗细不变
    var scale: CGFloat = 1

    var body: some View {
        switch item.kind {
        case .entry:
            if let entry = item.entry { EntryCard(entry: entry, style: CardStyle(variant: item.variant)) }
        case .sticker:
            StickerView(content: item.content, size: 72)
        case .stamp:
            StampView(text: item.content, colorHex: item.styleHex,
                      style: StampStyle(rawValue: item.variant) ?? .rect, date: item.day)
        case .text:
            DecoratedText(text: item.content, inkHex: item.styleHex,
                          frame: TextFrame(rawValue: item.variant) ?? .plain,
                          pen: PenKind(rawValue: item.penRaw) ?? .none, penWeight: item.penWeight,
                          frameWeight: item.frameWeight, outlineWidth: item.outlineWidth, outlineHex: item.outlineHex)
        case .tape:
            WashiTape(colorHex: item.styleHex, pattern: TapePattern(rawValue: item.content) ?? .stripe)
                .frame(width: 130, height: 28)
        case .image:
            UserStickerImage(uidString: item.content, size: 120, scale: scale)
        case .total:
            DayTotalBadge(day: item.day, style: TotalStyle(rawValue: item.variant) ?? .hand)
        }
    }
}

/// 贴在页面上的账目卡片
struct EntryCard: View {
    let entry: LedgerEntry
    var style: CardStyle = .note

    var body: some View {
        let c = entry.category
        EntryCardFace(name: c?.name ?? "未分类", icon: c?.icon ?? CategoryIcons.fallback,
                      iconHex: c?.colorHex ?? Theme.uncategorizedHex,
                      cardHex: c?.cardColorHex ?? Theme.uncategorizedHex,
                      note: entry.note,
                      amount: Money.format(entry.amountCents, sign: entry.kind, currency: entry.currencyCode),
                      amountColor: Theme.color(for: entry.kind), style: style) {
            BaseAmountHint(entry: entry, size: 10)
        }
    }
}

/// 账目卡片的外观（手账页、样式面板和分类设置里的预览共用）。内容（分类、备注、金额）各样式一样，换的是纸张和装饰
struct EntryCardFace<Extra: View>: View {
    let name: String
    let icon: String
    let iconHex: String
    /// 卡片底色，胶带同色
    let cardHex: String
    let note: String
    let amount: String
    let amountColor: Color
    var style: CardStyle = .note
    @ViewBuilder var extra: () -> Extra

    private var deep: Color { Theme.deep(cardHex) }

    var body: some View {
        switch style {
        case .note: noteCard
        case .receipt: receiptCard
        case .ticket: ticketCard
        case .tag: tagCard
        case .clip: clipCard
        case .sticker: stickerCard
        }
    }

    private func header(_ iconSize: CGFloat = 24, _ font: CGFloat = 14) -> some View {
        HStack(spacing: 5) {
            CategoryIcon(icon: icon, colorHex: iconHex, size: iconSize)
            Text(name).font(Theme.handBold(font))
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private var noteText: some View {
        if !note.isEmpty {
            Text(note)
                .font(Theme.hand(12))
                .foregroundStyle(Theme.ink.opacity(0.75))
                .lineLimit(2)
        }
    }

    private func amountText(_ size: CGFloat = 20) -> some View {
        Text(amount)
            .font(Theme.handBold(size))
            .foregroundStyle(amountColor)
            .minimumScaleFactor(0.6)
            .lineLimit(1)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 4) {
            header()
            noteText
            amountText()
            extra()
        }
        .foregroundStyle(Theme.ink)
    }

    /// 浅色底：白纸上叠一层卡片色
    private var paper: some View { Color.white.overlay(Color(hex: cardHex).opacity(0.32)) }

    // 便签：纸胶带贴在顶上。底色深一些、四周淡描边 + 四周阴影，不然左边和上边会和纸面融在一起
    private var noteCard: some View {
        content
            .padding(.horizontal, 10)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .frame(width: 136, alignment: .leading)
            .background(paper)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(deep.opacity(0.28), lineWidth: 0.8))
            .shadow(color: .black.opacity(0.12), radius: 2.5, x: 0, y: 1.5)
            .padding(.top, 7) // 给顶上的胶带留位置，让胶带算在卡片自身大小里（选中框能完整框住）
            .overlay(alignment: .top) {
                WashiTape(colorHex: cardHex, pattern: .plain)
                    .frame(width: 46, height: 14)
                    .rotationEffect(.degrees(-6))
            }
    }

    // 小票：白纸、顶上一条卡片色、虚线分隔、金额靠右，下沿撕成锯齿
    private var receiptCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            header(20, 13)
            noteText
            Line().stroke(Theme.inkSoft.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 3])).frame(height: 1)
            HStack(alignment: .firstTextBaseline) {
                Text("金额").font(Theme.hand(11)).foregroundStyle(Theme.inkSoft)
                Spacer(minLength: 4)
                amountText(19)
            }
            extra()
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 10)
        .padding(.top, 11)
        .padding(.bottom, 13)
        .frame(width: 136, alignment: .leading)
        .background(alignment: .top) {
            ReceiptShape().fill(Color(hex: "#FFFEFA"))
                .overlay(alignment: .top) { Rectangle().fill(Color(hex: cardHex)).frame(height: 4) }
                .clipShape(ReceiptShape())
        }
        .shadow(color: .black.opacity(0.13), radius: 2.5, x: 0, y: 1.5)
    }

    // 票根：右边一截副券印分类图标，中间一条打孔虚线，上下各一个半圆缺口
    private var ticketCard: some View {
        let stub: CGFloat = 34, w: CGFloat = 150
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(Theme.handBold(14)).lineLimit(1)
                noteText
                amountText()
                extra()
            }
            .foregroundStyle(Theme.ink)
            .padding(.leading, 11)
            .padding(.trailing, 6)
            .padding(.vertical, 10)
            .frame(width: w - stub, alignment: .leading)
            CategoryIcon(icon: icon, colorHex: iconHex, size: 22)
                .frame(width: stub)
        }
        .frame(width: w)
        // 打孔虚线放在 overlay 里，高度跟着卡片走；放进 HStack 的话竖线没有固有高度，会把卡片撑满整页
        .overlay(alignment: .leading) {
            Line(vertical: true).stroke(deep.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .frame(width: 1)
                .padding(.vertical, 7)
                .offset(x: w - stub - 0.5)
        }
        .background(ZStack {
            CardTicketShape(notchX: w - stub).fill(.white)
            CardTicketShape(notchX: w - stub).fill(Color(hex: cardHex).opacity(0.5))
        })
        .overlay(CardTicketShape(notchX: w - stub).stroke(deep.opacity(0.3), lineWidth: 0.8))
        .shadow(color: .black.opacity(0.12), radius: 2.5, x: 0, y: 1.5)
    }

    // 吊牌：左边尖头、打个孔穿一根绳
    private var tagCard: some View {
        let point: CGFloat = 18
        return content
            .padding(.leading, point + 6)
            .padding(.trailing, 10)
            .padding(.vertical, 10)
            .frame(width: 150, alignment: .leading)
            .background(ZStack {
                CardTagShape(point: point).fill(.white)
                CardTagShape(point: point).fill(Color(hex: cardHex).opacity(0.45))
            })
            .overlay(CardTagShape(point: point).stroke(deep.opacity(0.35), lineWidth: 0.8))
            .overlay(alignment: .leading) {
                Circle().fill(Theme.paper)
                    .overlay(Circle().stroke(deep.opacity(0.5), lineWidth: 1))
                    .frame(width: 7, height: 7)
                    .padding(.leading, 9)
            }
            .shadow(color: .black.opacity(0.12), radius: 2.5, x: 0, y: 1.5)
            .padding(.leading, 16) // 绳子在卡片左边，算进卡片大小里
            .overlay(alignment: .leading) {
                Path { p in
                    p.move(to: CGPoint(x: 28.5, y: 0))
                    p.addCurve(to: CGPoint(x: 1, y: -16), control1: CGPoint(x: 16, y: -2), control2: CGPoint(x: 8, y: -20))
                }
                .stroke(Color(hex: "#B08D57"), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                .frame(width: 30, height: 1)
            }
    }

    // 回形针：横线信纸，左上角别一个回形针
    private var clipCard: some View {
        content
            .padding(.leading, 15)
            .padding(.trailing, 10)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .frame(width: 136, alignment: .leading)
            .background(Color(hex: "#FFFEFA").overlay(RuledLines()).overlay(alignment: .top) {
                Rectangle().fill(Color(hex: cardHex).opacity(0.55)).frame(height: 5)
            })
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(deep.opacity(0.22), lineWidth: 0.8))
            .shadow(color: .black.opacity(0.12), radius: 2.5, x: 0, y: 1.5)
            .padding(.top, 10)
            .overlay(alignment: .topTrailing) {
                PaperClip()
                    .rotationEffect(.degrees(8))
                    .padding(.trailing, 16)
            }
    }

    // 贴纸：圆角、粗白边、颜色更饱满
    private var stickerCard: some View {
        content
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .frame(width: 140, alignment: .leading)
            .background(Color.white.overlay(Color(hex: cardHex).opacity(0.55)))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.white, lineWidth: 4))
            .shadow(color: .black.opacity(0.16), radius: 3, x: 0, y: 2)
    }
}

private struct Line: Shape {
    var vertical = false
    func path(in r: CGRect) -> Path {
        Path {
            if vertical { $0.move(to: CGPoint(x: r.midX, y: 0)); $0.addLine(to: CGPoint(x: r.midX, y: r.maxY)) }
            else { $0.move(to: CGPoint(x: 0, y: r.midY)); $0.addLine(to: CGPoint(x: r.maxX, y: r.midY)) }
        }
    }
}

extension EntryCardFace where Extra == EmptyView {
    init(name: String, icon: String, iconHex: String, cardHex: String,
         note: String, amount: String, amountColor: Color, style: CardStyle = .note) {
        self.init(name: name, icon: icon, iconHex: iconHex, cardHex: cardHex,
                  note: note, amount: amount, amountColor: amountColor, style: style) { EmptyView() }
    }
}

// MARK: - 本期预算提示

struct PeriodBudgetHint: View {
    let period: Period
    @Query private var spent: [LedgerEntry]
    @Query(sort: \MonthBudget.monthKey, order: .reverse) private var budgets: [MonthBudget]

    init(day: Date, startDay: Int) {
        let period = Period.containing(day, startDay: startDay)
        self.period = period
        let start = period.start
        let end = period.end
        let expense = EntryKind.expense.rawValue
        _spent = Query(filter: #Predicate<LedgerEntry> {
            $0.date >= start && $0.date < end && $0.kindRaw == expense
        })
    }

    var body: some View {
        let total = spent.reduce(0) { $0 + $1.baseCents }
        let noun = period.noun
        if let budget = BudgetCalc.budget(for: period.key, in: budgets) {
            let remain = budget - total
            if remain < 0 {
                Text("\(noun)超支 \(Money.format(-remain))").foregroundStyle(Theme.expense)
            } else if let days = period.daysLeft() {
                Text("\(noun)剩 \(Money.format(remain)) · 日均 \(Money.format(remain / days))")
                    .foregroundStyle(Theme.inkSoft)
            } else {
                Text("\(noun)剩 \(Money.format(remain))").foregroundStyle(Theme.inkSoft)
            }
        } else {
            Text("\(noun)已花 \(Money.format(total))").foregroundStyle(Theme.inkSoft)
        }
    }
}


// MARK: - 角度

/// 系统双指手势读数的入口：两指捏到几乎重合时，RotateGesture / MagnifyGesture 会报出 NaN（真机崩溃日志里
/// 选中贴纸的角度是 NaN，底栏 Int(NaN) 直接闪退）。读不出有效值的这一下当作「没转 / 没缩放」，NaN 不进数据
enum GestureReading {
    static func rotation(_ a: Angle) -> Angle { a.degrees.isFinite ? a : .zero }
    static func magnification(_ m: CGFloat) -> CGFloat { m.isFinite && m > 0 ? m : 1 }
}

enum AngleMath {
    /// 角度统一换算到 (-180, 180]
    static func normalized(_ deg: Double) -> Double {
        var d = deg.truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 }
        if d <= -180 { d += 360 }
        return d
    }
}

/// 页面底：纸纹，或照片纸（原图铺满；主体 / 明信片放在纸纹中间）。永远在所有卡片、贴纸下面
struct PageBackground: View {
    let paper: PaperKind
    let photo: PagePaper?

    var body: some View {
        let mode = photo?.photoMode
        let img = photo.flatMap { p in p.photo.flatMap { PaperPhotoCache.image(p.persistentModelID, $0) } }
        ZStack {
            if mode == .original, let img {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                PaperView(kind: paper)
                if let img, let mode {
                    Image(uiImage: img).resizable().scaledToFit()
                        .padding(mode == .postcard ? 34 : 20)
                        .rotationEffect(.degrees(mode == .postcard ? -3 : 0))
                }
            }
        }
    }
}

/// 照片纸解码缓存（按页面 + 数据大小区分，换了照片自然失效）
enum PaperPhotoCache {
    private static let cache = NSCache<NSString, UIImage>()
    static func image(_ id: PersistentIdentifier, _ data: Data) -> UIImage? {
        let key = "\(id.hashValue)-\(data.count)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let img = UIImage(data: data) else { return nil }
        cache.setObject(img, forKey: key)
        return img
    }
}


