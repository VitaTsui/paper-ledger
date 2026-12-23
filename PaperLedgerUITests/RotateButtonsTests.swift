import XCTest

final class RotateButtonsTests: XCTestCase {
    /// 选中元素后，底栏「左转」「右转」各转 15°：右转后外框变了，再左转回到原样
    func testRotateLeftRight() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["印章"].firstMatch.tap()
        app.buttons["省钱!"].firstMatch.tap()          // 新贴的印章自动选中
        XCTAssertTrue(app.buttons["右转"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["左转"].exists)
        let stamp = app.staticTexts["省钱!"].firstMatch
        XCTAssertTrue(stamp.waitForExistence(timeout: 2))
        sleep(1)
        let f0 = stamp.frame
        app.buttons["右转"].firstMatch.tap()
        app.buttons["右转"].firstMatch.tap()
        sleep(1)
        let f1 = stamp.frame
        XCTAssertGreaterThan(abs(f1.height - f0.height) + abs(f1.width - f0.width), 4, "右转后外框应该变化 \(f0) → \(f1)")
        app.buttons["左转"].firstMatch.tap()
        app.buttons["左转"].firstMatch.tap()
        sleep(1)
        let f2 = stamp.frame
        XCTAssertEqual(f2.width, f0.width, accuracy: 1)
        XCTAssertEqual(f2.height, f0.height, accuracy: 1)
        let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("rotate-buttons.png"))
    }
}
