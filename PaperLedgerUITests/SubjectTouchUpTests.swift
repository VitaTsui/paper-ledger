import XCTest

/// 编辑主体。模拟器不能抠主体，用 -fakeSubjects 的两个方块当主体：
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
        let editButton = app.buttons["编辑主体"].firstMatch
        XCTAssertTrue(editButton.waitForExistence(timeout: 8))
        let stick = app.buttons["贴上"].firstMatch
        XCTAssertFalse(stick.isEnabled, "什么都没选不能贴")

        editButton.tap()
        let canvas = app.otherElements["touchUpCanvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 3))
        XCTAssertEqual(canvas.value as? String, "0笔")
        XCTAssertTrue(app.buttons["tool-恢复"].isSelected, "一个主体都没选时先用恢复涂")
        // 模拟器相册里的照片不固定，按颜色贴边结果不好断言：关掉贴边，涂到哪算哪
        let snap = app.buttons["snapToggle"]
        XCTAssertEqual(snap.value as? String, "开", "贴边默认开")
        snap.tap()
        XCTAssertEqual(snap.value as? String, "关")
        // 两个方块中间（x 0.44~0.56 是空的）从上往下涂
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
            .press(forDuration: 0.05, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)))
        XCTAssertEqual(canvas.value as? String, "1笔")
        // 擦一笔，撤销掉
        app.buttons["tool-擦除"].tap()
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.5)))
        XCTAssertEqual(canvas.value as? String, "2笔")
        shot("1-brush")
        app.buttons["撤销"].tap()
        XCTAssertEqual(canvas.value as? String, "1笔")

        // 魔术擦：没有笔粗细、贴边；点在已经不在贴纸里的地方，提示从整张开始，不算一步
        app.buttons["tool-魔术擦"].tap()
        XCTAssertFalse(app.buttons["snapToggle"].exists)
        let outside = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        outside.tap()
        XCTAssertTrue(app.staticTexts["touchUpNotice"].waitForExistence(timeout: 2) || app.otherElements["touchUpNotice"].exists)
        XCTAssertEqual(canvas.value as? String, "1笔")
        // 从整张开始，再点就擦得到
        app.buttons["从整张开始"].tap()
        XCTAssertEqual(canvas.value as? String, "2笔")
        outside.tap()
        XCTAssertEqual(canvas.value as? String, "3笔")
        XCTAssertTrue(app.buttons["tool-魔术擦"].isSelected)
        shot("2-magic")
        // 只留这块：点一下的工具，没有笔粗细；点在刚擦掉的地方提示一下，不算一步
        app.buttons["tool-只留这块"].tap()
        XCTAssertFalse(app.buttons["snapToggle"].exists)
        outside.tap()
        XCTAssertEqual(canvas.value as? String, "3笔")
        app.navigationBars["编辑主体"].buttons["完成"].tap()

        XCTAssertTrue(app.buttons["编辑主体"].staticTexts["已编辑"].waitForExistence(timeout: 3)
                      || app.staticTexts["已编辑"].waitForExistence(timeout: 1), "改过之后按钮显示已编辑")
        XCTAssertTrue(stick.isEnabled, "编辑出来的部分可以直接贴")
        shot("3-picker")

        // 重开：每一步都还在
        app.buttons["编辑主体"].firstMatch.tap()
        XCTAssertEqual(app.otherElements["touchUpCanvas"].value as? String, "3笔")
        app.navigationBars["编辑主体"].buttons["取消"].tap()

        stick.tap()
        XCTAssertTrue(subjectSeg.waitForNonExistence(timeout: 5), "贴上后回到手账页")
        shot("3-page")
    }
}
