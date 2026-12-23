import XCTest

/// 固定收支编辑页：周期的单位和间隔分两行，不挤
final class RecurringLayoutTests: XCTestCase {
    func testPeriodRows() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["预算"].firstMatch.tap()
        app.buttons.containing(NSPredicate(format: "label CONTAINS '固定收支'")).firstMatch.tap()
        app.buttons["新建"].firstMatch.tap()
        // 滚到「间隔」一行也露出来：「周」刚好在屏幕底边时也算可点，但下面的步进器还没加载
        let week = app.buttons["segment-周"].firstMatch
        let stepper = app.steppers.firstMatch
        var n = 0
        while !(week.isHittable && stepper.exists && stepper.isHittable) && n < 6 { app.swipeUp(); n += 1 }
        week.tap()
        stepper.buttons.element(boundBy: 1).tap()   // +1 → 每 2 周
        sleep(1)
        let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("recurring.png"))
        XCTAssertTrue(app.staticTexts["2"].exists)
    }

    /// 改一笔：「固定收支」一行和上面「日期」一行同样排法，右边的胶囊右端对齐
    func testEntryEditorRecurringRow() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["记一笔"].firstMatch.tap()
        app.enterAmount("58")
        app.buttons["保存"].firstMatch.tap()
        let card = app.staticTexts["-¥58"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 3))
        card.press(forDuration: 0.8)
        app.buttons["编辑"].firstMatch.tap()
        let date = app.buttons.containing(NSPredicate(format: "label BEGINSWITH '日期'")).firstMatch
        let rec = app.buttons["设为固定收支"].firstMatch
        XCTAssertTrue(rec.waitForExistence(timeout: 3))
        XCTAssertEqual(rec.frame.minX, date.frame.minX, accuracy: 1, "两行左端对齐")
        XCTAssertEqual(rec.frame.maxX, date.frame.maxX, accuracy: 1, "两行右端对齐")
        let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("entry-recurring-row.png"))
        rec.tap()
        XCTAssertTrue(app.navigationBars.element(boundBy: 0).waitForExistence(timeout: 3))
    }
}
