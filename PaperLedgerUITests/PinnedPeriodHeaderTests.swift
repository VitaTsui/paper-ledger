import XCTest

/// 统计 / 预算页往下滚时，顶部账期标题固定不动
final class PinnedPeriodHeaderTests: XCTestCase {
    func testHeaderStaysWhenScrolling() {
        let app = XCUIApplication()
        app.launchArguments += ["-seedDemo"]
        app.launchClean()
        for tab in ["统计", "预算"] {
            app.buttons[tab].firstMatch.tap()
            let title = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '账期' OR label CONTAINS '年'")).firstMatch
            XCTAssertTrue(title.waitForExistence(timeout: 3), tab)
            let y0 = title.frame.minY
            app.swipeUp()
            app.swipeUp()
            sleep(1)
            XCTAssertTrue(title.exists && title.isHittable, "\(tab)：滚动后标题还在")
            XCTAssertEqual(title.frame.minY, y0, accuracy: 1, "\(tab)：标题不随内容滚动")
        }
        let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("pinned-header.png"))
    }
}
