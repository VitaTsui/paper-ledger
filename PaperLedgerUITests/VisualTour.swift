import XCTest

/// 截图巡检：工具栏、文字样式、样式预览、我的贴纸管理
final class VisualTour: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
    func shot(_ n: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("v-\(n).png"))
    }

    func testTextStyles() {
        let app = XCUIApplication()
        app.launchClean()
        shot("0-bar")
        for (i, style) in ["对话气泡", "糖果气泡", "手绘气泡", "思考云", "线条云", "点点气泡", "布标签", "吊牌", "票根", "缎带", "纸胶带", "标题旗"].enumerated() {
            app.buttons["文字"].firstMatch.tap()
            let editor = app.textViews.firstMatch
            XCTAssertTrue(editor.waitForExistence(timeout: 3))
            editor.typeText("今天吃到好吃的面")
            let b = app.buttons["样式\(style)"].firstMatch
            var tries = 0
            while !b.isHittable && tries < 10 {
                app.scrollViews.containing(.button, identifier: "样式无").firstMatch.swipeLeft()
                tries += 1
            }
            b.tap()
            if i == 4 { sleep(1); shot("1-style-row") }
            app.buttons["贴上"].firstMatch.tap()
            app.buttons["完成"].firstMatch.tap()   // 退出编辑状态，截干净的样子
            sleep(1)
            shot("2-\(i)")
            // 长按选中后删除，给下一条腾位置
            let t = app.staticTexts["今天吃到好吃的面"].firstMatch
            t.press(forDuration: 0.8)
            sleep(1)
            app.buttons["删除"].firstMatch.tap()
            sleep(1)
        }
    }

    func testMyStickersManage() {
        let app = XCUIApplication()
        app.launchClean()
        app.openImagePicker()
        sleep(3)
        let photo = app.images.matching(NSPredicate(format: "label CONTAINS[c] 'photo' OR label CONTAINS '照片' OR label CONTAINS '写真'")).firstMatch
        if photo.waitForExistence(timeout: 5) { photo.tap() } else { app.scrollViews.images.firstMatch.tap() }
        XCTAssertTrue(app.makePolaroid())
        sleep(1)
        shot("2b-after-polaroid")
        app.buttons["完成"].firstMatch.tap()
        sleep(1)
        shot("2c-after-done")
        app.buttons["贴纸"].firstMatch.tap()
        app.buttons["segment-图片"].tap()
        app.buttons["管理"].firstMatch.tap()
        sleep(1)
        shot("3-manage")
        app.buttons["删除这张贴纸"].firstMatch.tap()
        sleep(1)
        shot("4-confirm")
        XCTAssertTrue(app.staticTexts["删除这张贴纸？"].exists)
        app.buttons["paperConfirm.cancel"].tap()
        app.buttons["完成"].firstMatch.tap()
        sleep(1)

        // 长按贴纸：弹纸质确认框（不是系统菜单），取消后贴纸还在、面板也没关
        // 页面上也贴着一张「拍立得」；只找面板（滚动区）里的那张
        let sticker = app.scrollViews.buttons["拍立得"].firstMatch
        XCTAssertTrue(sticker.waitForExistence(timeout: 2))
        sticker.press(forDuration: 0.8)
        XCTAssertTrue(app.staticTexts["删除这张贴纸？"].waitForExistence(timeout: 2), "长按应弹出确认")
        shot("5-longpress-confirm")
        app.buttons["paperConfirm.cancel"].tap()
        sleep(1)
        XCTAssertTrue(sticker.exists, "取消后贴纸还在，面板没关")
        sticker.press(forDuration: 0.8)
        XCTAssertTrue(app.staticTexts["删除这张贴纸？"].waitForExistence(timeout: 2), "再次长按应弹出确认")
        app.buttons["paperConfirm.confirm"].tap()
        XCTAssertTrue(sticker.waitForNonExistence(timeout: 2))
    }
}
