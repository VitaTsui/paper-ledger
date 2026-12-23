import XCTest

/// 双指缩放 / 旋转只作用于选中（编辑中）的元素
final class DirectGestureTests: XCTestCase {
    func testPinchOnlyAffectsSelected() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["印章"].firstMatch.tap()
        app.buttons["省钱!"].firstMatch.tap()          // 新贴的自动选中
        let stamp = app.staticTexts["省钱!"].firstMatch
        XCTAssertTrue(stamp.waitForExistence(timeout: 2))
        sleep(1)

        let w0 = stamp.frame.width
        stamp.pinch(withScale: 2.0, velocity: 1.0)
        sleep(1)
        XCTAssertGreaterThan(stamp.frame.width, w0 * 1.5, "选中时双指放大应生效")

        app.buttons["完成"].firstMatch.tap()          // 取消选中
        sleep(1)
        // 读屏报告的范围随选中状态变化，量 frame 不可靠；直接比对纸面截图像素
        let canvas = app.otherElements["pageCanvas"].firstMatch
        let before = canvas.screenshot().pngRepresentation
        // 正常速度的双指缩小：手指一落下就在动，不会触发长按选中
        stamp.pinch(withScale: 0.5, velocity: -6.0)
        sleep(1)
        XCTAssertFalse(app.buttons["右转"].exists, "正常速度的双指缩放不应选中元素")
        XCTAssertEqual(canvas.screenshot().pngRepresentation, before, "未选中时双指不应改变纸面")
    }
}
