import XCTest

/// 统计页的「名目统计」：同名目合并，显示次数和金额
final class NoteStatsUITests: XCTestCase {
    func testNoteStatsCard() {
        let app = XCUIApplication()
        app.launchClean()
        for amount in ["15", "18"] {
            app.buttons["记一笔"].firstMatch.tap()
            app.enterAmount(amount)
            let note = app.textFields["写个名目…"]
            note.tap()
            note.typeText("咖啡")
            app.buttons["保存"].firstMatch.tap()
            XCTAssertTrue(note.waitForNonExistence(timeout: 3))
        }
        app.buttons["统计"].firstMatch.tap()
        let any = app.descendants(matching: .any)["noteSum"].firstMatch
        for _ in 0..<5 where !any.isHittable { app.swipeUp() }
        XCTAssertTrue(any.waitForExistence(timeout: 3))
        XCTAssertEqual(any.label, "咖啡 2次 ¥33")
        let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("note-stats.png"))
    }
}
