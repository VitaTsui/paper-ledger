import XCTest

/// 导出的两种新形式：日历版面（账期每天一页按日历排）、统计长图
final class ExportCalendarStatsTests: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
    func shot(_ n: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("export-\(n).png"))
    }
    func waitStatus(_ app: XCUIApplication, _ format: String, _ arg: String) -> String {
        let s = app.staticTexts["exportStatus"]
        expectation(for: NSPredicate(format: format, arg), evaluatedWith: s)
        waitForExpectations(timeout: 30)
        return s.label
    }

    func testCalendarExport() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["导出图片"].firstMatch.tap()
        _ = waitStatus(app, "label BEGINSWITH %@", "1 页 · ")
        app.buttons["segment-日历"].tap()
        // 账期 28~31 天（起始日可能不是 1 号，不按自然月算）
        let label = waitStatus(app, "label MATCHES %@", "^(28|29|30|31) 页 · .*")
        // 7 列：宽 = 7 页
        let w = Int(label.components(separatedBy: " · ")[1].components(separatedBy: "×")[0])!
        XCTAssertGreaterThan(w, 0)
        XCTAssertTrue(app.buttons["分享"].exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'exportAdd_'")).firstMatch.exists)
        shot("calendar")
        // 切回自由拼：原来的单页还在
        app.buttons["segment-自由拼"].tap()
        _ = waitStatus(app, "label BEGINSWITH %@", "1 页 · ")
    }

    func testStatsExport() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["记一笔"].firstMatch.tap()
        app.enterAmount("25")
        app.buttons["保存"].firstMatch.tap()
        app.buttons["统计"].firstMatch.tap()
        let btn = app.buttons["导出统计图片"].firstMatch
        for _ in 0..<5 where !btn.isHittable { app.swipeUp() }
        btn.tap()
        _ = waitStatus(app, "label CONTAINS %@", "×")
        XCTAssertTrue(app.images["statsExportImage"].exists)
        XCTAssertTrue(app.buttons["分享"].exists)
        shot("stats")
        let img = app.images["statsExportImage"]
        XCTAssertEqual(img.value as? String, "支出")
        // 底下统计页也有一个收支切换（被面板盖住），点看得见的那个
        app.buttons.matching(identifier: "segment-收入").allElementsBoundByIndex.first { $0.isHittable }!.tap()
        expectation(for: NSPredicate(format: "value == '收入'"), evaluatedWith: img)
        waitForExpectations(timeout: 15)
        shot("stats-income")
    }
}
