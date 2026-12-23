import XCTest

/// 分类可单独设置手账卡片颜色（卡片底色和胶带一起变）
final class CardColorTests: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
    func shot(_ n: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("card-\(n).png"))
    }

    func testCardColorPerCategory() {
        let app = XCUIApplication()
        app.launchClean()
        // 先记一笔餐饮，手账页上会出现它的卡片
        app.buttons["记一笔"].firstMatch.tap()
        app.enterAmount("26.5")
        app.buttons.containing(NSPredicate(format: "label CONTAINS '餐饮'")).firstMatch.tap()
        app.buttons["保存"].firstMatch.tap()
        sleep(1)
        let canvas = app.otherElements["pageCanvas"].firstMatch
        let before = canvas.screenshot().pngRepresentation
        shot("0-before")

        app.buttons["预算"].firstMatch.tap()
        app.swipeUp()
        app.buttons.containing(NSPredicate(format: "label CONTAINS '分类管理'")).firstMatch.tap()
        app.buttons.containing(NSPredicate(format: "label CONTAINS '餐饮'")).firstMatch.tap()
        let blue = app.buttons["卡片颜色#7FA7C9"].firstMatch
        var tries = 0
        while !blue.isHittable && tries < 3 { app.swipeUp(); tries += 1 }
        blue.tap()
        sleep(1)
        shot("1-editor")
        app.buttons["保存"].firstMatch.tap()

        app.buttons["手账"].firstMatch.tap()
        sleep(1)
        shot("2-after")
        XCTAssertNotEqual(canvas.screenshot().pngRepresentation, before, "改了卡片颜色，手账页上的卡片应跟着变")
    }
}
