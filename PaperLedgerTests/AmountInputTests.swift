import XCTest
@testable import PaperLedger

final class AmountInputTests: XCTestCase {
    func testSanitize() {
        XCTAssertEqual(Money.sanitizeInput("12.345"), "12.34")
        XCTAssertEqual(Money.sanitizeInput("1.2.3"), "1.23")
        XCTAssertEqual(Money.sanitizeInput(".5"), "0.5")
        XCTAssertEqual(Money.sanitizeInput("007"), "7")
        XCTAssertEqual(Money.sanitizeInput("0.05"), "0.05")
        XCTAssertEqual(Money.sanitizeInput("12,5"), "12.5")
        XCTAssertEqual(Money.sanitizeInput("123456789"), "12345678")
        XCTAssertEqual(Money.sanitizeInput("abc"), "")
    }
}
