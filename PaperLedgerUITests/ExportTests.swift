import XCTest

/// 导出图片：默认单页；点四周的 + 上下左右拼别的日期，导出图大小 = 拼出的格子数 × 一页
final class ExportTests: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
    func shot(_ n: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("export-\(n).png"))
    }

    /// 状态行「N 页 · W×H」
    func status(_ app: XCUIApplication, pages: Int) -> (Int, Int) {
        let s = app.staticTexts["exportStatus"]
        let ok = NSPredicate(format: "label BEGINSWITH %@", "\(pages) 页 · ")
        expectation(for: ok, evaluatedWith: s)
        waitForExpectations(timeout: 15)
        let wh = s.label.components(separatedBy: " · ")[1].components(separatedBy: "×").map { Int($0)! }
        return (wh[0], wh[1])
    }

    func pickDay(_ app: XCUIApplication, _ d: Int) {
        let m = Calendar.current.component(.month, from: .now)
        let name = "\(m)月\(d)日"
        let cell = app.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", name, name + "，")).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 3))
        cell.tap()
    }

    func testStitchPagesAnyDirection() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["印章"].firstMatch.tap()
        app.buttons["省钱!"].firstMatch.tap()
        app.buttons["完成"].firstMatch.tap()

        app.buttons["导出图片"].firstMatch.tap()
        let (w, h) = status(app, pages: 1)
        XCTAssertGreaterThan(w, 0)
        XCTAssertTrue(app.buttons["分享"].exists)

        app.buttons["exportAdd_1_0"].tap()             // 右边
        pickDay(app, 1)
        var (w2, h2) = status(app, pages: 2)
        XCTAssertEqual(w2, w * 2); XCTAssertEqual(h2, h)

        app.buttons["exportAdd_0_1"].tap()             // 下面
        pickDay(app, 2)
        (w2, h2) = status(app, pages: 3)
        XCTAssertEqual(w2, w * 2); XCTAssertEqual(h2, h * 2)

        app.buttons["exportAdd_-1_0"].tap()            // 左边
        pickDay(app, 3)
        (w2, h2) = status(app, pages: 4)
        XCTAssertEqual(w2, w * 3); XCTAssertEqual(h2, h * 2)
        shot("board")

        // 移除右边那页：宽度缩回两页
        app.buttons["exportPage_1_0"].tap()
        app.buttons["移除这一页"].firstMatch.tap()
        (w2, h2) = status(app, pages: 3)
        XCTAssertEqual(w2, w * 2); XCTAssertEqual(h2, h * 2)
    }
}

/// 存到相册有明显提示；放大预览；日期印在图上，能挪、缩放、旋转
final class ExportExtrasTests: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
    func shot(_ n: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("export-\(n).png"))
    }

    func testSaveToastZoomAndDateMark() {
        let app = XCUIApplication()
        // 相册权限弹窗：点允许
        addUIInterruptionMonitor(withDescription: "photos") { alert in
            for b in ["允许完全访问", "允许", "Allow Full Access", "Allow", "好"] where alert.buttons[b].exists {
                alert.buttons[b].tap(); return true
            }
            return false
        }
        app.launchClean()
        app.buttons["导出图片"].firstMatch.tap()
        let status = app.staticTexts["exportStatus"]
        expectation(for: NSPredicate(format: "label BEGINSWITH '1 页'"), evaluatedWith: status)
        waitForExpectations(timeout: 15)

        // 默认不印日期，也就没有周几、农历开关；打开「印日期」后两者默认关，再打开农历
        let printDate = app.buttons["印日期"].firstMatch
        XCTAssertEqual(printDate.value as? String, "关")
        XCTAssertFalse(app.buttons["周几"].exists)
        printDate.tap()
        XCTAssertEqual(printDate.value as? String, "开")
        XCTAssertEqual(app.buttons["周几"].value as? String, "关")
        XCTAssertEqual(app.buttons["农历"].value as? String, "关")
        app.buttons["农历"].tap()
        XCTAssertEqual(app.buttons["农历"].value as? String, "开")
        // 调位置：和贴纸一样，拖日期挪位置、拖角缩放
        app.buttons["exportPage_0_0"].tap()
        app.buttons["调日期位置"].firstMatch.tap()
        let canvas = app.otherElements["dateMarkCanvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 3))
        let mark = app.otherElements["dateMark"].firstMatch
        XCTAssertTrue(mark.exists)
        let before = canvas.value as? String ?? ""
        XCTAssertTrue(before.contains("大小100"), before)
        // 拖日期本身到页面中间
        mark.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        let moved = canvas.value as? String ?? ""
        XCTAssertFalse(moved.hasPrefix("位置22,6"), moved)
        XCTAssertTrue(moved.contains("大小100"), "拖日期只挪位置：\(moved)")
        // 拖右下角手柄（框外 8 + 6pt）往外：变大
        let f = mark.frame
        let corner = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.maxX + 12, dy: f.maxY + 12))
        corner.press(forDuration: 0.1, thenDragTo: corner.withOffset(CGVector(dx: 80, dy: 20)))
        let scaled = canvas.value as? String ?? ""
        XCTAssertFalse(scaled.contains("大小100"), "拖角应该缩放：\(scaled)")
        // 按钮：还原后放大两次、右转一次
        app.buttons["还原"].tap()
        app.buttons["放大"].tap(); app.buttons["放大"].tap()
        app.buttons["右转"].tap()
        let after = canvas.value as? String ?? ""
        XCTAssertTrue(after.contains("角度15"), after)
        XCTAssertTrue(after.contains("大小132"), after)
        shot("mark-edit")
        app.buttons["完成"].firstMatch.tap()
        expectation(for: NSPredicate(format: "label BEGINSWITH '1 页'"), evaluatedWith: status)
        waitForExpectations(timeout: 15)

        // 拼一页再用右上角的 × 移除（纸质确认框）
        app.buttons["exportAdd_1_0"].tap()
        let m = Calendar.current.component(.month, from: .now)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "\(m)月1日")).firstMatch.tap()
        expectation(for: NSPredicate(format: "label BEGINSWITH '2 页'"), evaluatedWith: status)
        waitForExpectations(timeout: 15)
        app.buttons["exportRemove_1_0"].tap()
        app.buttons["paperConfirm.confirm"].tap()
        expectation(for: NSPredicate(format: "label BEGINSWITH '1 页'"), evaluatedWith: status)
        waitForExpectations(timeout: 15)

        // 放大预览
        app.buttons["放大预览"].tap()
        XCTAssertTrue(app.buttons["关闭预览"].waitForExistence(timeout: 3), "放大预览打开了")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()
        sleep(1)
        shot("zoom")
        app.buttons["关闭预览"].tap()

        // 存到相册：中间弹出「已存到相册」
        app.buttons["存到相册"].tap()
        // 相册权限已允许时直接存；第一次会有系统弹窗，由上面的处理器点允许
        let toast = app.descendants(matching: .any)["exportToast"].firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: 8), "存好后要有提示")
        shot("saved")
        XCTAssertTrue(toast.label.contains("已存到相册"), toast.label)
    }
}
