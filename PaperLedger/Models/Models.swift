import Foundation
import SwiftData

enum EntryKind: String, CaseIterable, Identifiable, Codable {
    case expense, income
    var id: String { rawValue }
    var title: String { self == .expense ? "支出" : "收入" }
}

/// 手账页上可以摆放的元素种类
enum ItemKind: String, Codable {
    case entry   // 账目卡片（绑定一笔账）
    case sticker // emoji 贴纸
    case stamp   // 印章文字
    case text    // 手写便签
    case tape    // 和纸胶带
    case image   // 用户自己的图片贴纸（照片抠出的主体 / 拍立得），content 是 UserSticker.uid
    case total   // 当日合计，金额实时按这一天的账算；variant 是 TotalStyle

    /// 能不能拖到相邻那一天、改成属于那一天。账目卡片和合计不行：它们跟着账目日期走，
    /// 挪到别的日期那页会和账、和当天合计对不上（要换天就改账目日期，卡片会自己跟过去）
    var canChangeDay: Bool { self != .entry && self != .total }
}

@Model
final class LedgerCategory {
    var name: String = ""
    var icon: String = ""
    var colorHex: String = "#E8A87C"
    var kindRaw: String = EntryKind.expense.rawValue
    var sortOrder: Int = 0
    /// 账目卡片的底色（顶上的胶带同色）。空字符串 = 跟随分类颜色
    var cardHex: String = ""

    @Relationship(deleteRule: .nullify, inverse: \LedgerEntry.category)
    var entries: [LedgerEntry]? = []

    @Relationship(deleteRule: .nullify, inverse: \RecurringRule.category)
    var rules: [RecurringRule]? = []

    init(name: String, icon: String, colorHex: String, kind: EntryKind, sortOrder: Int) {
        self.name = name
        self.icon = icon
        self.colorHex = colorHex
        self.kindRaw = kind.rawValue
        self.sortOrder = sortOrder
    }

    var kind: EntryKind {
        get { EntryKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    var cardColorHex: String { cardHex.isEmpty ? colorHex : cardHex }
}

@Model
final class LedgerEntry {
    var amountCents: Int = 0
    var kindRaw: String = EntryKind.expense.rawValue
    var note: String = ""
    var date: Date = Date.now
    var createdAt: Date = Date.now
    var category: LedgerCategory?
    /// 由固定收支规则自动生成时，记下规则的 uid
    var recurringRuleID: UUID?
    /// 原币种。amountCents 是这个币种的金额 ×100。旧数据默认人民币
    var currencyCode: String = "CNY"
    /// 记账当天 1 单位原币 = fxRate 单位本位币
    var fxRate: Double = 1
    /// 当天汇率还没取到（离线记的外币账、刚换了本位币），联网后自动补
    var fxPending: Bool = false

    /// 这笔账在手账页上的卡片；删账时卡片一起删
    @Relationship(deleteRule: .cascade, inverse: \PageItem.entry)
    var cards: [PageItem]? = []

    init(amountCents: Int, kind: EntryKind, note: String, date: Date, category: LedgerCategory?) {
        self.amountCents = amountCents
        self.kindRaw = kind.rawValue
        self.note = note
        self.date = date
        self.category = category
    }

    var kind: EntryKind {
        get { EntryKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    /// 折算成本位币的金额。统计、预算只用这个。
    /// 待换算时 fxRate 是临时值（最近一次查到的汇率，没有则为 0），联网后会换成当天的真实汇率
    var baseCents: Int { Int((Double(amountCents) * fxRate).rounded()) }

    var isForeign: Bool { currencyCode != CurrencyBook.base }
}

/// 手账页上的一个元素。x / y 是相对画布的比例坐标（0...1），换机型排版不变
@Model
final class PageItem {
    var uid: UUID = UUID()
    var day: Date = Date.now
    var kindRaw: String = ItemKind.sticker.rawValue
    var x: Double = 0.5
    var y: Double = 0.5
    var scale: Double = 1
    var rotation: Double = 0
    var z: Int = 0
    var content: String = ""
    var styleHex: String = "#3A3631"
    /// 同一种元素的不同样式：印章的 rect / round / date
    var variant: String = ""
    /// 文字的笔触（PenKind.rawValue）和粗细 0...1
    var penRaw: String = ""
    var penWeight: Double = 0.4
    /// 文字样式边框线的粗细倍数（FrameWeight.rawValue）：1 = 细（原来的粗细）
    var frameWeight: Double = 1
    /// 字本身的描边：粗细（TextOutline.rawValue，0 = 无）和颜色
    var outlineWidth: Double = 0
    var outlineHex: String = "#FFFFFF"
    /// 贴纸的镜像：按元素自身的轴翻（屏幕上的左右 / 上下翻转见 JournalView.flip，会同时把角度取反）
    var flipX: Bool = false
    var flipY: Bool = false
    var entry: LedgerEntry?

    init(day: Date, kind: ItemKind, x: Double, y: Double, rotation: Double = 0, z: Int,
         content: String = "", styleHex: String = "#3A3631", variant: String = "") {
        self.day = day
        self.kindRaw = kind.rawValue
        self.x = x
        self.y = y
        self.rotation = rotation
        self.z = z
        self.content = content
        self.styleHex = styleHex
        self.variant = variant
    }

    var kind: ItemKind { ItemKind(rawValue: kindRaw) ?? .sticker }
}

/// 月预算。没有单独设置的月份沿用最近一次设置；金额为 0 表示从该月起不设预算
@Model
final class MonthBudget {
    var monthKey: Int = 0   // yyyy * 100 + MM
    var amountCents: Int = 0

    init(monthKey: Int, amountCents: Int) {
        self.monthKey = monthKey
        self.amountCents = amountCents
    }
}

enum RepeatUnit: String, CaseIterable, Identifiable {
    case day, week, month, year
    var id: String { rawValue }
    var title: String {
        switch self {
        case .day: return "天"
        case .week: return "周"
        case .month: return "月"
        case .year: return "年"
        }
    }
    var component: Calendar.Component {
        switch self {
        case .day: return .day
        case .week: return .weekOfYear
        case .month: return .month
        case .year: return .year
        }
    }
}

/// 固定收支：按周期自动记账（房租、会员订阅、工资……）
@Model
final class RecurringRule {
    var uid: UUID = UUID()
    var name: String = ""
    var amountCents: Int = 0
    var kindRaw: String = EntryKind.expense.rawValue
    var category: LedgerCategory?
    var unitRaw: String = RepeatUnit.month.rawValue
    var interval: Int = 1
    /// 第一次发生的日期时间；之后每次都从它往后推 n 个周期，月底日期不会越推越早
    var startDate: Date = Date.now
    var endDate: Date?
    var enabled: Bool = true
    var currencyCode: String = "CNY"
    /// 已经生成到的最后一次发生时间；改周期后不会重复补记这之前的
    var lastGeneratedAt: Date?
    var createdAt: Date = Date.now

    init(name: String, amountCents: Int, kind: EntryKind, category: LedgerCategory?,
         unit: RepeatUnit, interval: Int, startDate: Date, endDate: Date?) {
        self.name = name
        self.amountCents = amountCents
        self.kindRaw = kind.rawValue
        self.category = category
        self.unitRaw = unit.rawValue
        self.interval = interval
        self.startDate = startDate
        self.endDate = endDate
    }

    var kind: EntryKind {
        get { EntryKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    var unit: RepeatUnit {
        get { RepeatUnit(rawValue: unitRaw) ?? .month }
        set { unitRaw = newValue.rawValue }
    }
}

/// 某一天手账页用的纸张；没有记录的页面用默认纸张
@Model
final class PagePaper {
    var day: Date = Date.now
    var paperRaw: String = ""
    /// 照片纸：原图铺满整页 / 抠出的主体或拍立得放在纸纹上（都在所有贴纸、卡片下面）。nil = 普通纸
    @Attribute(.externalStorage) var photo: Data?
    var photoModeRaw: String = ""
    /// 原照片（转正、最长边 2048 的 JPEG）：留着它才能在「原图铺满 / 明信片 / 主体」之间互相换，不用重新挑照片
    @Attribute(.externalStorage) var source: Data?
    /// 明信片下边的字和对齐（CaptionAlign.rawValue），换回明信片时恢复
    var caption: String = ""
    var captionAlign: String = "center"

    var photoMode: PaperPhotoMode? { photo == nil ? nil : PaperPhotoMode(rawValue: photoModeRaw) }

    /// 能拿来重新做的原照片。存原照片之前做的「原图铺满」纸，成品就是原照片本身
    var editableSource: Data? {
        guard photo != nil else { return nil }
        return source ?? (photoMode == .original ? photo : nil)
    }

    init(day: Date, paper: String) {
        self.day = day
        self.paperRaw = paper
    }
}

/// 用照片做纸张的结果：成品图 + 原照片和明信片文字（之后能换做法）
struct PaperPhotoPick {
    var mode: PaperPhotoMode
    var data: Data
    var source: Data?
    var caption: String = ""
    var captionAlign: String = "center"
}

/// 用照片做纸张的三种方式
enum PaperPhotoMode: String, CaseIterable {
    case original  // 原图铺满整页，代替纸纹
    case subject   // 抠出的主体（带白边）放在纸纹上
    case postcard  // 整张照片做成拍立得放在纸纹上

    var title: String {
        switch self {
        case .original: "原图铺满"
        case .subject: "主体"
        case .postcard: "明信片"
        }
    }
}
