import XCTest
import UIKit
import SwiftData
@testable import PaperLedger

@MainActor
final class CategorySeedTests: XCTestCase {
    /// 容器要被持有：只留 mainContext 的话容器会立刻释放，之后用 context 会崩溃
    var holder: ModelContainer!

    func container() throws -> ModelContainer {
        holder = try ModelContainer(for: LedgerCategory.self, LedgerEntry.self, PageItem.self, MonthBudget.self,
                                    RecurringRule.self, PagePaper.self,
                                    configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        return holder
    }
    func expenseNames(_ ctx: ModelContext) throws -> [String] {
        try ctx.fetch(FetchDescriptor<LedgerCategory>(sortBy: [SortDescriptor(\.sortOrder)]))
            .filter { $0.kind == .expense }.map(\.name)
    }

    override func setUp() { UserDefaults.standard.removeObject(forKey: "defaultCategoriesVersion") }
    override func tearDown() { UserDefaults.standard.removeObject(forKey: "defaultCategoriesVersion") }

    func testFreshInstallHasAIAndMembershipBeforeOther() throws {
        let ctx = try container().mainContext
        Seed.ifNeeded(ctx)
        let names = try expenseNames(ctx)
        XCTAssertEqual(Array(names.suffix(6)), ["AI", "订阅", "生活", "聚会", "随礼", "其他"])
    }

    func testUpgradeAddsOnceAndRespectsDeletion() throws {
        let ctx = try container().mainContext
        // 老版本的数据：没有 AI / 订阅，「其他」在最后
        for (i, n) in ["餐饮", "娱乐", "其他"].enumerated() {
            ctx.insert(LedgerCategory(name: n, icon: "tag", colorHex: "#000000", kind: .expense, sortOrder: i))
        }
        Seed.ifNeeded(ctx)
        XCTAssertEqual(try expenseNames(ctx), ["餐饮", "娱乐", "AI", "订阅", "生活", "聚会", "随礼", "停车", "其他"])
        // 用户删掉「AI」，再次启动不应加回来
        let ai = try ctx.fetch(FetchDescriptor<LedgerCategory>()).first { $0.name == "AI" }!
        ctx.delete(ai)
        Seed.ifNeeded(ctx)
        XCTAssertEqual(try expenseNames(ctx), ["餐饮", "娱乐", "订阅", "生活", "聚会", "随礼", "停车", "其他"])
    }

    /// v2 用户已有「会员」：升级后改名「订阅」、补上「生活」；已经有「订阅」「生活」就不动
    func testRenameMembershipToSubscription() throws {
        let ctx = try container().mainContext
        for (i, n) in ["餐饮", "AI", "会员", "其他"].enumerated() {
            ctx.insert(LedgerCategory(name: n, icon: "crown", colorHex: "#000000", kind: .expense, sortOrder: i))
        }
        UserDefaults.standard.set(2, forKey: "defaultCategoriesVersion")
        Seed.ifNeeded(ctx)
        XCTAssertEqual(try expenseNames(ctx), ["餐饮", "AI", "订阅", "生活", "聚会", "随礼", "停车", "其他"])

        let ctx2 = try container().mainContext
        for (i, n) in ["会员", "订阅", "生活", "其他"].enumerated() {
            ctx2.insert(LedgerCategory(name: n, icon: "crown", colorHex: "#000000", kind: .expense, sortOrder: i))
        }
        UserDefaults.standard.set(2, forKey: "defaultCategoriesVersion")
        Seed.ifNeeded(ctx2)
        XCTAssertEqual(try expenseNames(ctx2), ["会员", "订阅", "生活", "聚会", "随礼", "停车", "其他"])
    }

    func testGuessAIAndMembership() throws {
        let ctx = try container().mainContext
        Seed.ifNeeded(ctx)
        let cats = try ctx.fetch(FetchDescriptor<LedgerCategory>())
        func guess(_ s: String) -> String? { Extractor.guessCategory(note: s, kind: .expense, in: cats)?.name }
        XCTAssertEqual(guess("ChatGPT Plus 订阅"), "AI")
        XCTAssertEqual(guess("Claude Pro"), "AI")
        XCTAssertEqual(guess("腾讯视频会员"), "订阅")
        XCTAssertEqual(guess("爱奇艺 连续包月"), "订阅")
        XCTAssertEqual(guess("猫眼电影"), "娱乐")
        XCTAssertEqual(guess("楼下理发"), "生活")
        XCTAssertEqual(guess("同学聚餐"), "聚会")
        XCTAssertEqual(guess("公司团建"), "聚会")
        XCTAssertEqual(guess("小王婚礼份子钱"), "随礼")
        XCTAssertEqual(guess("喝喜酒"), "随礼")
        XCTAssertEqual(guess("商场停车费"), "停车")
        XCTAssertEqual(guess("月租车位"), "停车")
        XCTAssertEqual(guess("滴滴打车"), "交通")
    }

    /// v3 用户：只补「聚会」「随礼」，插在「其他」前面
    func testUpgradeFromV3AddsGatheringAndGift() throws {
        let ctx = try container().mainContext
        for (i, n) in ["餐饮", "生活", "其他"].enumerated() {
            ctx.insert(LedgerCategory(name: n, icon: "tag", colorHex: "#000000", kind: .expense, sortOrder: i))
        }
        UserDefaults.standard.set(3, forKey: "defaultCategoriesVersion")
        Seed.ifNeeded(ctx)
        XCTAssertEqual(try expenseNames(ctx), ["餐饮", "生活", "聚会", "随礼", "停车", "其他"])
    }

    /// 选图标时按名字高亮，同一个图标出现在两组就会同时亮两个
    func testIconGroupsHaveNoDuplicates() {
        let all = CategoryIcons.groups.flatMap(\.icons)
        let dup = Dictionary(grouping: all, by: { $0 }).filter { $0.value.count > 1 }.keys.sorted()
        XCTAssertEqual(dup, [])
        for name in all { XCTAssertNotNil(UIImage(named: "ph-" + name), name) }
    }

    /// v5：新装时「停车」紧跟「交通」；老用户升级时插到「交通」后面，删过就不再加回来
    func testParkingFollowsTransport() throws {
        let ctx = try container().mainContext
        Seed.ifNeeded(ctx)
        let fresh = try expenseNames(ctx)
        XCTAssertEqual(fresh[fresh.firstIndex(of: "交通")! + 1], "停车")
        let parking = try ctx.fetch(FetchDescriptor<LedgerCategory>()).first { $0.name == "停车" }!
        XCTAssertEqual(parking.icon, "letter-circle-p")

        let old = try container().mainContext
        for (i, n) in ["餐饮", "交通", "购物", "随礼", "其他"].enumerated() {
            old.insert(LedgerCategory(name: n, icon: "tag", colorHex: "#000000", kind: .expense, sortOrder: i))
        }
        UserDefaults.standard.set(4, forKey: "defaultCategoriesVersion")
        Seed.ifNeeded(old)
        XCTAssertEqual(try expenseNames(old), ["餐饮", "交通", "停车", "购物", "随礼", "其他"])
        old.delete(try old.fetch(FetchDescriptor<LedgerCategory>()).first { $0.name == "停车" }!)
        Seed.ifNeeded(old)
        XCTAssertFalse(try expenseNames(old).contains("停车"), "删掉后不再加回来")
    }
}
