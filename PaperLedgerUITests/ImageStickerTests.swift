import XCTest

/// 从相册选图 → 做贴纸页。模拟器上抠主体不可用，自动换成「原图」；这里走「拍立得」和「原图」
final class ImageStickerTests: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
    func shot(_ n: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("img-\(n).png"))
    }

    func testPickPhotoMakePolaroid() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["贴纸"].firstMatch.tap()
        app.buttons["segment-图片"].tap()
        sleep(1)
        shot("1-tab")
        app.buttons.containing(NSPredicate(format: "label CONTAINS '从相册选图'")).firstMatch.tap()
        sleep(3)
        shot("2-photos")
        // 系统照片选择器：点第一张图
        let photo = app.images.matching(NSPredicate(format: "label CONTAINS[c] 'photo' OR label CONTAINS '照片' OR label CONTAINS '写真'")).firstMatch
        if photo.waitForExistence(timeout: 5) { photo.tap() } else { app.scrollViews.images.firstMatch.tap() }
        sleep(4)
        shot("3-subject")
        let photoSeg = app.buttons["segment-原图"].firstMatch
        XCTAssertTrue(photoSeg.waitForExistence(timeout: 8), "应进入做贴纸页")
        XCTAssertTrue(photoSeg.isSelected, "抠不了主体时默认原图")
        XCTAssertFalse(app.buttons["segment-主体"].exists, "抠不了主体时不给主体选项")
        // 拍立得：下边写字，右对齐
        app.buttons["segment-拍立得"].tap()
        let caption = app.textFields["polaroidCaption"]
        XCTAssertTrue(caption.waitForExistence(timeout: 2), "拍立得应有写字的输入框")
        caption.tap()
        caption.typeText("海边的第一天")
        app.buttons["右对齐"].tap()
        XCTAssertTrue(app.buttons["右对齐"].isSelected)
        // 圆角：选「大」，照片位置显示的拍立得成品跟着变
        caption.typeText("\n")   // 收起键盘，露出下面的圆角设置
        let big = app.buttons["segment-大"].firstMatch
        XCTAssertTrue(big.waitForExistence(timeout: 2), "拍立得有圆角设置")
        big.tap()
        XCTAssertTrue(big.isSelected)
        // 拍立得也能裁剪：拖左上角往里，完成后按钮变成「已裁剪」
        app.buttons["裁剪照片"].tap()
        let editor = app.otherElements["subjectPreview.crop"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        let tl = editor.cropImageTopLeft
        tl.press(forDuration: 0.05, thenDragTo: tl.withOffset(CGVector(dx: 80, dy: 60)))
        app.navigationBars.buttons["完成"].tap()
        XCTAssertTrue(app.buttons["裁剪照片"].staticTexts["已裁剪"].waitForExistence(timeout: 2) ||
                      app.staticTexts["已裁剪"].waitForExistence(timeout: 2), "裁剪后显示已裁剪")
        shot("3b-caption")
        app.buttons["贴上"].firstMatch.tap()
        sleep(2)
        shot("4-page")
    }
}

/// 原图方式：整张照片加白边；能看大图、裁剪，贴上后是「原图贴纸」
final class PhotoStickerTests: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
    func shot(_ n: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("photo-\(n).png"))
    }

    func testPhotoWithBorderPreviewCrop() {
        let app = XCUIApplication()
        app.launchClean()
        app.openImagePicker()
        sleep(3)
        let photo = app.images.matching(NSPredicate(format: "label CONTAINS[c] 'photo' OR label CONTAINS '照片' OR label CONTAINS '写真'")).firstMatch
        if photo.waitForExistence(timeout: 5) { photo.tap() } else { app.scrollViews.images.firstMatch.tap() }
        XCTAssertTrue(app.buttons["segment-原图"].waitForExistence(timeout: 8))
        app.buttons["segment-原图"].tap()
        XCTAssertTrue(app.buttons["segment-细"].isSelected, "白边默认细")
        // 圆角选「大」：大图位置和预览里都是圆角的成品
        app.buttons["segment-大"].firstMatch.tap()
        XCTAssertTrue(app.buttons["segment-大"].firstMatch.isSelected)
        shot("1-picker")

        // 大图预览 → 裁剪：拖左上角往里
        app.buttons["预览和裁剪"].tap()
        XCTAssertTrue(app.navigationBars["预览"].waitForExistence(timeout: 3))
        shot("2-result")
        // 成品：双指放大后，单指拖着看别处
        let result = app.otherElements["subjectPreview.result"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 3))
        result.pinch(withScale: 3, velocity: 2)
        let zoomed = result.value as? String ?? ""
        XCTAssertFalse(zoomed.hasPrefix("100%"), "双指放大了：\(zoomed)")
        result.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: result.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.7)))
        let panned = result.value as? String ?? ""
        XCTAssertNotEqual(panned, zoomed, "放大后能拖动看别处")
        result.doubleTap()
        XCTAssertTrue((result.value as? String ?? "").hasPrefix("100% 0,0"), "双击还原")
        app.buttons["segment-裁剪"].tap()
        let editor = app.otherElements["subjectPreview.crop"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 2))
        // 图片按比例居中，左上角手柄在图片左上角（照片横竖不一，按编辑区报告的图片位置找）
        // 裁剪页也能双指放大看细节，双击还原（还原后再拖角，位置和不放大时一样）
        let w0 = (editor.value as? String ?? "").split(separator: ",").map { String($0) }
        editor.pinch(withScale: 2.5, velocity: 2)
        let w1 = (editor.value as? String ?? "").split(separator: ",").map { String($0) }
        XCTAssertGreaterThan(Double(w1[2]) ?? 0, (Double(w0[2]) ?? 0) * 1.5, "裁剪页双指放大了：\(w0) → \(w1)")
        // 放大时框在屏幕上不动（不跟着图变大），框住的图变少了：「还原」可点
        XCTAssertTrue(app.buttons["还原"].isEnabled, "放大后框住的范围变小")
        // 单指在框中间拖：动的是图片，框不动
        let frame1 = editor.label
        let mid = editor.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        mid.press(forDuration: 0.05, thenDragTo: mid.withOffset(CGVector(dx: 60, dy: 40)))
        let w2 = editor.value as? String ?? ""
        shot("3a-crop-zoomed-panned")
        XCTAssertNotEqual(w2, w1.joined(separator: ","), "拖动的是图片")
        XCTAssertEqual(editor.label, frame1, "框在屏幕上没动")
        editor.doubleTap()
        sleep(1)
        XCTAssertEqual(editor.value as? String, w0.joined(separator: ","), "双击图片回到原始大小")
        XCTAssertTrue(app.buttons["还原"].isEnabled, "双击只还原图片大小，框住的范围不变")
        app.buttons["还原"].tap()
        sleep(1)
        XCTAssertFalse(app.buttons["还原"].isEnabled, "还原后框住整张")
        let start = editor.cropImageTopLeft
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 80, dy: 60)))
        XCTAssertTrue(app.buttons["还原"].isEnabled, "拖了角之后应能还原")
        shot("3-crop")
        app.buttons["segment-成品"].tap()
        sleep(1)
        shot("4-cropped-result")
        app.buttons["完成"].firstMatch.tap()
        sleep(1)
        shot("5-picker-cropped")
        app.buttons["贴上"].firstMatch.tap()
        XCTAssertTrue(app.buttons["右转"].waitForExistence(timeout: 3), "贴上后应选中新贴的图片")
        // 放大三次，截图看白边粗细
        for _ in 0..<3 { app.buttons["放大"].firstMatch.tap() }
        sleep(1)
        shot("6-page-zoomed")
    }
}

final class CutoutQuickTests: XCTestCase {
    /// 主界面「抠图」快捷入口：直接打开相册 → 选主体页 → 拍立得贴到这一页
    func testQuickCutoutFromJournal() {
        let app = XCUIApplication()
        app.launchClean()
        app.openImagePicker()
        sleep(3)
        let photo = app.images.matching(NSPredicate(format: "label CONTAINS[c] 'photo' OR label CONTAINS '照片' OR label CONTAINS '写真'")).firstMatch
        if photo.waitForExistence(timeout: 5) { photo.tap() } else { app.scrollViews.images.firstMatch.tap() }
        XCTAssertTrue(app.makePolaroid(), "应直接进入做贴纸页")
        XCTAssertTrue(app.buttons["右转"].waitForExistence(timeout: 3), "贴上后应选中新贴的图片")
        sleep(1)
        let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("quick-cutout.png"))
    }

    /// 自绘分段切换截图
    func testSegmentedLook() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["贴纸"].firstMatch.tap()
        app.buttons["segment-胶带"].tap()
        sleep(1)
        let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("segmented.png"))
        XCTAssertTrue(app.buttons["segment-胶带"].isSelected)
    }
}
