import XCTest
@testable import PaperLedger

/// 农历日名（只取日）
final class LunarDayTests: XCTestCase {
    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    func testNames() {
        XCTAssertEqual(LunarDay.name(day: 1), "初一")
        XCTAssertEqual(LunarDay.name(day: 10), "初十")
        XCTAssertEqual(LunarDay.name(day: 15), "十五")
        XCTAssertEqual(LunarDay.name(day: 20), "二十")
        XCTAssertEqual(LunarDay.name(day: 23), "廿三")
        XCTAssertEqual(LunarDay.name(day: 30), "三十")
    }

    func testKnownDates() {
        XCTAssertEqual(LunarDay.name(day(2024, 2, 10)), "初一")  // 2024 春节
        XCTAssertEqual(LunarDay.name(day(2024, 2, 24)), "十五")  // 2024 元宵
        XCTAssertEqual(LunarDay.name(day(2025, 1, 29)), "初一")  // 2025 春节
        XCTAssertEqual(LunarDay.name(day(2025, 10, 6)), "十五")  // 2025 中秋
    }
}
