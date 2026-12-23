import XCTest

/// 新建分类：不预选图标；没选图标不能保存；点一个图标只亮一个（同一图标不会出现在两组）
final class CategoryIconPickTests: XCTestCase {
    func testNewCategoryStartsUnselected() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["预算"].firstMatch.tap()
        app.swipeUp()
        app.buttons.containing(NSPredicate(format: "label CONTAINS '分类管理'")).firstMatch.tap()
        app.buttons["新建"].firstMatch.tap()

        let selected = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '图标' AND selected == true"))
        XCTAssertEqual(selected.count, 0, "新建分类不应预选图标")

        app.textFields["分类名称"].tap()
        app.textFields["分类名称"].typeText("快递费")
        let save = app.buttons["保存"].firstMatch
        XCTAssertFalse(save.isEnabled, "没选图标不能保存")

        let pkg = app.buttons["图标package"]
        var tries = 0
        while !pkg.isHittable && tries < 8 { app.swipeUp(); tries += 1 }
        XCTAssertEqual(app.buttons.matching(identifier: "图标package").count, 1, "同一图标只应出现一次")
        pkg.tap()
        XCTAssertEqual(selected.count, 1)
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(app.navigationBars["分类管理"].waitForExistence(timeout: 3), "保存后回到分类列表")
        app.swipeUp(); app.swipeUp()
        XCTAssertTrue(app.staticTexts["快递费"].waitForExistence(timeout: 3), "新分类排在列表最后")
    }
}
