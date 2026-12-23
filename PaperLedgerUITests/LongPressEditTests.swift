import XCTest

/// 选中 = 进入编辑状态，只能长按进入；单击元素不选中
final class LongPressEditTests: XCTestCase {
    func testLongPressSelectsTapDoesNot() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["记一笔"].firstMatch.tap()
        app.enterAmount("58")
        app.buttons["保存"].firstMatch.tap()
        let card = app.staticTexts["-¥58"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 3))

        card.tap()
        card.tap()
        sleep(1)
        XCTAssertFalse(app.buttons["右转"].exists, "单击不应进入编辑状态")

        // 未选中时直接拖不动
        let before = card.frame
        let c1 = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        c1.press(forDuration: 0.05, thenDragTo: c1.withOffset(CGVector(dx: 0, dy: 120)))
        sleep(1)
        XCTAssertEqual(card.frame.minY, before.minY, accuracy: 2, "未选中时不应被拖动")

        // 长按进入编辑状态
        card.press(forDuration: 0.8)
        XCTAssertTrue(app.buttons["右转"].waitForExistence(timeout: 2), "长按应进入编辑状态")
        app.buttons["编辑"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["改一笔"].waitForExistence(timeout: 3), "编辑状态下点「编辑」改内容")
        app.buttons["取消"].firstMatch.tap()
        app.buttons["完成"].firstMatch.tap()
        sleep(1)

        // 长按后不松手直接拖：选中并挪动
        let b2 = card.frame
        let c2 = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        c2.press(forDuration: 0.8, thenDragTo: c2.withOffset(CGVector(dx: 0, dy: 150)))
        sleep(1)
        XCTAssertGreaterThan(card.frame.minY, b2.minY + 100, "长按后拖动应挪动：\(b2.minY) -> \(card.frame.minY)")
        XCTAssertTrue(app.buttons["右转"].exists)
    }

    func testTextNoteLongPress() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["文字"].firstMatch.tap()
        app.textViews.firstMatch.typeText("长按编辑我")
        app.buttons["贴上"].firstMatch.tap()
        app.buttons["完成"].firstMatch.tap()            // 新贴的会自动选中，先退出
        let note = app.staticTexts["长按编辑我"].firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 3))
        note.tap()
        sleep(1)
        XCTAssertFalse(app.buttons["右转"].exists, "单击不应进入编辑状态")
        note.press(forDuration: 0.8)
        XCTAssertTrue(app.buttons["编辑"].waitForExistence(timeout: 2))
        app.buttons["编辑"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["编辑便签"].waitForExistence(timeout: 3))
    }
}
