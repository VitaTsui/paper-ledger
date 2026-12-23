import XCTest

/// 贴纸伸到相邻那一页：在那一页也能选中、编辑它（还是原来那一天的同一个元素）
final class CrossPageEditTests: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
    func shot(_ n: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("crosspage-\(n).png"))
    }

    func testEditOverhangFromNextDay() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["记一笔"].firstMatch.tap()
        app.enterAmount("11")
        app.buttons["保存"].firstMatch.tap()
        let card = app.staticTexts["-¥11"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 3))
        let page = app.otherElements["pageCanvas"].firstMatch

        // 长按卡片后拖到页面最右边：一半伸进后一天
        let from = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let to = page.coordinate(withNormalizedOffset: CGVector(dx: 1.15, dy: 0.5))
        from.press(forDuration: 0.8, thenDragTo: to)
        app.buttons["完成"].firstMatch.tap()
        sleep(1)
        let w0 = card.frame.width
        let cardMidY = card.frame.midY
        shot("1-today")

        app.buttons["后一天"].firstMatch.tap()
        sleep(1)
        XCTAssertTrue(app.buttons["记一笔"].exists && !app.buttons["放大"].exists, "翻到后一天，什么都没选中")
        shot("2-nextday")
        // 后一天页面左边缘：前一天的卡片伸过来的部分，长按选中
        let strip = page.frame // 三页并排的整条，取景框是中间三分之一
        let pf = CGRect(x: strip.minX + strip.width / 3, y: strip.minY, width: strip.width / 3, height: strip.height)
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: pf.minX + 18, dy: cardMidY))
            .press(forDuration: 0.8)
        XCTAssertTrue(app.buttons["放大"].waitForExistence(timeout: 2), "在后一天选中了伸过来的卡片")
        shot("3-selected")
        app.buttons["放大"].firstMatch.tap()
        app.buttons["放大"].firstMatch.tap()
        app.buttons["完成"].firstMatch.tap()

        app.buttons["前一天"].firstMatch.tap()
        sleep(1)
        XCTAssertTrue(card.waitForExistence(timeout: 2), "回到原来那一天，卡片还在")
        XCTAssertEqual(card.frame.width / w0, 1.15 * 1.15, accuracy: 0.08, "改的是同一张卡片")
        shot("4-back")
    }

    /// 后一天里把前一天伸过来的文字整个拖进来：它改成属于后一天；账目卡片拖不过来（跟着账目日期）
    func testDragOverhangIntoThisDay() {
        let app = XCUIApplication()
        app.launchClean()
        let page = app.otherElements["pageCanvas"].firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 3))
        let strip = page.frame // 三页并排的整条，取景框是中间三分之一
        let pf = CGRect(x: strip.minX + strip.width / 3, y: strip.minY, width: strip.width / 3, height: strip.height)
        // 前一天（今天）：一段文字、一张卡片，都拖到右边缘伸进后一天
        app.buttons["文字"].firstMatch.tap()
        app.textViews.firstMatch.typeText("跨页搬家")
        app.buttons["贴上"].firstMatch.tap()
        app.buttons["完成"].firstMatch.tap()
        let note = app.staticTexts["跨页搬家"].firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 3))
        app.buttons["记一笔"].firstMatch.tap()
        app.enterAmount("11")
        app.buttons["保存"].firstMatch.tap()
        let card = app.staticTexts["-¥11"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 3))
        for (el, dy) in [(note, 0.3), (card, 0.6)] {
            el.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.8, thenDragTo: app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: pf.maxX + 60, dy: pf.minY + pf.height * dy)))
            app.buttons["完成"].firstMatch.tap()
            sleep(1)
        }
        let noteY = note.frame.midY, cardY = card.frame.midY
        shot("5-edge")

        app.buttons["后一天"].firstMatch.tap()
        sleep(1)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        for y in [noteY, cardY] {
            // 按住伸过来的部分，拖到这一页中间
            origin.withOffset(CGVector(dx: pf.minX + 12, dy: y))
                .press(forDuration: 0.8, thenDragTo: origin.withOffset(CGVector(dx: pf.midX, dy: y)))
            if app.buttons["完成"].waitForExistence(timeout: 1) { app.buttons["完成"].firstMatch.tap() }
            sleep(1)
        }
        shot("6-moved")
        XCTAssertTrue(pf.contains(CGPoint(x: note.frame.midX, y: note.frame.midY)), "文字进了这一页：\(note.frame)")
        XCTAssertLessThan(card.frame.midX, pf.minX + 40, "卡片还在前一天，只能停在边上：\(card.frame)")

        app.buttons["前一天"].firstMatch.tap()
        sleep(1)
        XCTAssertGreaterThan(note.frame.minX, pf.maxX - 1, "回到前一天，文字已经不在这一页了：\(note.frame)")
        XCTAssertTrue(pf.contains(CGPoint(x: card.frame.midX, y: card.frame.midY)), "卡片还在前一天")
        shot("7-back")
    }
}
