import XCTest

final class DecorTabsTests: XCTestCase {
    /// 四个标签页的内容起点一致：第一个分组标题的位置相同
    func testTabsShareContentTop() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["贴纸"].firstMatch.tap()
        let firsts: [(String, String)] = [("贴纸", "心情 · 48"), ("图片", "我的贴纸"), ("印章", "合计"), ("胶带", "斜纹"), ("纸张", "基础")]
        var ys: [CGFloat] = []
        for (tab, title) in firsts {
            app.buttons["segment-\(tab)"].tap()
            let el = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
            XCTAssertTrue(el.waitForExistence(timeout: 2), "\(tab) 页没有「\(title)」")
            ys.append(el.frame.minY)
        }
        XCTAssertEqual(Set(ys.map { Int($0.rounded()) }).count, 1, "各页内容起点不一致：\(ys)")
    }

    /// 录屏用：在贴纸格子上按住后上滑
    func testScrollStickers() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["贴纸"].firstMatch.tap()
        let title = app.navigationBars["装饰"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 2))
        sleep(1)
        let start = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 230))
        start.press(forDuration: 0.3, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -150)),
                    withVelocity: .slow, thenHoldForDuration: 0.5)
        sleep(1)
        XCTAssertTrue(title.exists, "滑动不应选中贴纸（面板应该还在）")
    }

    /// 滑动停稳后，正常速度点一个贴纸（按下会被记录）：应该选中并关闭面板
    func testNormalTapAfterScrollStillPicks() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["贴纸"].firstMatch.tap()
        let title = app.navigationBars["装饰"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 2))
        let start = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 230))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -120)))
        sleep(1)
        start.press(forDuration: 0.25)
        XCTAssertTrue(title.waitForNonExistence(timeout: 2), "滑动停稳后的正常点击应该选中贴纸")
    }
}
