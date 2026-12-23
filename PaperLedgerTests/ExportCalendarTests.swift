import XCTest
@testable import PaperLedger

/// 日历版面：账期里每天一格，7 列是周几、一行一周；顶上多一条标题
final class ExportCalendarTests: XCTestCase {
    func d(_ y: Int, _ m: Int, _ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: y, month: m, day: day))!
    }
    func cell(_ l: ExportLayout, _ date: Date) -> ExportCell? {
        l.pages.first { $0.value == date.startOfDay }?.key
    }

    func testMonthStartsOnMonday() {
        // 2026-12-01 是周二；一周从周一开始 → 1 号在第 2 列
        let l = ExportLayout.calendar(Period.containing(d(2026, 12, 10), startDay: 1), firstWeekday: 2)
        XCTAssertEqual(l.pages.count, 31)
        XCTAssertEqual(cell(l, d(2026, 12, 1)), ExportCell(col: 1, row: 0))
        XCTAssertEqual(cell(l, d(2026, 12, 7)), ExportCell(col: 0, row: 1))
        XCTAssertEqual(cell(l, d(2026, 12, 31)), ExportCell(col: 3, row: 4))
        XCTAssertEqual(l.cols, 7)
        XCTAssertEqual(l.rows, 5)
        XCTAssertEqual(l.header?.weekdays.first, "周一")
        XCTAssertEqual(l.header?.title, "2026年12月")
    }

    func testSundayFirstAndCustomStartDay() {
        // 12/17（周四）~ 1/16 这一期，周日开头
        let l = ExportLayout.calendar(Period.containing(d(2026, 12, 20), startDay: 17), firstWeekday: 1)
        XCTAssertEqual(l.pages.count, 31)
        XCTAssertEqual(cell(l, d(2026, 12, 17)), ExportCell(col: 4, row: 0))
        XCTAssertEqual(cell(l, d(2027, 1, 16)), ExportCell(col: 6, row: 4))
        XCTAssertNil(cell(l, d(2027, 1, 17)))
        XCTAssertEqual(l.header?.weekdays, ["周日", "周一", "周二", "周三", "周四", "周五", "周六"])
        XCTAssertEqual(l.header?.title, "2026年12月账期  12月17日 – 1月16日")
    }

    func testHeaderAddsToImageHeight() {
        let page = CGSize(width: 100, height: 150)
        let l = ExportLayout.calendar(Period.containing(d(2026, 12, 10), startDay: 1), firstWeekday: 2)
        XCTAssertEqual(l.size(page: page), CGSize(width: 700, height: 42 + 5 * 150))
        XCTAssertEqual(l.origin(ExportCell(col: 1, row: 0), page: page), CGPoint(x: 100, y: 42))
        // 自由拼没有标题条
        let free = ExportLayout(pages: [ExportCell(col: 0, row: 0): d(2026, 12, 1)])
        XCTAssertEqual(free.size(page: page), page)
    }
}
