import XCTest

/// 顶部跳转标签：点了要滚到对应分组
final class JumpChipTests: XCTestCase {
    func testChipsScrollToSection() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["贴纸"].firstMatch.tap()
        sleep(1)
        let header = app.staticTexts["动物 · 41"].firstMatch
        let before = header.frame.minY
        app.buttons["动物"].firstMatch.tap()
        sleep(1)
        XCTAssertLessThan(header.frame.minY, before - 200, "点「动物」后应滚到动物分组")

        app.buttons["segment-纸张"].tap()
        app.buttons["特别"].firstMatch.tap()
        sleep(1)
        XCTAssertTrue(app.buttons["牛皮纸"].firstMatch.isHittable, "点「特别」后牛皮纸应在可见范围内")
    }
}
