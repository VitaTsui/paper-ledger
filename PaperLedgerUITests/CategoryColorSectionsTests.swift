import XCTest

/// 分类编辑页：分类颜色（图标、统计图）和手账卡片颜色分开，各有预览；卡片默认跟随分类颜色
final class CategoryColorSectionsTests: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
    func shot(_ n: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("catcolor-\(n).png"))
    }

    func testCategoryAndCardColorsAreSeparate() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["预算"].firstMatch.tap()
        app.swipeUp()
        app.buttons.containing(NSPredicate(format: "label CONTAINS '分类管理'")).firstMatch.tap()
        app.buttons.containing(NSPredicate(format: "label CONTAINS '餐饮'")).firstMatch.tap()

        let follow = app.buttons["卡片颜色跟随分类颜色"].firstMatch
        XCTAssertTrue(follow.waitForExistence(timeout: 3))
        XCTAssertTrue(follow.isSelected, "默认跟随分类颜色")
        XCTAssertTrue(app.otherElements["分类颜色预览"].exists || app.staticTexts["统计图"].exists, "分类颜色要有自己的预览")
        shot("1-follow")

        // 关掉跟随，自己挑卡片颜色；之后改分类颜色，卡片颜色保持不变
        var n = 0
        while !follow.isHittable && n < 3 { app.swipeUp(); n += 1 }
        follow.tap()
        XCTAssertFalse(follow.isSelected)
        let blue = app.buttons["卡片颜色#7FA7C9"].firstMatch
        blue.tap()
        XCTAssertTrue(blue.isSelected)
        let pink = app.buttons["分类颜色#E5989B"].firstMatch
        n = 0
        while !pink.isHittable && n < 3 { app.swipeDown(); n += 1 }
        pink.tap()
        XCTAssertTrue(app.buttons["分类颜色#E5989B"].firstMatch.isSelected)
        XCTAssertTrue(blue.isSelected, "改分类颜色不影响已单独设置的卡片颜色")
        n = 0
        while !follow.isHittable && n < 3 { app.swipeUp(); n += 1 }
        shot("2-custom")

        // 再打开跟随：卡片色板不再选中任何一个
        follow.tap()
        XCTAssertTrue(follow.isSelected)
        XCTAssertFalse(blue.isSelected)
    }
}
