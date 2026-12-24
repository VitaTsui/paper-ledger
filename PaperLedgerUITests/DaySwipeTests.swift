import XCTest

final class DaySwipeTests: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()

    /// 在空白纸面上左右滑动切换日期（标题里的「X月X日」跟着变）
    func testSwipeChangesDay() {
        let app = XCUIApplication()
        app.launchClean()
        let cal = Calendar.current
        func title(_ offset: Int) -> String {
            let d = cal.date(byAdding: .day, value: offset, to: .now)!
            return "\(cal.component(.month, from: d))月\(cal.component(.day, from: d))日"
        }
        XCTAssertTrue(app.staticTexts[title(0)].waitForExistence(timeout: 3))
        // 页面下部空白处（避开卡片和贴纸）
        let window = app.windows.firstMatch
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.47))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.47))
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("swipe-before.png"))
        start.press(forDuration: 0.05, thenDragTo: end)
        usleep(150_000) // 翻页动画进行中，确认只有纸面在动
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("swipe-mid.png"))
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("swipe-after1.png"))
        XCTAssertTrue(app.staticTexts[title(1)].waitForExistence(timeout: 3), "向左滑应到下一天")
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("swipe-next.png"))
        end.press(forDuration: 0.05, thenDragTo: start)
        XCTAssertTrue(app.staticTexts[title(0)].waitForExistence(timeout: 3), "向右滑应回到前一天")
        end.press(forDuration: 0.05, thenDragTo: start)
        XCTAssertTrue(app.staticTexts[title(-1)].waitForExistence(timeout: 3), "再向右滑到前一天")
    }

    /// 按在卡片上左右滑也能翻页（内容多、空白少时也好滑）；卡片本身不跟着动。选中元素时拖动是移动它、不翻页
    func testSwipeOnCardTurnsPage() {
        let app = XCUIApplication()
        app.launchClean()
        let cal = Calendar.current
        func title(_ offset: Int) -> String {
            let d = cal.date(byAdding: .day, value: offset, to: .now)!
            return "\(cal.component(.month, from: d))月\(cal.component(.day, from: d))日"
        }
        app.buttons["记一笔"].firstMatch.tap()
        app.enterAmount("58")
        app.buttons["保存"].firstMatch.tap()
        let card = app.staticTexts["-¥58"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 3))

        // 选中后横向拖：移动卡片，不翻页
        card.press(forDuration: 0.8)
        XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 2))
        let c = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        c.press(forDuration: 0.05, thenDragTo: c.withOffset(CGVector(dx: -90, dy: 0)))
        sleep(1)
        XCTAssertTrue(app.staticTexts[title(0)].exists, "选中元素时横向拖动不应翻页")
        app.buttons["完成"].firstMatch.tap()

        // 未选中：按在卡片上右滑 → 前一天（卡片贴在纸面左上，往左拖会碰到屏幕边，所以往右）
        let c2 = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        c2.press(forDuration: 0.05, thenDragTo: c2.withOffset(CGVector(dx: 200, dy: 0)))
        XCTAssertTrue(app.staticTexts[title(-1)].waitForExistence(timeout: 3), "按在卡片上右滑应到前一天")
    }

    /// 长按纸面空白处：不开弹窗，直接在页面上换纸（底栏「纸张」按钮则和其他装饰一样打开装饰面板）
    func testPaperQuickBar() {
        let app = XCUIApplication()
        app.launchClean()
        app.otherElements["pageCanvas"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).press(forDuration: 0.8)
        sleep(1)
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("paper-strip.png"))
        app.buttons["樱花点"].firstMatch.tap()
        sleep(1)
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("paper-sakura.png"))
        // 点纸张栏外面（日期栏）就收起
        app.staticTexts.containing(NSPredicate(format: "label CONTAINS '月'")).firstMatch.tap()
        sleep(1)
        XCTAssertFalse(app.buttons["樱花点"].exists, "点外部应收起纸张栏")
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("paper-closed.png"))
    }
}

final class BarHeightTests: XCTestCase {
    /// 选中元素（底栏切到编辑工具）前后，纸面大小不能变
    func testPageDoesNotJumpWhenEditing() {
        let app = XCUIApplication()
        app.launchClean()
        let page = app.otherElements["pageCanvas"]
        XCTAssertTrue(page.waitForExistence(timeout: 3))
        let before = page.frame
        // 自己贴一个印章（新贴的会自动选中，底栏切到编辑工具）；不依赖当天已有的数据
        app.buttons["印章"].firstMatch.tap()
        app.buttons["省钱!"].firstMatch.tap()
        XCTAssertTrue(app.buttons["右转"].waitForExistence(timeout: 2))
        sleep(1)
        let during = page.frame
        XCTAssertEqual(before.height, during.height, accuracy: 0.5, "编辑时纸面高度变了：\(before) → \(during)")
        XCTAssertEqual(before.minY, during.minY, accuracy: 0.5)
        app.buttons["完成"].firstMatch.tap()
        sleep(1)
        XCTAssertEqual(before.height, page.frame.height, accuracy: 0.5)
    }
}

final class BackToTodayTests: XCTestCase {
    /// 页眉不再有「今天」；在日期面板里「回到今天」
    func testBackToTodayFromCalendar() {
        let app = XCUIApplication()
        app.launchClean()
        let cal = Calendar.current
        func title(_ offset: Int) -> String {
            let d = cal.date(byAdding: .day, value: offset, to: .now)!
            return "\(cal.component(.month, from: d))月\(cal.component(.day, from: d))日"
        }
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.47))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.47)))
        XCTAssertTrue(app.staticTexts[title(-1)].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["今天"].exists, "页眉不应再有「今天」按钮")
        app.staticTexts[title(-1)].tap()
        let back = app.buttons["回到今天"]
        XCTAssertTrue(back.waitForExistence(timeout: 2))
        let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("calendar-today.png"))
        back.tap()
        XCTAssertTrue(app.staticTexts[title(0)].waitForExistence(timeout: 3))
    }
}

final class EditorCalendarTests: XCTestCase {
    /// 记一笔：点日期行弹出自绘月历，选 3 号后日期行跟着变
    func testPickDateInEditor() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["记一笔"].firstMatch.tap()
        app.buttons.containing(NSPredicate(format: "label BEGINSWITH '日期，'")).firstMatch.tap()
        let cal = Calendar.current
        let month = cal.component(.month, from: .now)
        let day3 = app.buttons.containing(NSPredicate(format: "label BEGINSWITH '\(month)月3日'")).firstMatch
        XCTAssertTrue(day3.waitForExistence(timeout: 2))
        let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("editor-calendar.png"))
        day3.tap()
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS '\(month)月3日'")).firstMatch.waitForExistence(timeout: 2))
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("editor-date-picked.png"))
    }
}

final class RecurringCalendarTests: XCTestCase {
    /// 固定收支的「第一次」也用自绘月历
    func testRecurringStartUsesMonthCalendar() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["预算"].firstMatch.tap()
        app.swipeUp()
        app.buttons.containing(NSPredicate(format: "label CONTAINS '固定收支'")).firstMatch.tap()
        let add = app.buttons["新建"]
        XCTAssertTrue(add.waitForExistence(timeout: 3))
        add.tap()
        let start = app.buttons.containing(NSPredicate(format: "label BEGINSWITH '第一次，'")).firstMatch
        // 周期分两行后「第一次」在第一屏下方；表单是懒加载的，滑到才会出现
        var n = 0
        while !(start.exists && start.isHittable) && n < 4 { app.swipeUp(); n += 1 }
        XCTAssertTrue(start.waitForExistence(timeout: 3))
        start.tap()
        let month = Calendar.current.component(.month, from: .now)
        let day5 = app.buttons.containing(NSPredicate(format: "label BEGINSWITH '\(month)月5日'")).firstMatch
        XCTAssertTrue(day5.waitForExistence(timeout: 2), "应弹出自绘月历")
        let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("recurring-calendar.png"))
        day5.tap()
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS '\(month)月5日'")).firstMatch.waitForExistence(timeout: 2))
    }
}

final class CurrencyPickerTests: XCTestCase {
    func testCurrencyPickerSheet() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["记一笔"].firstMatch.tap()
        app.buttons.containing(NSPredicate(format: "label BEGINSWITH '币种，'")).firstMatch.tap()
        let usd = app.buttons["美元 USD"].firstMatch
        XCTAssertTrue(usd.waitForExistence(timeout: 2))
        let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("currency-sheet.png"))
        usd.tap()
        XCTAssertTrue(app.buttons["币种，美元"].waitForExistence(timeout: 2))
    }
}

final class StartDaySheetTests: XCTestCase {
    func testPickStartDay() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["预算"].firstMatch.tap()
        let open = app.buttons.containing(NSPredicate(format: "label BEGINSWITH '账期起始日'")).firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 3))
        open.tap()
        let d17 = app.buttons["每月 17 日"].firstMatch
        XCTAssertTrue(d17.waitForExistence(timeout: 2))
        let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("startday-sheet.png"))
        d17.tap()
        XCTAssertTrue(app.buttons["账期起始日，每月 17 日"].waitForExistence(timeout: 2))
        // 账期标题下面多了一行「xxxx年x月账期」，和下面的卡片之间要留空
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("startday-header.png"))
    }
}

final class SheetHeightTests: XCTestCase {
    /// 按住面板顶边（标题上方）慢慢拖到屏幕顶部，和手指上拉面板一样
    func dragSheetUp(from title: XCUIElement) {
        let app = XCUIApplication()
        let start = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: -10))
        let end = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05))
        start.press(forDuration: 0.2, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    /// 选择面板固定初始高度：在标题处上拉，面板顶部不动
    func testSelectionSheetsDoNotExpand() {
        let app = XCUIApplication()
        app.launchClean()

        app.buttons["贴纸"].firstMatch.tap()
        let decorTitle = app.navigationBars["装饰"].firstMatch
        XCTAssertTrue(decorTitle.waitForExistence(timeout: 2))
        let decorY = decorTitle.frame.minY
        dragSheetUp(from: decorTitle)
        sleep(1)
        XCTAssertEqual(decorTitle.frame.minY, decorY, accuracy: 2, "装饰面板不应被拉到全屏")
        app.buttons["关闭"].firstMatch.tap()

        app.buttons["记一笔"].firstMatch.tap()
        app.buttons.containing(NSPredicate(format: "label BEGINSWITH '币种，'")).firstMatch.tap()
        let curTitle = app.navigationBars["选择币种"].firstMatch
        XCTAssertTrue(curTitle.waitForExistence(timeout: 2))
        let curY = curTitle.frame.minY
        dragSheetUp(from: curTitle)
        sleep(1)
        XCTAssertEqual(curTitle.frame.minY, curY, accuracy: 2, "币种面板不应被拉到全屏")
    }
}
