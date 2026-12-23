import XCTest

final class TextFrameTests: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
    func shot(_ n: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("txt-\(n).png"))
    }

    func addNote(_ app: XCUIApplication, _ text: String, style: String, shotName: String? = nil) {
        app.buttons["文字"].firstMatch.tap()
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        editor.typeText(text)
        let styleButton = app.buttons["样式\(style)"].firstMatch
        if !styleButton.isHittable { app.scrollViews.containing(.button, identifier: "样式无").firstMatch.swipeLeft() }
        styleButton.tap()
        if let shotName { sleep(1); shot(shotName) }
        app.buttons["贴上"].firstMatch.tap()
        sleep(1)
    }

    func testDecoratedNotes() {
        let app = XCUIApplication()
        app.launchClean()
        addNote(app, "今天吃到好吃的面", style: "对话气泡", shotName: "1-sheet")
        shot("2-speech")
        app.buttons["完成"].firstMatch.tap()
        addNote(app, "记得还信用卡", style: "便利贴")
        shot("3-sticky")
        XCTAssertTrue(app.staticTexts["记得还信用卡"].exists)
    }

    func testMarkerPerLine() {
        let app = XCUIApplication()
        app.launchClean()
        addNote(app, "今天去超市买了好多水果和零食，还顺便买了一束花放在桌上", style: "荧光笔")
        shot("4-marker")
    }

    func testBubbles() {
        let app = XCUIApplication()
        app.launchClean()
        addNote(app, "今天的面好好吃", style: "对话气泡")
        app.buttons["完成"].firstMatch.tap()
        let page = app.otherElements["pageCanvas"].firstMatch
        // 把第一条挪到上面，免得和第二条重叠
        let n1 = app.staticTexts["今天的面好好吃"].firstMatch
        let c = n1.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        c.press(forDuration: 0.8, thenDragTo: c.withOffset(CGVector(dx: 0, dy: -170)))
        app.buttons["完成"].firstMatch.tap()
        addNote(app, "要不要再买一杯奶茶呢", style: "思考云", shotName: "5-style-row")
        app.buttons["完成"].firstMatch.tap()
        sleep(1)
        _ = page
        shot("6-bubbles")
    }

    /// 新加的墨水色、边框粗细：贴上后再编辑，选择还在
    func testInkAndFrameWeight() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["文字"].firstMatch.tap()
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        editor.typeText("粗边框")
        app.navigationBars.firstMatch.tap()   // 收起键盘
        let teal = app.buttons["墨水#2A9D8F"].firstMatch
        XCTAssertTrue(teal.waitForExistence(timeout: 2), "有新加的墨水色")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label BEGINSWITH '墨水#'")).count, 16)
        teal.tap()
        XCTAssertFalse(app.otherElements["frameWeightRow"].exists, "没有边框的样式不给选粗细")
        // 字本身的描边：中号、白色（默认）
        let outlineRow = app.otherElements["outlineRow"]
        XCTAssertTrue(outlineRow.exists, "有描边设置")
        outlineRow.buttons["segment-中"].tap()
        XCTAssertTrue(app.buttons["描边色#FFFFFF"].firstMatch.waitForExistence(timeout: 2), "选了描边才出描边色")
        XCTAssertTrue(app.buttons["描边色#FFFFFF"].firstMatch.isSelected, "描边默认白色")
        let style = app.buttons["样式边框"].firstMatch
        if !style.isHittable { app.swipeUp() }
        style.tap()
        let thick = app.otherElements["frameWeightRow"].buttons["segment-粗"]
        if !thick.waitForExistence(timeout: 2) || !thick.isHittable { app.swipeUp() }
        XCTAssertTrue(thick.waitForExistence(timeout: 2), "边框样式可以选粗细")
        thick.tap()
        // 顶部实时预览跟着变：不用关掉面板就能看到
        let preview = app.otherElements["textPreview"]
        XCTAssertEqual(preview.label, "粗边框")
        let pv = preview.value as? String ?? ""
        XCTAssertTrue(pv.contains("样式边框") && pv.contains("描边中"), pv)
        sleep(1); shot("7-thick")
        app.buttons["贴上"].firstMatch.tap()
        sleep(1)
        shot("8-page")
        app.buttons["编辑"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["编辑便签"].waitForExistence(timeout: 3))
        app.navigationBars.firstMatch.tap()
        XCTAssertTrue(app.buttons["墨水#2A9D8F"].firstMatch.isSelected, "墨水恢复")
        XCTAssertTrue(app.otherElements["outlineRow"].buttons["segment-中"].isSelected, "描边恢复")
        let thick2 = app.otherElements["frameWeightRow"].buttons["segment-粗"]
        if !thick2.isHittable { app.swipeUp() }
        XCTAssertTrue(thick2.isSelected, "边框粗细恢复")
    }

    /// 笔触粗细滑块：拖到最粗、松手后写进便签，再编辑时还是最粗
    func testPenWeightSlider() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["文字"].firstMatch.tap()
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        editor.typeText("钢笔字")
        app.buttons["笔触钢笔"].firstMatch.tap()
        let slider = app.otherElements["笔触粗细"].firstMatch
        XCTAssertTrue(slider.waitForExistence(timeout: 2))
        // 选了笔触键盘自己收起，滑块露出来
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3), "调样式时收起键盘")
        XCTAssertTrue(slider.isHittable, "滑块能拖到")
        XCTAssertEqual(slider.value as? String, "0", "默认 0.4，取整显示 0")
        slider.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 1.0, dy: 0.5)))
        XCTAssertEqual(slider.value as? String, "1")
        app.buttons["贴上"].firstMatch.tap()
        sleep(1)
        app.buttons["编辑"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["编辑便签"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.otherElements["笔触粗细"].firstMatch.value as? String, "1", "松手后粗细写进了便签")
    }
}
