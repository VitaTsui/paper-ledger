import XCTest

/// 账目卡片换样式：选中卡片 → 样式 → 点一种，卡片换成那种样子，面板里它是选中的
final class CardStyleTests: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
    func shot(_ n: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("cardstyle-\(n).png"))
    }

    func testEachCardItsOwnStyle() {
        let app = XCUIApplication()
        app.launchClean()
        let styles = ["小票", "票根", "吊牌", "回形针", "贴纸"]
        let amounts = ["11", "22", "33", "44", "55", "66"]
        for a in amounts {
            app.buttons["记一笔"].firstMatch.tap()
            app.enterAmount(a)
            app.buttons["保存"].firstMatch.tap()
            XCTAssertTrue(app.staticTexts["-¥\(a)"].firstMatch.waitForExistence(timeout: 3))
        }
        for (k, s) in styles.enumerated() {
            app.staticTexts["-¥\(amounts[k + 1])"].firstMatch.press(forDuration: 0.8)
            app.buttons["样式"].firstMatch.tap()
            let btn = app.buttons["卡片样式\(s)"].firstMatch
            XCTAssertTrue(btn.waitForExistence(timeout: 2))
            shot("0-sheet\(k)")
            XCTAssertEqual(app.buttons["卡片样式便签"].firstMatch.value as? String, "当前", "原来是便签")
            btn.tap()
            sleep(1)
            app.buttons["样式"].firstMatch.tap()
            XCTAssertTrue(app.buttons["卡片样式\(s)"].firstMatch.waitForExistence(timeout: 2))
            XCTAssertEqual(app.buttons["卡片样式\(s)"].firstMatch.value as? String, "当前", "换成了\(s)")
            app.swipeDown(velocity: .fast)
            sleep(1)
            app.buttons["完成"].firstMatch.tap()
        }
        sleep(1)
        shot("1-all")
    }
}
