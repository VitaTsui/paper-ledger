import XCTest

final class EditorFinishTests: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()

    func shot(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("fin-\(name).png"))
    }

    /// 填好金额后写备注，键盘上按一次「完成」就保存并关闭
    func testOneTapFinishFromNote() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["记一笔"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["记一笔"].waitForExistence(timeout: 3))
        app.enterAmount("36")
        let note = app.textFields["写个名目…"]
        note.tap()
        note.typeText("测试一次完成")
        sleep(1)
        shot("1-typing-note")
        app.typeText("\n") // 键盘的「完成」键
        XCTAssertTrue(app.navigationBars["记一笔"].waitForNonExistence(timeout: 3), "按一次完成后应已保存并关闭")
        sleep(1)
        shot("2-after-save")
    }

    /// 没填金额时按「完成」：只收起键盘，不关闭页面
    func testFinishWithoutAmountKeepsEditor() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["记一笔"].firstMatch.tap()
        let note = app.textFields["写个名目…"]
        note.tap()
        note.typeText("只写名目")
        app.typeText("\n")
        sleep(1)
        XCTAssertTrue(app.navigationBars["记一笔"].exists, "没金额时不应关闭")
        shot("3-no-amount")
    }

    /// 新记一笔：金额自动聚焦（系统数字键盘），选中样式出现；键盘上的「完成」直接保存
    func testAmountAutofocusAndKeyboardDone() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["记一笔"].firstMatch.tap()
        let field = app.textFields["amountField"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        sleep(1)
        XCTAssertTrue(field.value(forKey: "hasKeyboardFocus") as? Bool ?? false, "金额应自动聚焦")
        field.typeText("12.345")
        XCTAssertEqual(field.value as? String, "12.34", "最多两位小数")
        shot("4-amount-focused")
        app.buttons["keyboardDone"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["记一笔"].waitForNonExistence(timeout: 3), "键盘上的完成应保存并关闭")
    }
}
