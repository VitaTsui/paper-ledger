import XCTest

/// 日历每个月都要显示完整的 1 号到月底（以前 1 号不在周首的月份会少日期）
final class CalendarDaysTests: XCTestCase {
    func testAllDaysShownForSeveralMonths() {
        let app = XCUIApplication()
        app.launchClean()
        let cal = Calendar.current
        let today = "\(cal.component(.month, from: .now))月\(cal.component(.day, from: .now))日"
        app.staticTexts[today].firstMatch.tap()
        var month = cal.date(from: cal.dateComponents([.year, .month], from: .now))!
        for _ in 0..<4 {
            let m = cal.component(.month, from: month)
            let days = cal.range(of: .day, in: .month, for: month)!.count
            for d in 1...days {
                // 只认日历格子：名字正好是「M月d日」或以「M月d日，」开头（页眉的日期按钮也以 M月d日 开头，要排除）
                let name = "\(m)月\(d)日"
                let cell = app.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", name, name + "，")).firstMatch
                XCTAssertTrue(cell.exists && cell.isHittable, "\(m)月缺少 \(d) 日")
            }
            // 下个月
            app.buttons.matching(NSPredicate(format: "label == ''")).element(boundBy: 1).exists ? () : ()
            let next = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
            _ = next
            let header = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH '月' AND label BEGINSWITH '20'")).firstMatch
            header.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 150, dy: 0)).tap()
            sleep(1)
            month = cal.date(byAdding: .month, value: 1, to: month)!
        }
    }
}
