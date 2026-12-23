import XCTest

final class DayTotalTests: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
    func shot(_ n: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("total-\(n).png"))
    }

    /// 合计是一个装饰：第一笔账自动贴上、金额实时更新；能换样式、删除、从印章面板加回来
    func testDayTotalDecor() {
        let app = XCUIApplication()
        app.launchClean()
        let total = app.staticTexts["dayTotal"]
        XCTAssertFalse(total.waitForExistence(timeout: 1), "没记账的日子不显示合计")

        app.buttons["记一笔"].firstMatch.tap()
        app.enterAmount("58")
        app.buttons["保存"].firstMatch.tap()
        XCTAssertTrue(total.waitForExistence(timeout: 3))
        XCTAssertTrue(total.label.contains("支出¥58"), total.label)

        app.buttons["记一笔"].firstMatch.tap()
        app.enterAmount("12.5")
        app.buttons["保存"].firstMatch.tap()
        expectation(for: NSPredicate(format: "label CONTAINS %@", "支出¥70.5"), evaluatedWith: total)
        waitForExpectations(timeout: 3)
        shot("1-hand")

        // 长按选中 → 编辑 → 换成小票
        total.press(forDuration: 0.8)
        XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 2))
        app.buttons["编辑"].firstMatch.tap()
        let receipt = app.buttons["合计样式小票"].firstMatch
        XCTAssertTrue(receipt.waitForExistence(timeout: 2))
        receipt.tap()
        sleep(1)
        app.buttons["放大"].firstMatch.tap()
        shot("2-receipt")

        // 删除后不再自动出现，再记一笔也不会
        app.buttons["删除"].firstMatch.tap()
        XCTAssertFalse(total.waitForExistence(timeout: 1))
        app.buttons["记一笔"].firstMatch.tap()
        app.enterAmount("3")
        app.buttons["保存"].firstMatch.tap()
        sleep(1)
        XCTAssertFalse(total.exists, "删掉合计后，再记账不应自动加回来")

        // 从印章面板加回来（标签样式）
        app.buttons["印章"].firstMatch.tap()
        let tag = app.buttons["合计标签"].firstMatch
        XCTAssertTrue(tag.waitForExistence(timeout: 3))
        tag.tap()
        XCTAssertTrue(total.waitForExistence(timeout: 3))
        XCTAssertTrue(total.label.contains("支出¥73.5"), total.label)
        shot("3-tag")
    }
}
