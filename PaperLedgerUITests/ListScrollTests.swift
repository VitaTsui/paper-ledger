import XCTest
/// 带左滑删除的列表：手指往上滑时带点横向，也要能正常滚动（以前行上的拖动手势会把滚动取消掉）
final class ListScrollTests: XCTestCase {
    func testDiagonalScrollOnSwipeRows() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["预算"].firstMatch.tap()
        app.swipeUp()
        app.buttons.containing(NSPredicate(format: "label CONTAINS '分类管理'")).firstMatch.tap()
        sleep(1)
        let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("cat-0.png"))
        let row = app.buttons.containing(NSPredicate(format: "label CONTAINS '交通'")).firstMatch
        for (dx, dy) in [(0.0, -150.0), (25.0, -150.0), (-25.0, -150.0), (40.0, -120.0)] {
            let y0 = row.frame.minY
            let s = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
            s.press(forDuration: 0.05, thenDragTo: s.withOffset(CGVector(dx: dx, dy: dy)), withVelocity: 200, thenHoldForDuration: 0.3)
            sleep(1)
            XCTAssertGreaterThan(y0 - row.frame.minY, abs(dy) * 0.7, "斜着往上滑(dx=\(dx))列表应跟着滚")
            app.swipeDown(velocity: .fast); sleep(1)
        }
    }
}
