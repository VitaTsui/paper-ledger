import XCTest
@testable import PaperLedger

final class RecurringTotalTests: XCTestCase {
    func rule(_ cents: Int, _ code: String, _ unit: RepeatUnit = .month) -> RecurringRule {
        let r = RecurringRule(name: "", amountCents: cents, kind: .expense, category: nil, unit: unit,
                              interval: 1, startDate: .now, endDate: nil)
        r.currencyCode = code
        return r
    }

    func testForeignRulesAreConverted() {
        let rules = [rule(350000, "CNY"), rule(2000, "USD"), rule(120000, "JPY")]
        let t = Recurrence.monthlyTotal(rules, kind: .expense, rates: ["USD": 7.0, "JPY": 0.05])
        XCTAssertEqual(t.cents, 350000 + 14000 + 6000) // ¥3500 + $20×7 + ¥1200×0.05
        XCTAssertTrue(t.missing.isEmpty)
    }

    func testMissingRateIsReportedNotZeroed() {
        let t = Recurrence.monthlyTotal([rule(350000, "CNY"), rule(2000, "USD")], kind: .expense, rates: [:])
        XCTAssertEqual(t.cents, 350000)
        XCTAssertEqual(t.missing, ["USD"])
    }
}
