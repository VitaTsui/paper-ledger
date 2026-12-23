import XCTest

/// 多选：选中一个后点「多选」，再点别的元素加入；拖其中任意一个，整组一起移动，没选的不动
final class GroupMoveTests: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
    func shot(_ n: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("group-\(n).png"))
    }

    private func add(_ app: XCUIApplication, _ amount: String) {
        app.buttons["记一笔"].firstMatch.tap()
        app.enterAmount(amount)
        app.buttons["保存"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["-¥\(amount)"].firstMatch.waitForExistence(timeout: 3))
    }

    func testMoveSeveralTogether() {
        let app = XCUIApplication()
        app.launchClean()
        add(app, "11"); add(app, "22"); add(app, "33")
        let a = app.staticTexts["-¥11"].firstMatch, b = app.staticTexts["-¥22"].firstMatch, c = app.staticTexts["-¥33"].firstMatch

        a.press(forDuration: 0.8)
        app.buttons["多选"].firstMatch.tap()
        XCTAssertTrue(app.buttons["全选"].waitForExistence(timeout: 2), "进入多选")
        b.tap()
        sleep(1)
        shot("1-selected")
        let a0 = a.frame, b0 = b.frame, c0 = c.frame

        // 拖 b：a、b 一起动，c 不动
        let start = b.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 40, dy: 60)), withVelocity: 300, thenHoldForDuration: 0.2)
        sleep(1)
        shot("2-moved")
        let da = CGVector(dx: a.frame.midX - a0.midX, dy: a.frame.midY - a0.midY)
        let db = CGVector(dx: b.frame.midX - b0.midX, dy: b.frame.midY - b0.midY)
        XCTAssertGreaterThan(db.dy, 40, "拖的那张跟手移动")
        XCTAssertEqual(da.dx, db.dx, accuracy: 1, "同组的一起移动，位移相同")
        XCTAssertEqual(da.dy, db.dy, accuracy: 1)
        XCTAssertEqual(c.frame.midX, c0.midX, accuracy: 0.5, "没选的不动")
        XCTAssertEqual(c.frame.midY, c0.midY, accuracy: 0.5)

        // 点一下 a：移出这一组；再拖 b，a 不动
        a.tap()
        let a1 = a.frame
        let s2 = b.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        s2.press(forDuration: 0.05, thenDragTo: s2.withOffset(CGVector(dx: -30, dy: -40)), withVelocity: 300, thenHoldForDuration: 0.2)
        sleep(1)
        XCTAssertEqual(a.frame.midY, a1.midY, accuracy: 0.5, "移出后不再跟着动")

        app.buttons["完成"].firstMatch.tap()
        XCTAssertTrue(app.buttons["记一笔"].waitForExistence(timeout: 2), "退出多选回到默认底栏")
    }

    /// 整组放大：两张卡片之间的距离和各自大小一起变大；整组右转：外框角度跟着变
    func testScaleAndRotateTogether() {
        let app = XCUIApplication()
        app.launchClean()
        add(app, "11"); add(app, "22")
        let a = app.staticTexts["-¥11"].firstMatch, b = app.staticTexts["-¥22"].firstMatch
        a.press(forDuration: 0.8)
        app.buttons["多选"].firstMatch.tap()
        b.tap()
        sleep(1)
        let gap0 = hypot(a.frame.midX - b.frame.midX, a.frame.midY - b.frame.midY)
        let w0 = a.frame.width
        app.buttons["放大"].firstMatch.tap()
        app.buttons["放大"].firstMatch.tap()
        sleep(1)
        shot("3-zoomed")
        let gap1 = hypot(a.frame.midX - b.frame.midX, a.frame.midY - b.frame.midY)
        XCTAssertEqual(gap1 / gap0, 1.15 * 1.15, accuracy: 0.08, "间距按整组比例变大")
        XCTAssertEqual(a.frame.width / w0, 1.15 * 1.15, accuracy: 0.08, "各自也一起变大")

        let ang1 = atan2(b.frame.midY - a.frame.midY, b.frame.midX - a.frame.midX)
        let right = app.buttons["右转"].firstMatch
        XCTAssertEqual(right.value as? String, "外框0度", "多选刚开始外框是竖直的")
        right.tap(); right.tap()
        sleep(1)
        shot("4-rotated")
        // 整组右转 30°：两张卡片的连线也转了 30°，距离不变
        let ang2 = atan2(b.frame.midY - a.frame.midY, b.frame.midX - a.frame.midX)
        XCTAssertEqual((ang2 - ang1) * 180 / .pi, 30, accuracy: 4)
        XCTAssertEqual(right.value as? String, "外框30度", "外框跟着整组转")
        let gap2 = hypot(a.frame.midX - b.frame.midX, a.frame.midY - b.frame.midY)
        XCTAssertEqual(gap2, gap1, accuracy: 6)
    }

    /// 全选后逐个点掉：每点一个少一个，不会点了没反应，也不会退出多选
    func testDeselectAfterSelectAll() {
        let app = XCUIApplication()
        app.launchClean()
        add(app, "11"); add(app, "22"); add(app, "33")
        app.staticTexts["-¥11"].firstMatch.press(forDuration: 0.8)
        app.buttons["多选"].firstMatch.tap()
        app.buttons["全选"].firstMatch.tap()
        let hint = { app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '已选'")).firstMatch }
        XCTAssertTrue(hint().waitForExistence(timeout: 2))
        XCTAssertTrue(hint().label.hasPrefix("已选 4 个"), hint().label) // 3 张卡片 + 合计
        for (k, a) in ["11", "22", "33"].enumerated() {
            app.staticTexts["-¥\(a)"].firstMatch.tap()
            let want = "已选 \(3 - k) 个"
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", want)).firstMatch
                .waitForExistence(timeout: 2), "点掉 ¥\(a) 后应是\(want)，实际：\(hint().label)")
            XCTAssertTrue(app.buttons["全选"].exists, "仍在多选里")
        }
    }
}

/// 退出多选：点纸面空白处（外框以外）或「完成」都能退出
final class GroupExitTests: XCTestCase {
    func testTapBlankExitsGroup() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["记一笔"].firstMatch.tap()
        app.enterAmount("11")
        app.buttons["保存"].firstMatch.tap()
        let a = app.staticTexts["-¥11"].firstMatch
        XCTAssertTrue(a.waitForExistence(timeout: 3))
        a.press(forDuration: 0.8)
        app.buttons["多选"].firstMatch.tap()
        XCTAssertTrue(app.buttons["全选"].waitForExistence(timeout: 2))
        let page = app.otherElements["pageCanvas"].firstMatch
        let pf = page.frame
        // 当天那页（中间三分之一）的空白处：底部靠左
        let w = pf.width / 3
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: pf.minX + w + 30, dy: pf.maxY - 30)).tap()
        XCTAssertTrue(app.buttons["记一笔"].waitForExistence(timeout: 2), "点空白处退出多选")
    }

    /// 全选后（外框几乎盖满整页）：点「完成」退出；再进全选，点外框外的空白退出
    func testExitAfterSelectAll() {
        let app = XCUIApplication()
        app.launchClean()
        for a in ["11", "22", "33"] {
            app.buttons["记一笔"].firstMatch.tap()
            app.enterAmount(a)
            app.buttons["保存"].firstMatch.tap()
        }
        let a = app.staticTexts["-¥11"].firstMatch
        XCTAssertTrue(a.waitForExistence(timeout: 3))
        a.press(forDuration: 0.8)
        app.buttons["多选"].firstMatch.tap()
        app.buttons["全选"].firstMatch.tap()
        sleep(1)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()).appendingPathComponent("group-all.png"))
        app.buttons["完成"].firstMatch.tap()
        XCTAssertTrue(app.buttons["记一笔"].waitForExistence(timeout: 2), "全选后点完成退出")

        a.press(forDuration: 0.8)
        app.buttons["多选"].firstMatch.tap()
        app.buttons["全选"].firstMatch.tap()
        sleep(1)
        let pf = app.otherElements["pageCanvas"].firstMatch.frame
        let w = pf.width / 3
        // 外框里的空白（页面中间偏下，没有元素）：点一下退出
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: pf.minX + w * 1.5, dy: pf.minY + pf.height * 0.65)).tap()
        XCTAssertTrue(app.buttons["记一笔"].waitForExistence(timeout: 2), "全选后点外框里的空白退出")
    }
}
