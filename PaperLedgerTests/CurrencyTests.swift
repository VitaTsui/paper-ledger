import XCTest
@testable import PaperLedger

final class CurrencyTests: XCTestCase {
    let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 20))!

    func one(_ text: String) -> (Int, String)? {
        Extractor.drafts(fromText: text, now: now).first.map { ($0.amountCents, $0.currency) }
    }

    func testCurrencyDetection() {
        XCTAssertEqual(one("$12.50")?.1, "USD")
        XCTAssertEqual(one("$12.50")?.0, 1250)
        XCTAssertEqual(one("午饭 HK$58")?.1, "HKD")
        XCTAssertEqual(one("拉面 1200円")?.1, "JPY")
        XCTAssertEqual(one("拉面 1200円")?.0, 120000)
        XCTAssertEqual(one("酒店 100美元")?.1, "USD")
        XCTAssertEqual(one("实付 €9.90")?.1, "EUR")
        XCTAssertEqual(one("Total USD 23.40")?.1, "USD")
        XCTAssertEqual(one("¥25.8 瑞幸")?.1, "CNY")
        XCTAssertEqual(one("便利店 ¥580 日元")?.1, "JPY")
        XCTAssertEqual(one("【招商银行】您尾号8129的招行信用卡12月18日13:46消费11.90人民币。")?.1, "CNY")
        XCTAssertEqual(one("【招商银行】您尾号8129的信用卡12月18日消费USD 30.00")?.1, "USD")
    }

    func testFormattingByCurrency() {
        XCTAssertEqual(Money.format(120000, sign: .expense, currency: "JPY"), "-JP¥1,200")
        XCTAssertEqual(Money.format(1250, currency: "USD"), "$12.5")
        XCTAssertEqual(Money.format(5800, currency: "HKD"), "HK$58")
    }

    func testBaseConversion() {
        let e = LedgerEntry(amountCents: 1250, kind: .expense, note: "", date: now, category: nil)
        e.currencyCode = "USD"
        e.fxRate = 7.1
        XCTAssertEqual(e.baseCents, 8875) // 12.5 × 7.1 = 88.75
    }
}
