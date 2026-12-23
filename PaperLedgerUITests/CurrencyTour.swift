import XCTest

final class CurrencyTour: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()

    func shot(_ name: String) {
        sleep(1)
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("cur-\(name).png"))
    }

    func testForeignEntryAndMakeRecurring() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["记一笔"].firstMatch.tap()
        sleep(1)
        // 币种按钮 → 币种面板
        app.buttons.containing(NSPredicate(format: "label BEGINSWITH '币种，'")).firstMatch.tap()
        app.buttons["美元 USD"].firstMatch.tap()
        app.enterAmount("12.5")
        sleep(3) // 等汇率接口
        shot("1-usd-entry")
        app.buttons["保存"].firstMatch.tap()
        sleep(1)
        shot("2-journal")
    }
}
