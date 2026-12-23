import XCTest

/// 走一遍需要点击才能看到的页面并截图（截图写到 SCREENSHOT_DIR）
final class ScreenshotTour: XCTestCase {
    var app: XCUIApplication!
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchClean()
    }

    func shot(_ name: String) {
        sleep(1)
        let data = XCUIScreen.main.screenshot().pngRepresentation
        try? data.write(to: URL(fileURLWithPath: dir).appendingPathComponent("ui-\(name).png"))
    }

    func testDecorAndKeyboards() {
        shot("0-journal")
        app.buttons["贴纸"].firstMatch.tap()
        shot("1-stickers")
        app.swipeUp()
        shot("1b-stickers-scrolled")
        app.buttons["segment-印章"].tap()
        shot("2-stamps")
        app.buttons["segment-胶带"].tap()
        shot("3-tapes")
        app.buttons["segment-纸张"].tap()
        shot("4-papers")
        app.buttons["特别"].firstMatch.tap() // 牛皮纸在「特别」分组
        sleep(1)
        shot("4b-paper-special")
        app.buttons["牛皮纸"].firstMatch.tap()
        shot("5-kraft-page")

        // 写备注时只应出现系统键盘
        app.buttons["记一笔"].firstMatch.tap()
        sleep(1)
        shot("6-editor-keypad")
        let note = app.textFields["写个名目…"]
        note.tap()
        shot("7-editor-note-keyboard")
        XCTAssertEqual(app.keyboards.count, 1, "只应有一个系统键盘")
    }

    func testCategoryIconPicker() {
        app.buttons["预算"].firstMatch.tap()
        app.swipeUp()
        // NavigationLink 和列表行的无障碍标签是整行文字拼起来的，用「包含」来找
        app.buttons.containing(NSPredicate(format: "label CONTAINS '分类管理'")).firstMatch.tap()
        sleep(1)
        app.buttons.containing(NSPredicate(format: "label CONTAINS '餐饮'")).firstMatch.tap()
        shot("8-category-edit")
        app.swipeUp()
        shot("9-category-icons")
    }
}
