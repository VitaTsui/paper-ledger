import XCTest
@testable import PaperLedger

final class PeriodTests: XCTestCase {
    func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 12) -> Date {
        Calendar.current.date(from: DateComponents(year: y, month: m, day: day, hour: h))!
    }
    func ymd(_ date: Date) -> [Int] {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return [c.year!, c.month!, c.day!]
    }

    func testStartDay17() {
        // 12/16 还属于上一期（11/17 ~ 12/16）；12/17 0 点起是新的一期
        XCTAssertEqual(ymd(Period.containing(d(2026, 12, 16, 23), startDay: 17).start), [2026, 11, 17])
        XCTAssertEqual(ymd(Period.containing(d(2026, 12, 17, 0), startDay: 17).start), [2026, 12, 17])
        // 跨年
        let p = Period.containing(d(2027, 1, 5), startDay: 17)
        XCTAssertEqual(ymd(p.start), [2026, 12, 17])
        XCTAssertEqual(ymd(p.end), [2027, 1, 17])
        XCTAssertEqual(p.key, 202612)
        XCTAssertEqual(p.title, "12月17日 – 1月16日")
        XCTAssertEqual(p.noun, "本期")
    }

    func testStartDay1IsCalendarMonth() {
        let p = Period.containing(d(2026, 12, 18), startDay: 1)
        XCTAssertEqual(ymd(p.start), [2026, 12, 1])
        XCTAssertEqual(ymd(p.end), [2027, 1, 1])
        XCTAssertEqual(p.title, "2026年12月")
        XCTAssertNil(p.subtitle)
        XCTAssertEqual(p.noun, "本月")
    }

    func testShiftKeepsStartDayAndDaysLeft() {
        let p = Period.containing(d(2026, 12, 18), startDay: 17)
        XCTAssertEqual(ymd(p.shifted(2).start), [2027, 2, 17])
        XCTAssertEqual(ymd(p.shifted(-1).start), [2026, 11, 17])
        // 12/18 到 1/17 0 点：含今天 30 天
        XCTAssertEqual(p.daysLeft(now: d(2026, 12, 18)), 30)
        XCTAssertNil(p.shifted(-1).daysLeft(now: d(2026, 12, 18)))
    }
}

final class CalendarDateFieldTests: XCTestCase {
    func testKeepsTimeWhenChangingDay() {
        let cal = Calendar.current
        let original = cal.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 21, minute: 27, second: 5))!
        let picked = cal.date(from: DateComponents(year: 2026, month: 12, day: 3))!
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second],
                                   from: CalendarDateField.keepingTime(of: original, on: picked))
        XCTAssertEqual([c.year, c.month, c.day, c.hour, c.minute, c.second], [2026, 12, 3, 21, 27, 5])
    }
}
