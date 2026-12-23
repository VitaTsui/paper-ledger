import XCTest
@testable import PaperLedger

final class BankSMSTests: XCTestCase {
    let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 20))!

    func comps(_ d: Date?) -> [Int] {
        guard let d else { return [] }
        let c = Calendar.current.dateComponents([.month, .day, .hour, .minute], from: d)
        return [c.month!, c.day!, c.hour!, c.minute!]
    }

    func testCMBSalaryIncome() {
        let d = Extractor.drafts(fromText: "【招商银行】您账户9966于12月16日22:55入账工资，人民币10158.97。", now: now)
        XCTAssertEqual(d.count, 1)
        XCTAssertEqual(d.first?.amountCents, 1_015_897)
        XCTAssertEqual(d.first?.kind, .income)
        XCTAssertEqual(comps(d.first?.date), [12, 16, 22, 55])
        XCTAssertEqual(d.first?.note, "招商银行 工资")
    }

    func testCMBCreditCardExpense() {
        let d = Extractor.drafts(fromText: "【招商银行】您尾号8129的招行信用卡12月18日13:46消费11.90人民币。★本提醒服务由用卡安全增值服务专属提供★", now: now)
        XCTAssertEqual(d.count, 1)
        XCTAssertEqual(d.first?.amountCents, 1190)
        XCTAssertEqual(d.first?.kind, .expense)
        XCTAssertEqual(comps(d.first?.date), [12, 18, 13, 46])
        XCTAssertEqual(d.first?.note, "招商银行 信用卡消费")
    }

    func testPaymentPageWithPayeeIsExpense() {
        // 「收款方」里有「收款」二字，但这是一笔支出
        let d = Extractor.drafts(fromText: "微信支付\n¥18.00\n收款方：全家便利店", now: now)
        XCTAssertEqual(d.first?.kind, .expense)
    }

    func testOtherBankFormats() {
        XCTAssertEqual(Extractor.drafts(fromText: "【工商银行】您尾号1234卡12月17日10:20支出(消费)RMB 56.00元，余额100.00元。", now: now).map(\.amountCents), [5600])
        let refund = Extractor.drafts(fromText: "【建设银行】您尾号5678的账户12月17日退款人民币30.00元", now: now)
        XCTAssertEqual(refund.first?.kind, .income)
        XCTAssertEqual(refund.first?.amountCents, 3000)
    }
}
