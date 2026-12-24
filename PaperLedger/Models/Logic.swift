import Foundation
import SwiftData

// MARK: - 日期

extension Date {
    var startOfDay: Date { Calendar.current.startOfDay(for: self) }

    func adding(days: Int) -> Date { Calendar.current.date(byAdding: .day, value: days, to: self)! }
    func adding(months: Int) -> Date { Calendar.current.date(byAdding: .month, value: months, to: self)! }

    var monthKey: Int {
        let c = Calendar.current.dateComponents([.year, .month], from: self)
        return (c.year ?? 0) * 100 + (c.month ?? 0)
    }

    var isToday: Bool { Calendar.current.isDateInToday(self) }
}

enum Fmt {
    private static var cache: [String: DateFormatter] = [:]

    static func string(_ date: Date, _ format: String) -> String {
        let f: DateFormatter
        if let cached = cache[format] {
            f = cached
        } else {
            f = DateFormatter()
            f.locale = Locale(identifier: "zh_CN")
            f.dateFormat = format
            cache[format] = f
        }
        return f.string(from: date)
    }
}

// MARK: - 金额（全部用「分」的整数存，避免浮点误差）

enum Money {
    private static let grouping: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return f
    }()

    /// cents：金额 ×100。currency 不传就是本位币（统计、预算里的数都是本位币）
    static func format(_ cents: Int, sign kind: EntryKind? = nil, currency: String? = nil) -> String {
        let info = CurrencyBook.info(currency ?? CurrencyBook.base)
        let absCents = abs(cents)
        var s: String
        if info.digits == 0 {
            // 日元、韩元这类没有小数的币种，四舍五入到整数显示
            let units = Int((Double(absCents) / 100).rounded())
            s = info.symbol + (grouping.string(from: NSNumber(value: units)) ?? "\(units)")
        } else {
            s = info.symbol + (grouping.string(from: NSNumber(value: absCents / 100)) ?? "\(absCents / 100)")
            let fen = absCents % 100
            if fen != 0 {
                s += fen % 10 == 0 ? ".\(fen / 10)" : String(format: ".%02d", fen)
            }
        }
        switch kind {
        case .expense: return "-" + s
        case .income: return "+" + s
        case nil: return cents < 0 ? "-" + s : s
        }
    }

    /// "12.5" -> 1250
    static func parse(_ text: String) -> Int? {
        guard !text.isEmpty, var value = Decimal(string: text) else { return nil }
        value *= 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 0, .plain)
        return NSDecimalNumber(decimal: rounded).intValue
    }

    /// 1250 -> "12.5"，用于把已有金额放回输入框
    static func plain(_ cents: Int) -> String {
        let fen = cents % 100
        if fen == 0 { return "\(cents / 100)" }
        return fen % 10 == 0 ? "\(cents / 100).\(fen / 10)" : String(format: "%d.%02d", cents / 100, fen)
    }
}

// MARK: - 预算

enum BudgetCalc {
    /// budgets 需按 monthKey 降序。取 <= 该月的最近一次设置；0 视为不设预算
    static func budget(for monthKey: Int, in budgets: [MonthBudget]) -> Int? {
        guard let b = budgets.first(where: { $0.monthKey <= monthKey }), b.amountCents > 0 else { return nil }
        return b.amountCents
    }

}

// MARK: - 账期

/// 记账周期（账期）：从每月「起始日」0 点开始，到下个月同一天 0 点之前结束。
/// 起始日为 1 时就是自然月；设成 17 就是「17 日 ~ 次月 16 日」，可以对齐信用卡账单日。
/// 统计、预算、预算提示都只通过这里取时间范围。
struct Period: Hashable {
    static let startDayKey = "periodStartDay"

    /// 起始日 1...28（29~31 号不是每个月都有，不允许）
    static var startDay: Int {
        let v = UserDefaults.standard.integer(forKey: startDayKey)
        return (1...28).contains(v) ? v : 1
    }

    let start: Date
    var end: Date { start.adding(months: 1) }
    /// 预算按「账期开始的那个月」存：17 日起始时，12/17 ~ 1/16 这期对应 202612
    var key: Int { start.monthKey }
    var startDay: Int { Calendar.current.component(.day, from: start) }

    static func containing(_ date: Date, startDay: Int = Period.startDay) -> Period {
        let cal = Calendar.current
        let c = cal.dateComponents([.year, .month, .day], from: date)
        var startMonth = cal.date(from: DateComponents(year: c.year, month: c.month, day: startDay))!
        if c.day! < startDay { startMonth = startMonth.adding(months: -1) }
        return Period(start: startMonth)
    }

    func shifted(_ months: Int) -> Period { Period(start: start.adding(months: months)) }

    func contains(_ date: Date) -> Bool { date >= start && date < end }

    var isCurrent: Bool { contains(.now) }

    /// 「本月」或「本期」：起始日是 1 号时按自然月说
    var noun: String { startDay == 1 ? "本月" : "本期" }

    var title: String {
        if startDay == 1 { return Fmt.string(start, "yyyy年M月") }
        return Fmt.string(start, "M月d日") + " – " + Fmt.string(end.adding(days: -1), "M月d日")
    }

    /// 起始日不是 1 号时，标题下面补一行年份和说明
    var subtitle: String? {
        startDay == 1 ? nil : Fmt.string(start, "yyyy年M月") + "账期"
    }

    /// 当前账期里含今天还剩几天；不是当前账期返回 nil
    func daysLeft(now: Date = .now) -> Int? {
        guard contains(now) else { return nil }
        let days = Calendar.current.dateComponents([.day], from: now.startOfDay, to: end).day ?? 1
        return max(days, 1)
    }
}

// MARK: - 手账排版

enum JournalLayout {
    /// 多选一起拖：整组的位移限制在纸面内（按最靠边的那个算），整组一起停，不会挤成一团。
    /// positions 是各元素中心（0...1）；已经在边外的元素不强行拉回
    static func clampGroupMove(_ d: CGSize, positions: [CGPoint], size: CGSize, margin: CGFloat = 0.02) -> CGSize {
        guard size.width > 0, size.height > 0, let minX = positions.map(\.x).min(),
              let maxX = positions.map(\.x).max(), let minY = positions.map(\.y).min(),
              let maxY = positions.map(\.y).max() else { return d }
        let loX = min(0, (margin - minX) * size.width), hiX = max(0, (1 - margin - maxX) * size.width)
        let loY = min(0, (margin - minY) * size.height), hiY = max(0, (1 - margin - maxY) * size.height)
        return CGSize(width: min(max(d.width, loX), hiX), height: min(max(d.height, loY), hiY))
    }

    /// 整组拖 / 缩放 / 旋转后，如果有元素中心出了纸面，把整组平移回来（宽度放不下时居中）。返回 0...1 的平移量
    static func shiftInside(_ positions: [CGPoint], margin: CGFloat = 0.02) -> CGSize {
        guard let minX = positions.map(\.x).min(), let maxX = positions.map(\.x).max(),
              let minY = positions.map(\.y).min(), let maxY = positions.map(\.y).max() else { return .zero }
        func axis(_ lo: CGFloat, _ hi: CGFloat) -> CGFloat {
            if hi - lo > 1 - 2 * margin { return 0.5 - (lo + hi) / 2 }
            if lo < margin { return margin - lo }
            if hi > 1 - margin { return 1 - margin - hi }
            return 0
        }
        return CGSize(width: axis(minX, maxX), height: axis(minY, maxY))
    }

    static func items(on day: Date, in context: ModelContext) -> [PageItem] {
        let d = day
        let descriptor = FetchDescriptor<PageItem>(predicate: #Predicate { $0.day == d })
        return (try? context.fetch(descriptor)) ?? []
    }

    static func nextZ(on day: Date, in context: ModelContext) -> Int {
        (items(on: day, in: context).map(\.z).max() ?? 0) + 1
    }

    /// 给新账目卡片找一个空位：两列网格从上往下，找不到就随机放
    static func freeSlot(on day: Date, in context: ModelContext, excluding: PageItem? = nil) -> (x: Double, y: Double) {
        let existing = items(on: day, in: context).filter { $0.uid != excluding?.uid }
        for y in stride(from: 0.13, through: 0.9, by: 0.165) {
            for x in [0.28, 0.72] {
                let taken = existing.contains { abs($0.x - x) < 0.2 && abs($0.y - y) < 0.1 }
                if !taken { return (x, y) }
            }
        }
        return (Double.random(in: 0.22...0.78), Double.random(in: 0.15...0.85))
    }

    /// 新放的合计在右下角
    static let totalSlot = (x: 0.76, y: 0.9)

    /// 这一页第一次有账目卡片时，自动贴一个当日合计。之后用户删掉合计就不再自动加（可以从印章面板加回来）
    private static func addTotalIfFirstCard(on day: Date, in context: ModelContext) {
        let existing = items(on: day, in: context)
        guard !existing.contains(where: { $0.kind == .entry || $0.kind == .total }) else { return }
        context.insert(PageItem(day: day, kind: .total, x: totalSlot.x, y: totalSlot.y, rotation: -2,
                                z: nextZ(on: day, in: context), variant: TotalStyle.hand.rawValue))
    }

    /// 老数据：合计做成可编辑的装饰之前，已有账目的页面没有合计元素，升级后补一次
    static func backfillTotals(in context: ModelContext) {
        let key = "dayTotalBackfilled"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        let entryRaw = ItemKind.entry.rawValue, totalRaw = ItemKind.total.rawValue
        let cards = (try? context.fetch(FetchDescriptor<PageItem>(predicate: #Predicate { $0.kindRaw == entryRaw }))) ?? []
        let totals = (try? context.fetch(FetchDescriptor<PageItem>(predicate: #Predicate { $0.kindRaw == totalRaw }))) ?? []
        let done = Set(totals.map(\.day))
        for day in Set(cards.map(\.day)) where !done.contains(day) {
            context.insert(PageItem(day: day, kind: .total, x: totalSlot.x, y: totalSlot.y, rotation: -2,
                                    z: nextZ(on: day, in: context), variant: TotalStyle.hand.rawValue))
        }
        UserDefaults.standard.set(true, forKey: key)
    }

    static func addCard(for entry: LedgerEntry, in context: ModelContext) {
        let day = entry.date.startOfDay
        addTotalIfFirstCard(on: day, in: context)
        let slot = freeSlot(on: day, in: context)
        let card = PageItem(day: day, kind: .entry, x: slot.x, y: slot.y,
                            rotation: Double.random(in: -4...4), z: nextZ(on: day, in: context),
                            variant: CardStyle.defaultForNew.rawValue)
        context.insert(card)
        card.entry = entry
    }

    /// 账目改了日期：卡片跟着搬到新的那一页
    static func moveCard(of entry: LedgerEntry, in context: ModelContext) {
        let day = entry.date.startOfDay
        guard let card = entry.cards?.first, card.day != day else { return }
        addTotalIfFirstCard(on: day, in: context)
        let slot = freeSlot(on: day, in: context, excluding: card)
        card.day = day
        card.x = slot.x
        card.y = slot.y
        card.z = nextZ(on: day, in: context)
    }
}

// MARK: - 统计

struct CategorySum: Identifiable {
    let id: String
    let name: String
    let icon: String
    let colorHex: String
    let cents: Int
}

struct NoteSum: Identifiable {
    var id: String { name }
    let name: String
    let count: Int
    let cents: Int
}

enum Stats {
    static func byCategory(_ entries: [LedgerEntry], kind: EntryKind) -> [CategorySum] {
        let filtered = entries.filter { $0.kind == kind }
        let groups = Dictionary(grouping: filtered) { $0.category.map { "\($0.persistentModelID.hashValue)" } ?? "none" }
        return groups.map { key, list in
            let c = list.first?.category
            return CategorySum(id: key, name: c?.name ?? "未分类", icon: c?.icon ?? CategoryIcons.fallback,
                               colorHex: c?.colorHex ?? Theme.uncategorizedHex,
                               cents: list.reduce(0) { $0 + $1.baseCents })
        }
        .sorted { $0.cents > $1.cents }
    }

    /// 按名目（账目的 note）汇总：同一名目的次数和金额。前后空格不算差别；没写名目的不计入
    static func byNote(_ entries: [LedgerEntry], kind: EntryKind) -> [NoteSum] {
        let named = entries.filter { $0.kind == kind }
            .map { (name: $0.note.trimmingCharacters(in: .whitespacesAndNewlines), cents: $0.baseCents) }
            .filter { !$0.name.isEmpty }
        return Dictionary(grouping: named, by: \.name)
            .map { NoteSum(name: $0.key, count: $0.value.count, cents: $0.value.reduce(0) { $0 + $1.cents }) }
            .sorted { ($0.cents, $0.count, $1.name) > ($1.cents, $1.count, $0.name) }
    }

    static func total(_ entries: [LedgerEntry], kind: EntryKind) -> Int {
        entries.filter { $0.kind == kind }.reduce(0) { $0 + $1.baseCents }
    }
}

// MARK: - 初始数据

enum Seed {
    /// 默认分类的版本。新版本加的默认分类，老用户启动时补一次；之后用户自己删了也不会再加回来
    private static let versionKey = "defaultCategoriesVersion"
    private static let currentVersion = 5

    /// v2 新增：AI、订阅（排在「其他」前面）。v2 时叫「会员」，v3 改名「订阅」
    private static let addedInV2: [(String, String, String)] = [
        ("AI", "robot", "#9D8FE0"), ("订阅", "crown", "#E0B04F"),
    ]
    /// v3 新增：生活（理发、洗衣、快递、维修这类不属于日用品的日常开销）
    private static let addedInV3: [(String, String, String)] = [
        ("生活", "plant", "#C9B26B"),
    ]
    /// v4 新增：聚会（聚餐、团建、派对）、随礼（份子钱、礼金）
    private static let addedInV4: [(String, String, String)] = [
        ("聚会", "users-three", "#E8B86D"), ("随礼", "hand-heart", "#E07A5F"),
    ]

    /// v5 新增：停车（排在「交通」后面）
    private static let addedInV5: (String, String, String) = ("停车", "letter-circle-p", "#6E8FB3")

    static func ifNeeded(_ context: ModelContext) {
        let count = (try? context.fetchCount(FetchDescriptor<LedgerCategory>())) ?? 0
        guard count == 0 else {
            upgrade(context)
            return
        }
        let expense: [(String, String, String)] = [
            ("餐饮", "bowl-food", "#E8A87C"), ("饮品", "coffee", "#C9A27E"), ("交通", "bus", "#7FA7C9"), addedInV5,
            ("购物", "shopping-bag", "#E5989B"), ("日用", "toilet-paper", "#A7C4A0"), ("住房", "house", "#B5A0C9"),
            ("娱乐", "game-controller", "#F2C46D"), ("医疗", "pill", "#8CC7C0"), ("学习", "book-open", "#9DB4E0"),
            ("人情", "gift", "#F0A6CA"), ("宠物", "cat", "#D4B483"),
        ] + addedInV2 + addedInV3 + addedInV4 + [("其他", "package", "#B8B0A2")]
        let income: [(String, String, String)] = [
            ("工资", "money", "#7FB77E"), ("红包", "envelope-simple", "#E07A5F"), ("理财", "chart-line-up", "#81B29A"),
            ("兼职", "briefcase", "#9DB4E0"), ("其他", "sparkle", "#F2CC8F"),
        ]
        for (i, c) in expense.enumerated() {
            context.insert(LedgerCategory(name: c.0, icon: c.1, colorHex: c.2, kind: .expense, sortOrder: i))
        }
        for (i, c) in income.enumerated() {
            context.insert(LedgerCategory(name: c.0, icon: c.1, colorHex: c.2, kind: .income, sortOrder: i))
        }
        UserDefaults.standard.set(currentVersion, forKey: versionKey)
    }

    /// 老用户：补上新版本加的默认分类（同名的已存在就跳过），插在「其他」前面；v3 把「会员」改名「订阅」、加「生活」
    static func upgrade(_ context: ModelContext) {
        let version = UserDefaults.standard.integer(forKey: versionKey) // 没记录过 = 第 1 版
        guard version < currentVersion else { return }
        if version < 2 { addBeforeOther(addedInV2, context) }
        if version < 3 {
            renameMembership(context)
            addBeforeOther(addedInV3, context)
        }
        if version < 4 { addBeforeOther(addedInV4, context) }
        if version < 5 { addAfterTransport(addedInV5, context) }
        UserDefaults.standard.set(currentVersion, forKey: versionKey)
    }

    /// v3：支出分类「会员」改名「订阅」。已经有「订阅」（用户自己建的）就不动，免得出现两个同名
    private static func renameMembership(_ context: ModelContext) {
        let expense = EntryKind.expense.rawValue
        let list = (try? context.fetch(FetchDescriptor<LedgerCategory>(predicate: #Predicate { $0.kindRaw == expense }))) ?? []
        guard !list.contains(where: { $0.name == "订阅" }) else { return }
        list.first { $0.name == "会员" }?.name = "订阅"
    }

    /// 加在「交通」后面；没有「交通」（用户删了）就加在「其他」前面。同名已存在就跳过
    private static func addAfterTransport(_ c: (String, String, String), _ context: ModelContext) {
        let expense = EntryKind.expense.rawValue
        var list = (try? context.fetch(FetchDescriptor<LedgerCategory>(
            predicate: #Predicate { $0.kindRaw == expense }, sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        guard !list.contains(where: { $0.name == c.0 }) else { return }
        guard let i = list.firstIndex(where: { $0.name == "交通" }) else {
            addBeforeOther([c], context)
            return
        }
        let new = LedgerCategory(name: c.0, icon: c.1, colorHex: c.2, kind: .expense, sortOrder: 0)
        context.insert(new)
        list.insert(new, at: i + 1)
        for (i, c) in list.enumerated() { c.sortOrder = i }
    }

    private static func addBeforeOther(_ added: [(String, String, String)], _ context: ModelContext) {
        let expense = EntryKind.expense.rawValue
        var list = (try? context.fetch(FetchDescriptor<LedgerCategory>(
            predicate: #Predicate { $0.kindRaw == expense }, sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        let other = list.first { $0.name == "其他" }
        list.removeAll { $0 === other }
        for c in added where !list.contains(where: { $0.name == c.0 }) && other?.name != c.0 {
            let new = LedgerCategory(name: c.0, icon: c.1, colorHex: c.2, kind: .expense, sortOrder: 0)
            context.insert(new)
            list.append(new)
        }
        if let other { list.append(other) }
        for (i, c) in list.enumerated() { c.sortOrder = i }
    }
}

#if DEBUG
extension Seed {
    /// 开发用：启动参数 -seedBulk N 灌 N 笔账（近两年、轮流分到各分类），用来测大数据量下的性能
    static func bulkIfRequested(_ context: ModelContext) {
        let n = UserDefaults.standard.integer(forKey: "seedBulk")
        guard n > 0, ((try? context.fetchCount(FetchDescriptor<LedgerEntry>())) ?? 0) == 0 else { return }
        let cats = (try? context.fetch(FetchDescriptor<LedgerCategory>())) ?? []
        guard !cats.isEmpty else { return }
        for i in 0..<n {
            let c = cats[i % cats.count]
            context.insert(LedgerEntry(amountCents: 100 + i % 9000, kind: c.kind, note: "",
                                       date: Date.now.addingTimeInterval(-Double(i % 730) * 86400), category: c))
        }
        try? context.save()
    }

    /// 开发用：启动参数带 -seedDemo 时，往今天和本月填一些示例数据（只在没有账目时生效）
    static func demoIfRequested(_ context: ModelContext) {
        guard ProcessInfo.processInfo.arguments.contains("-seedDemo"),
              ((try? context.fetchCount(FetchDescriptor<LedgerEntry>())) ?? 0) == 0 else { return }
        let cats = (try? context.fetch(FetchDescriptor<LedgerCategory>())) ?? []
        func cat(_ name: String, _ kind: EntryKind) -> LedgerCategory? { cats.first { $0.name == name && $0.kind == kind } }
        let today = Date.now.startOfDay
        let samples: [(Int, String, EntryKind, String, Int)] = [
            (0, "餐饮", .expense, "楼下的牛肉面", 2800), (0, "饮品", .expense, "芋泥波波", 1600),
            (0, "交通", .expense, "", 400), (0, "购物", .expense, "冬天的围巾", 15900),
            (-1, "餐饮", .expense, "和朋友火锅", 18650), (-2, "娱乐", .expense, "电影", 4500),
            (-3, "日用", .expense, "", 3290), (-5, "工资", .income, "12月工资", 1200000),
            (-6, "住房", .expense, "房租", 350000),
        ]
        for (offset, name, kind, note, cents) in samples {
            let day = today.adding(days: offset)
            guard day.monthKey == today.monthKey else { continue }
            let e = LedgerEntry(amountCents: cents, kind: kind, note: note,
                                date: day.addingTimeInterval(Double.random(in: 9...21) * 3600),
                                category: cat(name, kind))
            context.insert(e)
            JournalLayout.addCard(for: e, in: context)
        }
        context.insert(MonthBudget(monthKey: today.monthKey, amountCents: 600000))
        let decor: [(ItemKind, Double, Double, Double, String, String)] = [
            (.tape, 0.5, 0.06, -3, "stripe", "#E5989B"), (.sticker, 0.85, 0.62, 10, "bubble_tea", ""),
            (.stamp, 0.3, 0.8, -12, "冲动消费", "#B5579B"), (.text, 0.62, 0.84, 3, "今天降温了，\n围巾买得值！", "#3D6FA8"),
            (.sticker, 0.14, 0.62, -8, "cat_face", ""),
        ]
        for (i, d) in decor.enumerated() {
            context.insert(PageItem(day: today, kind: d.0, x: d.1, y: d.2, rotation: d.3, z: 100 + i,
                                    content: d.4, styleHex: d.5))
        }
    }

    /// 开发用：-seedPens <起始笔序号>，今天这页放 4 种笔写的字，按 seedPenScale 放大（看放大后清不清楚）
    static func pensIfRequested(_ context: ModelContext) {
        guard UserDefaults.standard.object(forKey: "seedPens") != nil else { return }
        let start = UserDefaults.standard.integer(forKey: "seedPens")
        let scale = UserDefaults.standard.double(forKey: "seedPenScale")
        let today = Date.now.startOfDay
        for (i, pen) in PenKind.allCases.dropFirst(start).prefix(4).enumerated() {
            let it = PageItem(day: today, kind: .text, x: 0.5, y: 0.14 + Double(i) * 0.24, z: 200 + i,
                              content: "\(pen.title)写字 Aa", styleHex: "#3A3631", variant: TextFrame.plain.rawValue)
            it.penRaw = pen.rawValue
            it.scale = scale > 0 ? scale : 1
            context.insert(it)
        }
        try? context.save()
    }
}
#endif

// MARK: - 多选整组变换

/// 页面元素的缩放范围（单选、多选、手柄、双指、底栏按钮共用）
enum ItemScale {
    static let min: Double = 0.4
    static let max: Double = 6
    static func clamp(_ s: Double) -> Double { Swift.min(Swift.max(s, min), max) }
}

/// 多选整组的变换：绕 pivot 等比缩放、旋转，再平移
struct GroupTransform: Equatable {
    var offset: CGSize = .zero
    var scale: CGFloat = 1
    /// 角度（度）
    var rotation: Double = 0

    func apply(_ p: CGPoint, pivot: CGPoint) -> CGPoint {
        let dx = (p.x - pivot.x) * scale, dy = (p.y - pivot.y) * scale
        let r = rotation * .pi / 180
        return CGPoint(x: pivot.x + dx * cos(r) - dy * sin(r) + offset.width,
                       y: pivot.y + dx * sin(r) + dy * cos(r) + offset.height)
    }
}

/// 整组的外框：竖直放正的矩形，刚好包住每个元素（各自旋转后的）框，和单选框一样贴着内容
struct GroupBox: Equatable {
    var center: CGPoint
    var size: CGSize
    /// 外框的角度（度）：多选刚开始 / 换组员时是 0（竖直），整组转了多少它跟着转多少
    var angle: Double = 0

    struct Member {
        var center: CGPoint
        /// 元素框（已含缩放和边距）
        var size: CGSize
        var rotation: Double

        /// 整组变换后的样子：位置绕 pivot 变换，大小、角度跟着变
        func transformed(_ t: GroupTransform, pivot: CGPoint) -> Member {
            Member(center: t.apply(center, pivot: pivot),
                   size: CGSize(width: size.width * t.scale, height: size.height * t.scale),
                   rotation: rotation + t.rotation)
        }
    }

    /// 竖直的外框（多选初始状态）
    static func bounds(_ members: [Member]) -> GroupBox? { around(members, angle: 0) }

    /// 按 angle 方向摆的外框，刚好包住各元素（各自旋转后的）框
    static func around(_ members: [Member], angle: Double) -> GroupBox? {
        guard !members.isEmpty else { return nil }
        let a = angle * .pi / 180
        // 换到外框自己的坐标系（转回 -angle）里求包围盒
        let ca = cos(a), sa = sin(a)
        var minX = CGFloat.infinity, maxX = -CGFloat.infinity, minY = CGFloat.infinity, maxY = -CGFloat.infinity
        for m in members {
            let cx = m.center.x * ca + m.center.y * sa, cy = -m.center.x * sa + m.center.y * ca
            let r = (m.rotation - angle) * .pi / 180
            // 元素在外框坐标系里转了 r：水平 / 竖直方向上的半宽、半高
            let hw = (abs(m.size.width * cos(r)) + abs(m.size.height * sin(r))) / 2
            let hh = (abs(m.size.width * sin(r)) + abs(m.size.height * cos(r))) / 2
            minX = min(minX, cx - hw); maxX = max(maxX, cx + hw)
            minY = min(minY, cy - hh); maxY = max(maxY, cy + hh)
        }
        let fx = (minX + maxX) / 2, fy = (minY + maxY) / 2
        return GroupBox(center: CGPoint(x: fx * ca - fy * sa, y: fx * sa + fy * ca),
                        size: CGSize(width: maxX - minX, height: maxY - minY), angle: angle)
    }

    /// 整组变换后的外框：绕 pivot 缩放、旋转再平移（框跟着内容一起转，不重新收成竖直）
    func transformed(_ t: GroupTransform, pivot: CGPoint) -> GroupBox {
        GroupBox(center: t.apply(center, pivot: pivot),
                 size: CGSize(width: size.width * t.scale, height: size.height * t.scale),
                 angle: angle + t.rotation)
    }

    /// 整组缩放倍数：限制到每个元素缩放后都在 ItemScale 范围之内
    static func clampScale(_ s: CGFloat, itemScales: [Double]) -> CGFloat {
        guard let lo = itemScales.map({ ItemScale.min / $0 }).max(),
              let hi = itemScales.map({ ItemScale.max / $0 }).min() else { return s }
        return min(max(s, CGFloat(lo)), CGFloat(max(lo, hi)))
    }
}

/// 修掉已经存进库的 NaN 大小 / 角度（0.8.45 及以前，双指捏到两指重合时手势报 NaN 被直接存下）。
/// 不修的话这些元素在页面上看不见，选中就闪退
enum PageItemRepair {
    @discardableResult
    static func run(in context: ModelContext) -> Int {
        guard let items = try? context.fetch(FetchDescriptor<PageItem>()) else { return 0 }
        var n = 0
        for it in items where !it.scale.isFinite || !it.rotation.isFinite {
            if !it.scale.isFinite { it.scale = 1 }
            if !it.rotation.isFinite { it.rotation = 0 }
            n += 1
        }
        if n > 0 { try? context.save() }
        return n
    }
}
