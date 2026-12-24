import XCTest

/// 涂抹修补。模拟器不能抠主体，用 -fakeSubjects 的两个方块当主体：
/// 一个主体都不选时不能贴；在两个方块中间涂一笔「补上」，就能贴了；撤销、重开都对得上
final class SubjectTouchUpTests: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
    func shot(_ n: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("touchup-\(n).png"))
    }

    func testBrushAddsToSubject() {
        let app = XCUIApplication()
        app.launchArguments += ["-fakeSubjects"]
        app.launchClean()
        app.buttons["贴纸"].firstMatch.tap()
        app.buttons["segment-图片"].tap()
        app.buttons.containing(NSPredicate(format: "label CONTAINS '从相册选图'")).firstMatch.tap()
        let photo = app.images.matching(NSPredicate(format: "label CONTAINS[c] 'photo' OR label CONTAINS '照片' OR label CONTAINS '写真'")).firstMatch
        if photo.waitForExistence(timeout: 8) { photo.tap() } else { app.scrollViews.images.firstMatch.tap() }

        let subjectSeg = app.buttons["segment-主体"].firstMatch
        XCTAssertTrue(subjectSeg.waitForExistence(timeout: 8))
        XCTAssertTrue(subjectSeg.isSelected)
        let brushButton = app.buttons["涂抹修补"].firstMatch
        XCTAssertTrue(brushButton.waitForExistence(timeout: 8))
        let stick = app.buttons["贴上"].firstMatch
        XCTAssertFalse(stick.isEnabled, "什么都没选不能贴")

        brushButton.tap()
        let canvas = app.otherElements["touchUpCanvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 3))
        XCTAssertEqual(canvas.value as? String, "0笔")
        // 模拟器相册里的照片不固定，按颜色贴边结果不好断言：关掉贴边，涂到哪算哪
        let snap = app.buttons["snapToggle"]
        XCTAssertEqual(snap.value as? String, "开", "贴边默认开")
        snap.tap()
        XCTAssertEqual(snap.value as? String, "关")
        // 两个方块中间（x 0.44~0.56 是空的）从上往下涂
        let a = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        a.press(forDuration: 0.05, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)))
        XCTAssertEqual(canvas.value as? String, "1笔")
        // 再擦一笔，撤销掉
        app.buttons["segment-擦掉"].tap()
        let b = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5))
        b.press(forDuration: 0.05, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.5)))
        XCTAssertEqual(canvas.value as? String, "2笔")
        shot("1-brush")
        app.buttons["撤销"].tap()
        XCTAssertEqual(canvas.value as? String, "1笔")
        // 点选同色：点一下也算一步，撤销掉
        app.buttons["segment-点选同色"].tap()
        XCTAssertFalse(app.buttons["snapToggle"].exists, "点选同色时没有笔粗细、贴边")
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertEqual(canvas.value as? String, "2笔")
        app.buttons["撤销"].tap()
        XCTAssertEqual(canvas.value as? String, "1笔")
        app.buttons["segment-涂抹"].tap()
        app.navigationBars["涂抹修补"].buttons["完成"].tap()

        XCTAssertTrue(app.buttons["涂抹修补"].staticTexts["已修补"].waitForExistence(timeout: 3)
                      || app.staticTexts["已修补"].waitForExistence(timeout: 1), "修过之后按钮显示已修补")
        XCTAssertTrue(stick.isEnabled, "涂出来的部分可以直接贴")
        shot("2-picker")

        // 重开：笔画还在
        app.buttons["涂抹修补"].firstMatch.tap()
        XCTAssertEqual(app.otherElements["touchUpCanvas"].value as? String, "1笔")
        app.navigationBars["涂抹修补"].buttons["取消"].tap()

        // 魔术擦：打开就整张选上（多一步），工具是点选同色 · 擦掉；点一下又多一步
        app.buttons["魔术擦"].firstMatch.tap()
        let magic = app.otherElements["touchUpCanvas"]
        XCTAssertEqual(magic.value as? String, "2笔")
        XCTAssertTrue(app.buttons["segment-点选同色"].isSelected)
        XCTAssertTrue(app.buttons["segment-擦掉"].isSelected)
        magic.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertEqual(magic.value as? String, "3笔")
        shot("2b-magic")
        app.navigationBars["涂抹修补"].buttons["完成"].tap()
        XCTAssertTrue(stick.isEnabled)

        stick.tap()
        XCTAssertTrue(subjectSeg.waitForNonExistence(timeout: 5), "贴上后回到手账页")
        shot("3-page")
    }
}
