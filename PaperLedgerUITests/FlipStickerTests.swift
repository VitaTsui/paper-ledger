import XCTest

/// 贴纸的左右 / 上下翻转：底栏「翻转」弹出两个选项；按屏幕方向镜像，角度跟着取反
final class FlipStickerTests: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
    func shot(_ n: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("flip-\(n).png"))
    }

    func testFlipSticker() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["贴纸"].firstMatch.tap()
        // 「心情」分组标题下面第一格
        let title = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH '心情'")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        title.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 26, dy: title.frame.height + 34)).tap()
        // 新贴的贴纸自动选中
        let right = app.buttons["右转"].firstMatch
        XCTAssertTrue(right.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["翻转"].exists, "贴纸应有翻转按钮")
        right.tap(); right.tap()
        sleep(1)
        let before = Int((right.value as? String ?? "").replacingOccurrences(of: "度", with: "")) ?? 999
        shot("0-before")

        app.buttons["翻转"].tap()
        let h = app.buttons["左右翻转"]
        XCTAssertTrue(h.waitForExistence(timeout: 2))
        shot("1-menu")
        h.tap()
        sleep(1)
        XCTAssertFalse(h.exists, "选完收起")
        let after = Int((right.value as? String ?? "").replacingOccurrences(of: "度", with: "")) ?? 999
        XCTAssertEqual(after, -before, "按屏幕左右镜像，角度取反")
        shot("2-flipH")

        app.buttons["翻转"].tap()
        app.buttons["上下翻转"].tap()
        sleep(1)
        let after2 = Int((right.value as? String ?? "").replacingOccurrences(of: "度", with: "")) ?? 999
        XCTAssertEqual(after2, before)
        shot("3-flipV")

        // 账目卡片没有翻转
        app.buttons["完成"].firstMatch.tap()
        app.buttons["记一笔"].firstMatch.tap(); app.enterAmount("58"); app.buttons["保存"].firstMatch.tap()
        let card = app.staticTexts["-¥58"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 3))
        card.press(forDuration: 0.8)
        XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.buttons["翻转"].exists, "账目卡片不能翻转")
    }
}
