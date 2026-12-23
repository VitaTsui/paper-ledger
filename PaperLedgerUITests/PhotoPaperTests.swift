import XCTest

/// 用照片做纸张：原图铺满 / 明信片；照片纸在所有元素下面，换回普通纸后照片去掉
final class PhotoPaperTests: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
    func shot(_ n: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("paper-\(n).png"))
    }

    func pickPhoto(_ app: XCUIApplication, _ mode: String) {
        app.buttons["纸张"].firstMatch.tap()               // 和其他装饰一样打开装饰面板
        let chip = app.buttons["用照片做纸张"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 3))
        chip.tap()
        sleep(3)
        let photo = app.images.matching(NSPredicate(format: "label CONTAINS[c] 'photo' OR label CONTAINS '照片' OR label CONTAINS '写真'")).firstMatch
        if photo.waitForExistence(timeout: 5) { photo.tap() } else { app.scrollViews.images.firstMatch.tap() }
        sleep(2)
        shot("pick-\(mode)")
        let b = app.buttons[mode].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 8))
        b.tap()
        sleep(1)
    }

    /// 纸张面板里点「照片纸换做法」，在做纸张页选另一种做法
    func convert(_ app: XCUIApplication, _ mode: String) {
        app.buttons["纸张"].firstMatch.tap()
        let edit = app.buttons["照片纸换做法"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 3), "照片纸可以换做法")
        edit.tap()
        let b = app.buttons[mode].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 8))
        b.tap()
        sleep(1)
    }

    func testPhotoPaper() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["印章"].firstMatch.tap()
        app.buttons["省钱!"].firstMatch.tap()
        app.buttons["完成"].firstMatch.tap()
        let canvas = app.otherElements["pageCanvas"].firstMatch
        let plain = canvas.screenshot().pngRepresentation

        pickPhoto(app, "原图铺满")
        shot("1-original")
        XCTAssertNotEqual(canvas.screenshot().pngRepresentation, plain)
        XCTAssertTrue(app.staticTexts["省钱!"].exists, "照片纸在元素下面，印章还在")

        // 纸张面板：「换做法」格子不能撑出去盖住左右两格；原图铺满时底纸被盖住，点阵不算当前的纸
        let original = canvas.screenshot().pngRepresentation
        app.buttons["纸张"].firstMatch.tap()
        let edit = app.buttons["照片纸换做法"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 3))
        let left = app.buttons["用照片做纸张"].firstMatch.frame
        let dot = app.buttons.containing(NSPredicate(format: "label CONTAINS '点阵'")).firstMatch
        shot("1b-panel")
        XCTAssertLessThanOrEqual(left.maxX, edit.frame.minX, "换做法格子盖住了左边一格：\(left) \(edit.frame)")
        XCTAssertLessThanOrEqual(edit.frame.maxX, dot.frame.minX, "换做法格子盖住了右边一格：\(edit.frame) \(dot.frame)")
        XCTAssertFalse(dot.isSelected, "原图铺满时点阵不该是选中的样子")
        app.buttons["关闭"].firstMatch.tap()
        sleep(1)

        // 不重新挑照片，直接换做法：原图铺满 → 明信片 → 再换回原图铺满，和第一次一模一样
        convert(app, "明信片")
        shot("2-postcard")
        XCTAssertNotEqual(canvas.screenshot().pngRepresentation, original, "换成了明信片")
        convert(app, "原图铺满")
        XCTAssertEqual(canvas.screenshot().pngRepresentation, original, "换回原图铺满，用的还是同一张原照片")
        convert(app, "明信片")

        // 选回普通纸：照片去掉
        app.buttons["纸张"].firstMatch.tap()
        app.buttons.containing(NSPredicate(format: "label CONTAINS '点阵'")).firstMatch.tap()
        sleep(1)
        shot("3-back")
        XCTAssertEqual(canvas.screenshot().pngRepresentation, plain, "选回点阵纸后照片应去掉")
    }
}
