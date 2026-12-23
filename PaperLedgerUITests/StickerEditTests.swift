import XCTest

/// 已贴上的图片贴纸可以再编辑（重新打开选主体 / 拍立得页）
final class StickerEditTests: XCTestCase {
    func testEditPlacedSticker() {
        let app = XCUIApplication()
        app.launchClean()
        app.openImagePicker()
        sleep(3)
        let photo = app.images.matching(NSPredicate(format: "label CONTAINS[c] 'photo' OR label CONTAINS '照片' OR label CONTAINS '写真'")).firstMatch
        if photo.waitForExistence(timeout: 5) { photo.tap() } else { app.scrollViews.images.firstMatch.tap() }
        XCTAssertTrue(app.makePolaroid(), "应进入做贴纸页")
        // 新贴的自动选中：底栏应有「编辑」
        let canvas = app.otherElements["pageCanvas"].firstMatch
        let imagesBefore = canvas.images.count
        let edit = app.buttons["编辑"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 3), "图片贴纸选中后应能编辑")
        edit.tap()
        XCTAssertTrue(app.navigationBars["编辑贴纸"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["segment-拍立得"].isSelected, "编辑时恢复成当时的做法")
        app.buttons["贴上"].firstMatch.tap()
        XCTAssertFalse(app.navigationBars["编辑贴纸"].waitForExistence(timeout: 2))
        // 原地更新，不会多贴一张
        XCTAssertEqual(canvas.images.count, imagesBefore)
    }
}
