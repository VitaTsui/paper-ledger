import XCTest
import SwiftData
@testable import PaperLedger

final class ExtractorTests: XCTestCase {
    let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 20))!

    func comps(_ d: Date?) -> [Int] {
        guard let d else { return [] }
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: d)
        return [c.year!, c.month!, c.day!, c.hour!, c.minute!]
    }

    func testBareNumber() {
        XCTAssertEqual(Extractor.drafts(fromText: "25.8", now: now).map(\.amountCents), [2580])
        XCTAssertEqual(Extractor.drafts(fromText: "¥ 1,280", now: now).map(\.amountCents), [128000])
        XCTAssertEqual(Extractor.drafts(fromText: "36", now: now).map(\.amountCents), [3600])
    }

    func testVerificationCodeIgnored() {
        XCTAssertTrue(Extractor.drafts(fromText: "384920", now: now).isEmpty)
        XCTAssertTrue(Extractor.drafts(fromText: "你的验证码是 384920，5 分钟内有效", now: now).isEmpty)
    }

    func testPaymentResult() {
        let text = "微信支付\n¥25.80\n商户名称：瑞幸咖啡\n支付时间 2026-12-17 14:32"
        let d = Extractor.drafts(fromText: text, now: now)
        XCTAssertEqual(d.count, 1)
        XCTAssertEqual(d.first?.amountCents, 2580)
        XCTAssertEqual(d.first?.kind, .expense)
        XCTAssertEqual(d.first?.note, "瑞幸咖啡")
        XCTAssertEqual(comps(d.first?.date), [2026, 12, 17, 14, 32])
    }

    func testReceiptKeyword() {
        let d = Extractor.drafts(fromLines: ["小票", "可乐 x2  ¥6.00", "薯片  ¥8.50", "合计：¥14.50", "2026年12月16日 19:05"], now: now)
        XCTAssertEqual(d.map(\.amountCents), [1450])
        XCTAssertEqual(comps(d.first?.date), [2026, 12, 16, 19, 5])
    }

    func testKeywordOnItsOwnLine() {
        XCTAssertEqual(Extractor.drafts(fromLines: ["订单详情", "实付", "¥ 59.90"], now: now).map(\.amountCents), [5990])
    }

    func testBillList() {
        let lines = ["美团外卖  -32.50", "12月15日 12:03", "工资  +12,000.00", "12月10日 09:00", "滴滴出行  -18.00", "12月9日 08:30"]
        let d = Extractor.drafts(fromLines: lines, now: now)
        XCTAssertEqual(d.map(\.amountCents), [3250, 1200000, 1800])
        XCTAssertEqual(d.map(\.kind), [.expense, .income, .expense])
        XCTAssertEqual(d.map(\.note), ["美团外卖", "工资", "滴滴出行"])
        XCTAssertEqual(d.map { comps($0.date) }, [[2026, 12, 15, 12, 3], [2026, 12, 10, 9, 0], [2026, 12, 9, 8, 30]])
    }

    func testIncomeWords() {
        XCTAssertEqual(Extractor.drafts(fromText: "收款到账 ¥100", now: now).first?.kind, .income)
    }

    func testYearlessDateInFutureMeansLastYear() {
        XCTAssertEqual(comps(Extractor.firstDate(in: "12月25日 10:00", now: now)), [2025, 12, 25, 10, 0])
        XCTAssertEqual(comps(Extractor.firstDate(in: "昨天 08:15", now: now)), [2026, 12, 17, 8, 15])
    }

    func testDatesAreNotAmounts() {
        XCTAssertTrue(Extractor.drafts(fromText: "会议改到 2026-12-20 15:00", now: now).isEmpty)
    }
}

@MainActor
final class RecurrenceTests: XCTestCase {
    func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: 9))!
    }

    func testMonthEndDoesNotDrift() {
        let rule = RecurringRule(name: "", amountCents: 1, kind: .expense, category: nil, unit: .month,
                                 interval: 1, startDate: date(2026, 1, 31), endDate: nil)
        let days = (0..<4).map { Calendar.current.component(.day, from: Recurrence.occurrence(rule, $0)!) }
        XCTAssertEqual(days, [31, 28, 31, 30])
    }

    func testGenerateCatchUpOnceWithoutDuplicates() throws {
        let container = try ModelContainer(
            for: LedgerCategory.self, LedgerEntry.self, PageItem.self, MonthBudget.self, RecurringRule.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = container.mainContext
        let rule = RecurringRule(name: "房租", amountCents: 350000, kind: .expense, category: nil, unit: .month,
                                 interval: 1, startDate: date(2026, 9, 5), endDate: nil)
        ctx.insert(rule)
        let now = date(2026, 12, 18)
        XCTAssertEqual(Recurrence.generateDue(in: ctx, now: now), 4) // 9/5 10/5 11/5 12/5
        XCTAssertEqual(Recurrence.generateDue(in: ctx, now: now), 0)
        let entries = try ctx.fetch(FetchDescriptor<LedgerEntry>())
        XCTAssertEqual(entries.count, 4)
        XCTAssertTrue(entries.allSatisfy { $0.recurringRuleID == rule.uid && ($0.cards?.count ?? 0) == 1 })
        XCTAssertEqual(Recurrence.next(rule, after: now).map { Calendar.current.component(.month, from: $0) }, 1)
    }

    func testEndDateAndInterval() throws {
        let container = try ModelContainer(
            for: LedgerCategory.self, LedgerEntry.self, PageItem.self, MonthBudget.self, RecurringRule.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = container.mainContext
        ctx.insert(RecurringRule(name: "健身", amountCents: 100, kind: .expense, category: nil, unit: .week,
                                 interval: 2, startDate: date(2026, 11, 2), endDate: date(2026, 11, 30)))
        // 11/2 11/16 11/30
        XCTAssertEqual(Recurrence.generateDue(in: ctx, now: date(2026, 12, 18)), 3)
    }
}

@MainActor
final class RecurringFromEntryTests: XCTestCase {
    func testEntryBecomesFirstOccurrence() throws {
        let container = try ModelContainer(
            for: LedgerCategory.self, LedgerEntry.self, PageItem.self, MonthBudget.self, RecurringRule.self, PagePaper.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = container.mainContext
        let cal = Calendar.current
        let paid = cal.date(from: DateComponents(year: 2026, month: 10, day: 5, hour: 9))!
        let entry = LedgerEntry(amountCents: 350000, kind: .expense, note: "房租", date: paid, category: nil)
        ctx.insert(entry)
        // 与 RecurringEditSheet(template:) 保存时做的事一致
        let rule = RecurringRule(name: "房租", amountCents: 350000, kind: .expense, category: nil, unit: .month,
                                 interval: 1, startDate: paid, endDate: nil)
        rule.lastGeneratedAt = paid
        entry.recurringRuleID = rule.uid
        ctx.insert(rule)
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 18))!
        XCTAssertEqual(Recurrence.generateDue(in: ctx, now: now), 2) // 只补 11/5、12/5，10/5 不重复
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<LedgerEntry>()).count, 3)
    }
}
