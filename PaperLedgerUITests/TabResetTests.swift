import XCTest

/// 切换标签回来是默认界面，不保留离开时的状态
final class TabResetTests: XCTestCase {
    func testJournalResetsToTodayAfterTabSwitch() {
        let app = XCUIApplication()
        app.launchClean()
        let cal = Calendar.current
        let today = "\(cal.component(.month, from: .now))月\(cal.component(.day, from: .now))日"
        XCTAssertTrue(app.staticTexts[today].waitForExistence(timeout: 3))
        app.buttons["下一天"].exists ? app.buttons["下一天"].tap() : ()
        // 用日期栏右箭头翻到明天
        let header = app.staticTexts[today].firstMatch
        let right = header.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: 70, dy: 0))
        right.tap()
        sleep(1)
        XCTAssertFalse(app.staticTexts[today].exists, "应已翻到别的日期")
        app.buttons["统计"].firstMatch.tap()
        app.buttons["手账"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts[today].waitForExistence(timeout: 3), "切回手账应回到今天")
    }
}
