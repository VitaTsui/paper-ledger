import SwiftUI
import SwiftData
import Photos

// MARK: - 导出图片：一页，或几页手动拼成一张（上下左右随便接，日期不用连续）

/// 拼图里的一格（列, 行）。当前页在 (0, 0)，往左 / 上是负数
struct ExportCell: Hashable, Comparable, Identifiable {
    var col: Int
    var row: Int
    var id: Self { self }
    static func < (a: Self, b: Self) -> Bool { (a.row, a.col) < (b.row, b.col) }
    var neighbors: [ExportCell] {
        [ExportCell(col: col - 1, row: row), ExportCell(col: col + 1, row: row),
         ExportCell(col: col, row: row - 1), ExportCell(col: col, row: row + 1)]
    }
}

/// 印在导出图上的日期：位置是页内比例（中心点），大小和角度可调
struct DateMark: Equatable {
    var x: Double = 0.22
    var y: Double = 0.06
    var scale: Double = 1
    var rotation: Double = 0
    static let scaleRange = 0.4...4.0
    static func clamp(_ s: Double) -> Double { min(max(s, scaleRange.lowerBound), scaleRange.upperBound) }
}

/// 印日期的内容：公历月日总有；「周几」、农历日（只取日，如「初四」「廿三」）可选
struct DateMarkStyle: Equatable {
    var weekday = false
    var lunar = false
}

/// 农历日名：初一…初十、十一…十九、二十、廿一…廿九、三十
enum LunarDay {
    private static let calendar = Calendar(identifier: .chinese)
    private static let digits = ["", "一", "二", "三", "四", "五", "六", "七", "八", "九", "十"]

    static func name(_ date: Date) -> String {
        name(day: calendar.component(.day, from: date))
    }

    static func name(day d: Int) -> String {
        switch d {
        case 1...10: return "初" + digits[d]
        case 11...19: return "十" + digits[d - 10]
        case 20: return "二十"
        case 21...29: return "廿" + digits[d - 20]
        case 30: return "三十"
        default: return ""
        }
    }
}

/// 日历版面顶上的一条：账期标题 + 每列是周几
struct CalendarHeader: Equatable {
    var title: String
    var weekdays: [String]
}

/// 拼好的版面：哪一格放哪一天，每页的日期印在哪
struct ExportLayout: Equatable {
    var pages: [ExportCell: Date]
    /// 日历版面才有：整张图顶上多一条标题和周几
    var header: CalendarHeader?
    /// 每页都印上自己的日期；默认不印，要的时候点「印日期」打开
    var showDates = false
    /// 日期后面带不带「周几」、农历日
    var dateStyle = DateMarkStyle()
    /// 每页日期的摆法；没调过的用默认（左上角）
    var marks: [ExportCell: DateMark] = [:]

    func mark(_ c: ExportCell) -> DateMark { marks[c] ?? DateMark() }
    mutating func remove(_ c: ExportCell) {
        pages[c] = nil
        marks[c] = nil
    }

    var minCol: Int { pages.keys.map(\.col).min() ?? 0 }
    var minRow: Int { pages.keys.map(\.row).min() ?? 0 }
    var cols: Int { (pages.keys.map(\.col).max() ?? 0) - minCol + 1 }
    var rows: Int { (pages.keys.map(\.row).max() ?? 0) - minRow + 1 }
    /// 从上到下、从左到右（后面的贴纸压在前面的上面）
    var cells: [ExportCell] { pages.keys.sorted() }
    /// 能加页的空格：紧挨着已有页的上下左右
    var addable: [ExportCell] {
        Set(pages.keys.flatMap(\.neighbors)).subtracting(pages.keys).sorted()
    }

    /// 顶上标题条的高度：按一页的宽度算，导出图和面板里的缩略图比例一致
    func headerHeight(page: CGSize) -> CGFloat { header == nil ? 0 : (page.width * 0.42).rounded() }

    /// 某一格在整张图里的左上角
    func origin(_ c: ExportCell, page: CGSize) -> CGPoint {
        CGPoint(x: CGFloat(c.col - minCol) * page.width,
                y: headerHeight(page: page) + CGFloat(c.row - minRow) * page.height)
    }
    func size(page: CGSize) -> CGSize {
        CGSize(width: CGFloat(cols) * page.width, height: headerHeight(page: page) + CGFloat(rows) * page.height)
    }

    /// 日历版面：账期里的每一天放在日历上对应的位置——7 列是周几（按系统设置的一周第一天），
    /// 一行一周；账期前后凑不满一周的格子空着
    static func calendar(_ p: Period, firstWeekday: Int = Calendar.current.firstWeekday) -> ExportLayout {
        let cal = Calendar.current
        let lead = (cal.component(.weekday, from: p.start) - firstWeekday + 7) % 7
        var pages: [ExportCell: Date] = [:]
        var day = p.start.startOfDay, n = lead
        while day < p.end {
            pages[ExportCell(col: n % 7, row: n / 7)] = day
            day = day.adding(days: 1)
            n += 1
        }
        let names = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let first = firstWeekday - 1
        let title = p.subtitle.map { "\($0)  \(p.title)" } ?? p.title
        return ExportLayout(pages: pages, header: CalendarHeader(title: title, weekdays: Array(names[first...] + names[..<first])))
    }
}

enum PageExport {
    /// 导出清晰度：一页按 3 倍；拼得大了整体降一点——最长边不超过 16000 像素、总像素不超过 4000 万，
    /// 否则几十页的大图光位图就要好几百 MB，手机内存撑不住
    static func scale(for size: CGSize) -> CGFloat {
        let side = max(size.width, size.height, 1)
        let area = max(size.width * size.height, 1)
        return min(3, 16_000 / side, (40_000_000 / area).squareRoot())
    }

    @MainActor
    static func render(_ layout: ExportLayout, page: CGSize, context: ModelContext) -> UIImage? {
        guard !layout.pages.isEmpty, page.width > 0, page.height > 0 else { return nil }
        let r = ImageRenderer(content: ExportCollage(layout: layout, page: page).environment(\.modelContext, context))
        r.scale = scale(for: layout.size(page: page))
        return r.uiImage
    }

    /// 写成临时 PNG，给「分享」「存到相册」用
    static func writePNG(_ image: UIImage, name: String) -> URL? {
        guard let data = image.pngData() else { return nil }
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(name + ".png")
        do { try data.write(to: url, options: .atomic) } catch { return nil }
        return url
    }

    static func fileName(_ layout: ExportLayout) -> String {
        if let h = layout.header { return "纸上账本 \(h.title) 日历" }
        let days = layout.cells.compactMap { layout.pages[$0] }
        guard let f = days.first else { return "纸上账本" }
        return days.count == 1 ? "纸上账本 \(Fmt.string(f, "yyyy-MM-dd"))"
            : "纸上账本 \(Fmt.string(f, "yyyy-MM-dd")) 等\(days.count)页"
    }
}

/// 拼好的整张图：页与页紧挨着，没有分隔线，纸纹直接接上；没放页的空格是桌面底色。
/// 和手账页一样分两层画（先所有纸，再所有贴纸），伸出页边的贴纸会盖到相邻那页上；
/// 伸到空格或整张图外面的部分裁掉
struct ExportCollage: View {
    let layout: ExportLayout
    let page: CGSize

    var body: some View {
        let total = layout.size(page: page)
        ZStack(alignment: .topLeading) {
            Theme.desk
            if let h = layout.header {
                CalendarHeaderView(header: h, page: page)
                    .frame(width: total.width, height: layout.headerHeight(page: page))
            }
            ForEach(layout.cells, id: \.self) { c in
                ExportPaper(day: layout.pages[c]!)
                    .frame(width: page.width, height: page.height).clipped()
                    .offset(x: layout.origin(c, page: page).x, y: layout.origin(c, page: page).y)
            }
            ZStack(alignment: .topLeading) {
                ForEach(layout.cells, id: \.self) { c in
                    ExportItems(day: layout.pages[c]!, size: page)
                        .offset(x: layout.origin(c, page: page).x, y: layout.origin(c, page: page).y)
                }
                // 日期压在最上面
                if layout.showDates {
                    ForEach(layout.cells, id: \.self) { c in
                        let o = layout.origin(c, page: page), m = layout.mark(c)
                        DateMarkView(day: layout.pages[c]!, mark: m, style: layout.dateStyle)
                            .position(x: o.x + m.x * page.width, y: o.y + m.y * page.height)
                    }
                }
            }
            .frame(width: total.width, height: total.height, alignment: .topLeading)
            .mask(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    ForEach(layout.cells, id: \.self) { c in
                        Rectangle().frame(width: page.width, height: page.height)
                            .offset(x: layout.origin(c, page: page).x, y: layout.origin(c, page: page).y)
                    }
                }
                .frame(width: total.width, height: total.height, alignment: .topLeading)
            }
        }
        .frame(width: total.width, height: total.height, alignment: .topLeading)
        .clipped()
    }
}

/// 日历顶上的标题条：大字账期标题，下面每一列对着这一列的周几
struct CalendarHeaderView: View {
    let header: CalendarHeader
    let page: CGSize

    var body: some View {
        VStack(spacing: page.width * 0.03) {
            Text(header.title).font(Theme.handBold(page.width * 0.17)).foregroundStyle(Theme.ink)
                .lineLimit(1).minimumScaleFactor(0.5)
            HStack(spacing: 0) {
                ForEach(Array(header.weekdays.enumerated()), id: \.offset) { _, w in
                    Text(w).font(Theme.hand(page.width * 0.09)).foregroundStyle(Theme.inkSoft)
                        .frame(width: page.width)
                }
            }
        }
        .padding(.bottom, page.width * 0.03)
        .frame(maxHeight: .infinity, alignment: .bottom)
    }
}

/// 印在页上的日期：手写体「12月23日 周三 初四」（周几、农历日可关）
struct DateMarkView: View {
    let day: Date
    var mark = DateMark()
    var style = DateMarkStyle()

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            // 默认字号：0.8.22 的 26 / 16 按「缩小」按钮（每次 ÷1.15）缩三次 ≈ 17 / 10
            Text(Fmt.string(day, "M月d日")).font(Theme.handBold(17))
            if style.weekday {
                Text(Fmt.string(day, "EEE")).font(Theme.hand(10)).foregroundStyle(Theme.inkSoft)
            }
            if style.lunar {
                Text(LunarDay.name(day)).font(Theme.hand(10)).foregroundStyle(Theme.inkSoft)
            }
        }
        .foregroundStyle(Theme.ink)
        .fixedSize()
        .padding(6)
        .scaleEffect(CGFloat(mark.scale))
        .rotationEffect(.degrees(mark.rotation))
    }
}

/// 一页的纸（不带「这一页还是空白的」提示）
struct ExportPaper: View {
    @Query private var papers: [PagePaper]
    @AppStorage(PaperKind.defaultKey) private var defaultPaperRaw = PaperKind.dot.rawValue

    init(day: Date) {
        let start = day.startOfDay
        _papers = Query(filter: #Predicate<PagePaper> { $0.day == start })
    }

    var body: some View {
        let kind = papers.first.flatMap { PaperKind(rawValue: $0.paperRaw) } ?? PaperKind(rawValue: defaultPaperRaw) ?? .dot
        PageBackground(paper: kind, photo: papers.first)
    }
}

/// 一页的贴纸和卡片，摆法和 CanvasItemView 一致（位置、缩放、旋转、翻转），只是不带手势和选中框
struct ExportItems: View {
    let size: CGSize
    @Query private var items: [PageItem]

    init(day: Date, size: CGSize) {
        self.size = size
        let start = day.startOfDay
        _items = Query(filter: #Predicate<PageItem> { $0.day == start }, sort: \PageItem.z)
    }

    var body: some View {
        ZStack {
            ForEach(items, id: \.uid) { item in
                PageItemContent(item: item, scale: item.scale)
                    .scaleEffect(x: item.flipX ? -1 : 1, y: item.flipY ? -1 : 1)
                    .padding(8)
                    .scaleEffect(item.scale)
                    .rotationEffect(.degrees(item.rotation))
                    .position(x: item.x * size.width, y: item.y * size.height)
            }
        }
        .frame(width: size.width, height: size.height)
    }
}

// MARK: - 导出面板

/// 两种版面：
/// - 自由拼：一开始只有当前这页，直接导出就是单页；点四周的「+」在上下左右拼别的日期，点某一页换日期或移除
/// - 日历：一个账期里每天一页，按日历的位置排好（7 列是周几，一行一周），顶上印账期标题和周几
struct ExportSheet: View {
    enum Mode: Hashable, CaseIterable {
        case free, calendar
        var title: String { self == .free ? "自由拼" : "日历" }
    }

    let day: Date
    /// 屏幕上一页纸的大小：导出按它排版，元素的位置比例和屏幕上一模一样
    let page: CGSize
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var mode = Mode.free
    @State private var free: ExportLayout
    @State private var cal: ExportLayout
    @State private var calPeriod: Period
    /// 选日期：加到这一格 / 换这一格
    @State private var picking: ExportCell?
    @State private var acting: ExportCell?
    @State private var removing: ExportCell?
    @State private var image: UIImage?
    @State private var file: URL?
    /// 存相册的结果，浮在面板中间显示一会儿
    @State private var toast: ExportToast?
    @State private var editingMark: ExportCell?
    @State private var zooming = false

    init(day: Date, page: CGSize) {
        self.day = day
        self.page = page
        _free = State(initialValue: ExportLayout(pages: [ExportCell(col: 0, row: 0): day.startOfDay]))
        let p = Period.containing(day)
        _calPeriod = State(initialValue: p)
        _cal = State(initialValue: .calendar(p))
    }

    /// 当前模式的版面；两种模式各留各的，来回切不丢
    private var layout: ExportLayout {
        get { mode == .free ? free : cal }
        nonmutating set { if mode == .free { free = newValue } else { cal = newValue } }
    }
    private var layoutBinding: Binding<ExportLayout> { Binding(get: { layout }, set: { layout = $0 }) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                PaperSegmented(selection: $mode, title: \.title)
                    .padding(.horizontal, 16)
                if mode == .calendar {
                    PeriodSwitcher(period: $calPeriod).padding(.horizontal, 12)
                }
                HStack(spacing: 10) {
                    Button { layout.showDates.toggle() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: layout.showDates ? "checkmark.square.fill" : "square")
                                .foregroundStyle(layout.showDates ? Theme.accent : Theme.inkSoft)
                            Text("印日期")
                        }
                        .font(Theme.hand(14))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Theme.paper, in: Capsule())
                    }
                    .accessibilityLabel("印日期")
                    .accessibilityValue(layout.showDates ? "开" : "关")
                    if layout.showDates {
                        toggleChip("周几", layoutBinding.dateStyle.weekday)
                        toggleChip("农历", layoutBinding.dateStyle.lunar)
                    }
                    Spacer(minLength: 0)
                    Button { zooming = true } label: {
                        HStack(spacing: 4) {
                            DoodleIcon(.zoomIn, size: 16)
                            Text("预览")
                        }
                        .font(Theme.hand(14))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Theme.paper, in: Capsule())
                    }
                    .disabled(image == nil)
                    .accessibilityLabel("放大预览")
                }
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 16)
                Text(hint)
                    .font(Theme.hand(12)).foregroundStyle(Theme.inkSoft)
                board
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 12)

                ExportButtons(file: file, image: image) { toast = $0 }

                Group {
                    if let image {
                        Text(verbatim: "\(layout.pages.count) 页 · \(Int(image.size.width * image.scale))×\(Int(image.size.height * image.scale))")
                    } else { Text(" ") }
                }
                .font(Theme.hand(12)).foregroundStyle(Theme.inkSoft)
                .accessibilityIdentifier("exportStatus")
            }
            .padding(.vertical, 12)
            .background(Theme.desk.ignoresSafeArea())
            .navigationTitle("导出图片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }.font(Theme.hand(15)).foregroundStyle(Theme.ink)
                }
            }
            .exportToast($toast)
            .fullScreenCover(isPresented: $zooming) {
                if let image { ZoomPreview(image: image) }
            }
            .sheet(item: $editingMark) { c in
                if let d = layout.pages[c] {
                    DateMarkEditor(day: d, page: page, mark: layout.mark(c), style: layout.dateStyle) { m, all in
                        if all { for k in layout.pages.keys { layout.marks[k] = m } } else { layout.marks[c] = m }
                    }
                }
            }
            .sheet(item: $picking) { cell in
                CalendarSheet(day: layout.pages[cell] ?? day, todayLabel: "选今天") { d in
                    layout.pages[cell] = d.startOfDay
                }
            }
            // 点页面：纸质风格的操作菜单（和 App 里其他确认框一样）
            .paperActions(Binding(get: { acting != nil }, set: { if !$0 { acting = nil } }),
                          title: acting.flatMap { layout.pages[$0] }.map { Fmt.string($0, "M月d日") } ?? "",
                          actions: pageActions)
            // 右上角 ×：移除前确认一下
            .paperConfirm(Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                          title: "移除这一页？",
                          message: "只是不放进这张图，手账里的内容不受影响。",
                          confirmTitle: "移除") {
                if let c = removing { layout.remove(c) }
            }
            .task(id: layout) { await renderNow() }
            // 换账期：重新排日历，印日期的开关保留
            .onChange(of: calPeriod) { _, p in
                var l = ExportLayout.calendar(p)
                l.showDates = cal.showDates
                l.dateStyle = cal.dateStyle
                cal = l
            }
        }
    }

    private var hint: String {
        switch (mode, layout.showDates) {
        case (.free, true): "点 + 在上下左右拼一页；点页面换日期、调日期位置或移除"
        case (.free, false): "点 + 在上下左右拼一页；点页面换日期或移除"
        case (.calendar, true): "账期里每天一页，按日历排好；点页面调日期位置"
        case (.calendar, false): "账期里每天一页，按日历排好"
        }
    }

    /// 印日期的附加内容开关：小一号的胶囊，开着时主题色描边
    private func toggleChip(_ title: String, _ on: Binding<Bool>) -> some View {
        Button { on.wrappedValue.toggle() } label: {
            HStack(spacing: 3) {
                Image(systemName: on.wrappedValue ? "checkmark" : "plus").font(.system(size: 10, weight: .bold))
                Text(title)
            }
            .font(Theme.hand(13))
            .foregroundStyle(on.wrappedValue ? Theme.accent : Theme.inkSoft)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(Theme.paper, in: Capsule())
            .overlay(Capsule().stroke(on.wrappedValue ? Theme.accent.opacity(0.6) : .clear, lineWidth: 1))
        }
        .accessibilityLabel(title)
        .accessibilityValue(on.wrappedValue ? "开" : "关")
    }

    private var pageActions: [PaperAction] {
        guard let c = acting else { return [] }
        return actions(for: c)
    }

    /// 日历版面的日期是排好的，不能换、不能移除，只能调日期位置
    private func actions(for c: ExportCell) -> [PaperAction] {
        var out: [PaperAction] = []
        if mode == .free { out.append(PaperAction(title: "换一天") { picking = c }) }
        if layout.showDates { out.append(PaperAction(title: "调日期位置") { editingMark = c }) }
        if mode == .free, layout.pages.count > 1 {
            out.append(PaperAction(title: "移除这一页", destructive: true) { layout.remove(c) })
        }
        return out
    }

    /// 拼图版面：整张图缩小显示；自由拼时外面多留一圈放「+」
    private var board: some View {
        GeometryReader { geo in
            let addable = mode == .free ? layout.addable : []
            let ring: CGFloat = mode == .free ? 1 : 0
            let total = layout.size(page: page)
            let k = min(geo.size.width / (total.width + 2 * ring * page.width),
                        geo.size.height / (total.height + 2 * ring * page.height))
            let ox = (geo.size.width - total.width * k) / 2, oy = (geo.size.height - total.height * k) / 2
            let cw = page.width * k, ch = page.height * k
            let frame = { (c: ExportCell) in
                let o = layout.origin(c, page: page)
                return CGRect(x: ox + o.x * k, y: oy + o.y * k, width: cw, height: ch)
            }
            ZStack(alignment: .topLeading) {
                ExportCollage(layout: layout, page: page)
                    .scaleEffect(k, anchor: .topLeading)
                    .frame(width: total.width * k, height: total.height * k, alignment: .topLeading)
                    .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
                    .offset(x: ox, y: oy)
                    .allowsHitTesting(false)
                ForEach(layout.cells, id: \.self) { c in
                    let f = frame(c)
                    Button { if !actions(for: c).isEmpty { acting = c } } label: {
                        Text(Fmt.string(layout.pages[c]!, mode == .free ? "M月d日" : "d"))
                            .font(Theme.hand(11)).foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.black.opacity(0.4), in: Capsule())
                            .padding(4)
                            .frame(width: f.width, height: f.height, alignment: .topLeading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("拼图页 \(Fmt.string(layout.pages[c]!, "M月d日"))")
                    .accessibilityIdentifier("exportPage_\(c.col)_\(c.row)")
                    .offset(x: f.minX, y: f.minY)
                }
                ForEach(addable, id: \.self) { c in
                    let f = frame(c).insetBy(dx: 4, dy: 4)
                    Button { picking = c } label: {
                        DoodleIcon(.plus, size: min(f.width, f.height) * 0.3)
                            .foregroundStyle(Theme.accent)
                            .frame(width: f.width, height: f.height)
                            .background(Theme.paper.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8)
                                .stroke(Theme.accent.opacity(0.5), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3])))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("在这里拼一页")
                    .accessibilityIdentifier("exportAdd_\(c.col)_\(c.row)")
                    .offset(x: f.minX, y: f.minY)
                }
                // 每页右上角一个醒目的移除按钮，压在「+」上面（只剩一页时不显示）
                if mode == .free, layout.pages.count > 1 {
                    ForEach(layout.cells, id: \.self) { c in
                        let f = frame(c)
                        Button { removing = c } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 22, height: 22)
                                .background(Theme.expense, in: Circle())
                                .overlay(Circle().stroke(.white, lineWidth: 1.5))
                                .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                                .frame(width: 40, height: 40)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("移除 \(Fmt.string(layout.pages[c]!, "M月d日"))")
                        .accessibilityIdentifier("exportRemove_\(c.col)_\(c.row)")
                        .offset(x: f.maxX - 30, y: f.minY - 10)
                    }
                }
            }
        }
    }

    @MainActor
    private func renderNow() async {
        image = nil
        file = nil
        let current = layout
        // 连着改几下时只画最后一次
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled, let img = PageExport.render(current, page: page, context: context),
              let url = PageExport.writePNG(img, name: PageExport.fileName(current)) else { return }
        image = img
        file = url
    }

}

// MARK: - 导出图片共用：存到相册 / 分享两个按钮，存完浮在面板中间的提示

/// 存相册的结果
struct ExportToast: Equatable { let ok: Bool; let text: String; var id = UUID() }

/// 底部两个按钮：存到相册、分享；图还没画好时分享位置转圈
struct ExportButtons: View {
    let file: URL?
    let image: UIImage?
    let onSaved: (ExportToast) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: save) {
                Label { Text("存到相册") } icon: { DoodleIcon(.photo, size: 18) }
                    .font(Theme.hand(15))
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(Theme.paper, in: Capsule())
            }
            .disabled(file == nil)
            if let file, let image {
                ShareLink(item: file, preview: SharePreview(file.deletingPathExtension().lastPathComponent,
                                                            image: Image(uiImage: image))) {
                    Label { Text("分享") } icon: { DoodleIcon(.export, size: 18) }
                        .font(Theme.hand(15)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Theme.accent, in: Capsule())
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 16)
    }

    private func save() {
        guard let file else { return }
        PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: file, options: nil)
        } completionHandler: { ok, _ in
            Task { @MainActor in
                onSaved(ok ? ExportToast(ok: true, text: "已存到相册") : ExportToast(ok: false, text: "没存上：请在设置里允许添加照片"))
            }
        }
    }
}

extension View {
    /// 存相册的结果浮在中间显示 1.8 秒，带震动反馈
    func exportToast(_ toast: Binding<ExportToast?>) -> some View {
        modifier(ExportToastModifier(toast: toast))
    }
}

private struct ExportToastModifier: ViewModifier {
    @Binding var toast: ExportToast?

    func body(content: Content) -> some View {
        content
            .overlay {
                if let toast {
                    HStack(spacing: 8) {
                        Image(systemName: toast.ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(toast.ok ? Theme.income : Theme.expense)
                        Text(toast.text).font(Theme.hand(16)).foregroundStyle(Theme.ink)
                    }
                    .padding(.horizontal, 18).padding(.vertical, 12)
                    .background(Theme.paper, in: Capsule())
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("exportToast")
                    .allowsHitTesting(false)
                }
            }
            .animation(.snappy(duration: 0.25), value: toast)
            .sensoryFeedback(trigger: toast) { _, t in
                guard let t else { return nil }
                return t.ok ? .success : .error
            }
            .task(id: toast) {
                guard toast != nil else { return }
                try? await Task.sleep(for: .seconds(1.8))
                if !Task.isCancelled { toast = nil }
            }
    }
}

// MARK: - 调日期位置：和页面上的贴纸一样——拖日期挪位置，拖四角缩放、旋转，也可以双指

struct DateMarkEditor: View {
    let day: Date
    let page: CGSize
    var style = DateMarkStyle()
    let onDone: (DateMark, _ applyToAll: Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var mark: DateMark

    init(day: Date, page: CGSize, mark: DateMark, style: DateMarkStyle, onDone: @escaping (DateMark, Bool) -> Void) {
        self.day = day
        self.page = page
        self.style = style
        self.onDone = onDone
        _mark = State(initialValue: mark)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Text("拖日期挪位置，拖四个角缩放、旋转").font(Theme.hand(13)).foregroundStyle(Theme.inkSoft)
                GeometryReader { geo in
                    let k = min(geo.size.width / page.width, geo.size.height / page.height)
                    let frame = CGRect(x: (geo.size.width - page.width * k) / 2, y: (geo.size.height - page.height * k) / 2,
                                       width: page.width * k, height: page.height * k)
                    ZStack(alignment: .topLeading) {
                        // 纸和贴纸只画一次：拖日期时这里的输入不变，不重画（原来每拖一帧整页的贴纸、卡片都重算一遍，卡）
                        DateMarkPage(day: day, page: page, k: k)
                            .equatable()
                            .frame(width: frame.width, height: frame.height)
                            .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
                            .offset(x: frame.minX, y: frame.minY)
                        DateMarkHandle(day: day, style: style, page: frame, k: k, mark: $mark)
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                    .coordinateSpace(.named("canvas"))
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("dateMarkCanvas")
                    .accessibilityValue("位置\(Int(mark.x * 100)),\(Int(mark.y * 100)) 大小\(Int((mark.scale * 100).rounded())) 角度\(Int(mark.rotation))")
                }
                .padding(.horizontal, 16)

                HStack(spacing: 10) {
                    smallButton("缩小") { mark.scale = DateMark.clamp(mark.scale / 1.15) }
                    smallButton("放大") { mark.scale = DateMark.clamp(mark.scale * 1.15) }
                    smallButton("左转") { mark.rotation = AngleMath.normalized(mark.rotation - 15) }
                    smallButton("右转") { mark.rotation = AngleMath.normalized(mark.rotation + 15) }
                    smallButton("还原") { mark = DateMark() }
                }
                Button {
                    onDone(mark, true)
                    dismiss()
                } label: {
                    Text("所有页都用这个位置").font(Theme.hand(14)).foregroundStyle(Theme.accent)
                }
            }
            .padding(.vertical, 12)
            .background(Theme.desk.ignoresSafeArea())
            .navigationTitle(Fmt.string(day, "M月d日") + " 的日期")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.font(Theme.hand(15)).foregroundStyle(Theme.ink)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { onDone(mark, false); dismiss() }.font(Theme.handBold(15)).foregroundStyle(Theme.accent)
                }
            }
        }
    }

    private func smallButton(_ t: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(Theme.hand(14)).foregroundStyle(Theme.ink)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Theme.paper, in: Capsule())
        }
    }
}

/// 调日期时底下的那一页（纸 + 贴纸卡片），按 k 缩放。只看日期、尺寸、缩放比：拖日期时不重画
struct DateMarkPage: View, Equatable {
    let day: Date
    let page: CGSize
    let k: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            ExportPaper(day: day).frame(width: page.width, height: page.height).clipped()
            ExportItems(day: day, size: page)
        }
        .frame(width: page.width, height: page.height, alignment: .topLeading)
        .clipped()
        .scaleEffect(k, anchor: .topLeading)
        .frame(width: page.width * k, height: page.height * k, alignment: .topLeading)
    }
}

/// 页上的日期 + 贴纸那样的选中框。画在屏幕坐标里（不跟着页面一起缩放），框的线宽、手柄大小和贴纸一样。
/// 拖日期本身挪位置（起步有 6pt 死区，和贴纸一样不会一按就窜）；拖四角缩放旋转（SelectionFrame）；双指也行
struct DateMarkHandle: View {
    let day: Date
    let style: DateMarkStyle
    /// 页面在画布里的位置（屏幕坐标）
    let page: CGRect
    let k: CGFloat
    @Binding var mark: DateMark
    @State private var drag: CGSize = .zero
    @State private var dragAnchor: CGSize?
    @State private var contentSize: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var twist: Angle = .zero
    private let slop: CGFloat = 6
    private let pad: CGFloat = 8

    private var center: CGPoint {
        CGPoint(x: page.minX + mark.x * page.width + drag.width, y: page.minY + mark.y * page.height + drag.height)
    }
    /// 屏幕上的显示：页面缩放 × 日期自己的大小 × 双指
    private var shown: DateMark {
        var m = mark
        m.scale = DateMark.clamp(mark.scale * Double(pinch)) * Double(k)
        m.rotation = mark.rotation + twist.degrees
        return m
    }

    var body: some View {
        let m = shown
        ZStack(alignment: .topLeading) {
            // 页面上任何地方：双指缩放、旋转（日期字小，不必按在字上）
            Color.clear
                .contentShape(Rectangle())
                .gesture(MagnifyGesture()
                    .updating($pinch) { v, s, _ in s = GestureReading.magnification(v.magnification) }
                    .onEnded { v in mark.scale = DateMark.clamp(mark.scale * GestureReading.magnification(v.magnification)) }
                    .simultaneously(with: RotateGesture()
                        .updating($twist) { v, s, _ in s = GestureReading.rotation(v.rotation) }
                        .onEnded { v in mark.rotation = AngleMath.normalized(mark.rotation + GestureReading.rotation(v.rotation).degrees) }))

            DateMarkView(day: day, mark: DateMark(scale: 1), style: style)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { contentSize = $0 }
                .scaleEffect(CGFloat(m.scale))
                .rotationEffect(.degrees(m.rotation))
                .contentShape(Rectangle().scale(max(1, 44 / max(contentSize.height * CGFloat(m.scale), 1))))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("日期")
                .accessibilityIdentifier("dateMark")
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("canvas"))
                    .onChanged { v in
                        if dragAnchor == nil, hypot(v.translation.width, v.translation.height) >= slop { dragAnchor = v.translation }
                        guard let a = dragAnchor else { return }
                        drag = CGSize(width: v.translation.width - a.width, height: v.translation.height - a.height)
                    }
                    .onEnded { _ in
                        mark.x = min(max(mark.x + drag.width / page.width, 0), 1)
                        mark.y = min(max(mark.y + drag.height / page.height, 0), 1)
                        drag = .zero
                        dragAnchor = nil
                    })
                .position(center)

            if contentSize != .zero {
                SelectionFrame(scale: Binding(get: { mark.scale * Double(k) }, set: { mark.scale = $0 / Double(k) }),
                               rotation: $mark.rotation,
                               boxSize: CGSize(width: contentSize.width * CGFloat(m.scale) + pad * 2,
                                               height: contentSize.height * CGFloat(m.scale) + pad * 2),
                               center: center,
                               clamp: { DateMark.clamp($0 / Double(k)) * Double(k) })
                    .rotationEffect(.degrees(m.rotation))
                    .position(center)
            }
        }
    }
}

// MARK: - 放大预览：看的就是要导出的那张图，双指放大、拖动，双击放大 / 还原

struct ZoomPreview: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZoomableImage(image: image)
            .ignoresSafeArea()
            .background(Color.black.ignoresSafeArea())
            .accessibilityIdentifier("zoomPreview")
            .overlay(alignment: .topLeading) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(.white.opacity(0.18), in: Circle())
                }
                .accessibilityLabel("关闭预览")
                .padding(16)
            }
            .overlay(alignment: .bottom) {
                Text("双指放大，双击放大 / 还原").font(Theme.hand(13)).foregroundStyle(.white.opacity(0.7))
                    .padding(.bottom, 24)
                    .allowsHitTesting(false)
            }
    }
}

/// UIScrollView 做缩放：按原图分辨率显示，放大后不糊；放大时图片始终居中
struct ZoomableImage: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> ZoomScrollView { ZoomScrollView(image: image) }
    func updateUIView(_ v: ZoomScrollView, context: Context) {}

    final class ZoomScrollView: UIScrollView, UIScrollViewDelegate {
        private let imageView = UIImageView()
        private var laidOutFor: CGSize = .zero

        init(image: UIImage) {
            super.init(frame: .zero)
            imageView.image = image
            imageView.contentMode = .scaleAspectFit
            addSubview(imageView)
            delegate = self
            minimumZoomScale = 1
            maximumZoomScale = 10
            showsHorizontalScrollIndicator = false
            showsVerticalScrollIndicator = false
            contentInsetAdjustmentBehavior = .never
            let tap = UITapGestureRecognizer(target: self, action: #selector(doubleTap(_:)))
            tap.numberOfTapsRequired = 2
            addGestureRecognizer(tap)
        }
        required init?(coder: NSCoder) { fatalError() }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.size != laidOutFor, let img = imageView.image, bounds.width > 0 else { return }
            laidOutFor = bounds.size
            zoomScale = 1
            let k = min(bounds.width / img.size.width, bounds.height / img.size.height)
            imageView.frame = CGRect(x: 0, y: 0, width: img.size.width * k, height: img.size.height * k)
            contentSize = imageView.frame.size
            center()
        }

        private func center() {
            let x = max((bounds.width - contentSize.width) / 2, 0)
            let y = max((bounds.height - contentSize.height) / 2, 0)
            contentInset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }
        func scrollViewDidZoom(_ scrollView: UIScrollView) { center() }

        @objc private func doubleTap(_ g: UITapGestureRecognizer) {
            if zoomScale > 1.01 {
                setZoomScale(1, animated: true)
            } else {
                let p = g.location(in: imageView)
                let s: CGFloat = 3
                let size = CGSize(width: bounds.width / s, height: bounds.height / s)
                zoom(to: CGRect(x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height), animated: true)
            }
        }
    }
}
