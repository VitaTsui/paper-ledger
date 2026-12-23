import XCTest

final class SwipeDeleteStyleTests: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()

    func testCategorySwipeDelete() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["预算"].firstMatch.tap()
        app.swipeUp()
        app.buttons.containing(NSPredicate(format: "label CONTAINS '分类管理'")).firstMatch.tap()
        sleep(1)
        app.buttons.containing(NSPredicate(format: "label CONTAINS '交通'")).firstMatch.swipeLeft()
        sleep(1)
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("swipe-delete.png"))
        app.buttons["删除"].firstMatch.tap()
        sleep(1)
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("swipe-confirm.png"))
        // 干净数据里「交通」下没有账，提示是「还没有账」；有账时提示「会变成未分类」。这里只确认确认框弹出
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '删除分类「交通」'")).firstMatch.waitForExistence(timeout: 2),
                      "删除分类前应弹出确认")
    }

    /// 手账里删一笔账：纸质确认框，取消不删、确认才删
    func testJournalDeleteConfirm() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["记一笔"].firstMatch.tap()
        app.enterAmount("58")
        app.buttons["保存"].firstMatch.tap()
        let card = app.staticTexts["-¥58"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 3))
        card.press(forDuration: 0.8)
        app.buttons["删除"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["删除这笔账？"].waitForExistence(timeout: 2))
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("journal-confirm.png"))
        app.buttons["paperConfirm.cancel"].tap()
        XCTAssertTrue(app.staticTexts["删除这笔账？"].waitForNonExistence(timeout: 2))
        XCTAssertTrue(card.exists)
        app.buttons["删除"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["删除这笔账？"].waitForExistence(timeout: 2))
        app.buttons["paperConfirm.confirm"].tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 3))
    }
}
