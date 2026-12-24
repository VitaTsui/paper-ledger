import XCTest

/// 抠图贴纸的大图预览放到最大（20 倍）不能闪退
final class PreviewZoomTests: XCTestCase {
    func testCutoutPreviewMaxZoomDoesNotCrash() {
        let app = XCUIApplication()
        app.launchArguments += ["-fakeSubjects"]
        app.launchClean()
        app.buttons["贴纸"].firstMatch.tap()
        app.buttons["segment-图片"].tap()
        app.buttons.containing(NSPredicate(format: "label CONTAINS '从相册选图'")).firstMatch.tap()
        let photo = app.images.matching(NSPredicate(format: "label CONTAINS[c] 'photo' OR label CONTAINS '照片' OR label CONTAINS '写真'")).firstMatch
        if photo.waitForExistence(timeout: 8) { photo.tap() } else { app.scrollViews.images.firstMatch.tap() }
        // 整张做成抠图贴纸（有白边和阴影的那种成品）
        let edit = app.buttons["编辑主体"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 8))
        edit.tap()
        app.buttons["从整张开始"].tap()
        app.navigationBars["编辑主体"].buttons["完成"].tap()
        app.buttons["预览和裁剪"].tap()
        let result = app.otherElements["subjectPreview.result"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 3))
        for _ in 0..<4 { result.pinch(withScale: 4, velocity: 3) }
        let v = result.value as? String ?? ""
        XCTAssertTrue(app.state == .runningForeground, "放大到 \(v) 时闪退")
        XCTAssertTrue(v.hasPrefix("2000%"), "放到最大：\(v)")
        result.pinch(withScale: 0.1, velocity: -3)
        XCTAssertTrue(app.state == .runningForeground, "缩回来时闪退")
    }

    /// 手账页上选中抠图贴纸，双指捏到极小（远小于最小 0.4 倍）不能闪退
    func testPagePinchShrinkCutoutDoesNotCrash() {
        let app = XCUIApplication()
        app.launchArguments += ["-fakeSubjects"]
        app.launchClean()
        app.buttons["贴纸"].firstMatch.tap()
        app.buttons["segment-图片"].tap()
        app.buttons.containing(NSPredicate(format: "label CONTAINS '从相册选图'")).firstMatch.tap()
        let photo = app.images.matching(NSPredicate(format: "label CONTAINS[c] 'photo' OR label CONTAINS '照片' OR label CONTAINS '写真'")).firstMatch
        if photo.waitForExistence(timeout: 8) { photo.tap() } else { app.scrollViews.images.firstMatch.tap() }
        let edit = app.buttons["编辑主体"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 8))
        edit.tap()
        app.buttons["从整张开始"].tap()
        app.navigationBars["编辑主体"].buttons["完成"].tap()
        app.buttons["贴上"].firstMatch.tap()
        sleep(2)
        let page = app.windows.firstMatch
        for _ in 0..<6 { page.pinch(withScale: 0.02, velocity: -0.5) }
        sleep(1)
        XCTAssertTrue(app.state == .runningForeground, "捏小时闪退")
        for _ in 0..<2 { page.pinch(withScale: 30, velocity: 5) }
        sleep(1)
        XCTAssertTrue(app.state == .runningForeground, "放大时闪退")
    }
}
