import XCTest
final class SelectedDragTests: XCTestCase {
    /// 选中后慢慢起步拖：元素应跟手移动约 20pt（以前前 0.5 秒不动，之后落后或跳）
    func testSlowStartDragSelected() {
        let app = XCUIApplication(); app.launchClean()
        app.buttons["记一笔"].firstMatch.tap(); app.enterAmount("58"); app.buttons["保存"].firstMatch.tap()
        let card = app.staticTexts["-¥58"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 3))
        card.press(forDuration: 0.8)
        XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 2))
        sleep(1)
        let y0 = card.frame.midY
        let c = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        c.press(forDuration: 0.05, thenDragTo: c.withOffset(CGVector(dx: 0, dy: 20)), withVelocity: 12, thenHoldForDuration: 0.3)
        sleep(1)
        let moved = card.frame.midY - y0
        print("MOVED", moved)
        // 前 6pt 是起拖死区（防按下时指腹滚动带着元素窜），之后跟手，不补跳
        XCTAssertEqual(moved, 14, accuracy: 3)
    }

    /// 按下后手指只挪了几个点（真机上指腹压下 / 抬起时的滚动）就松手：元素不动
    func testTinyWobbleDoesNotMove() {
        let app = XCUIApplication(); app.launchClean()
        app.buttons["记一笔"].firstMatch.tap(); app.enterAmount("58"); app.buttons["保存"].firstMatch.tap()
        let card = app.staticTexts["-¥58"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 3))
        card.press(forDuration: 0.8)
        XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 2))
        sleep(1)
        let f0 = card.frame
        let c = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        c.press(forDuration: 0.1, thenDragTo: c.withOffset(CGVector(dx: 3, dy: 3)), withVelocity: 20, thenHoldForDuration: 0.2)
        sleep(1)
        XCTAssertEqual(card.frame.midX, f0.midX, accuracy: 0.5)
        XCTAssertEqual(card.frame.midY, f0.midY, accuracy: 0.5)
    }
}
