import XCTest

/// 选中框四角的手柄：拖角同时缩放和旋转（没有边中短横线和旋转钮）
final class SelectionHandleTests: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
    func shot(_ n: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("handle-\(n).png"))
    }

    func testDragHandles() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["印章"].firstMatch.tap()
        app.buttons["省钱!"].firstMatch.tap()          // 新贴的自动选中
        // 新贴的有 ±8° 的随机倾斜：角度从底栏「右转」的读屏值读，手柄位置按真实角度算（外框角估算在放大后会偏出触摸区）
        func angle() -> Int { Int((app.buttons["右转"].firstMatch.value as? String ?? "").dropLast()) ?? 999 }
        let a0 = angle()
        XCTAssertLessThanOrEqual(abs(a0), 8)
        let text = app.staticTexts["省钱!"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 2))
        sleep(1)
        shot("1-selected")
        let win = app.windows.firstMatch
        func pt(_ p: CGPoint) -> XCUICoordinate {
            win.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: p.x, dy: p.y))
        }
        /// 右下角手柄的屏幕位置：由旋转后的外框反推未旋转的宽高，再把「框外 8pt 边距 + 6pt」的角点绕中心转过去
        func handle(_ f: CGRect, _ deg: Int) -> (center: CGPoint, corner: CGPoint) {
            let t = Double(deg) * .pi / 180
            let c = abs(cos(t)), s = abs(sin(t))
            let w = (f.width * c - f.height * s) / (c * c - s * s)
            let h = (f.height * c - f.width * s) / (c * c - s * s)
            let lx = w / 2 + 14, ly = h / 2 + 14
            let m = CGPoint(x: f.midX, y: f.midY)
            return (m, CGPoint(x: m.x + lx * cos(t) - ly * sin(t), y: m.y + lx * sin(t) + ly * cos(t)))
        }
        func around(_ m: CGPoint, _ p: CGPoint, _ deg: Double) -> CGPoint {
            let t = deg * .pi / 180, dx = p.x - m.x, dy = p.y - m.y
            return CGPoint(x: m.x + dx * cos(t) - dy * sin(t), y: m.y + dx * sin(t) + dy * cos(t))
        }

        // 右下角手柄沿中心方向往外拖：放大
        let w0 = text.frame.width
        let (m0, c0) = handle(text.frame, a0)
        let k: CGFloat = 1.6
        pt(c0).press(forDuration: 0.1, thenDragTo: pt(CGPoint(x: m0.x + (c0.x - m0.x) * k, y: m0.y + (c0.y - m0.y) * k)))
        sleep(1)
        // 手柄有 6pt 起步死区，缩放从越过死区的那一点算起：倍数 = 终点距离 / (起点距离 + 6)
        let r0 = hypot(c0.x - m0.x, c0.y - m0.y)
        let expected = k * r0 / (r0 + 6)
        XCTAssertEqual(text.frame.width / w0, expected, accuracy: 0.12, "拖角手柄应放大约 \(expected) 倍：\(w0) -> \(text.frame.width)")
        shot("2-scaled")

        // 同一个角绕中心顺时针转 90°（分两段 45°，手指走弧线）→ 角度 +90°
        let a1 = angle()
        let (m1, c1) = handle(text.frame, a1)
        let half = around(m1, c1, 45)
        pt(c1).press(forDuration: 0.1, thenDragTo: pt(half), withVelocity: 300, thenHoldForDuration: 0)
        pt(half).press(forDuration: 0.1, thenDragTo: pt(around(m1, c1, 90)), withVelocity: 300, thenHoldForDuration: 0)
        sleep(1)
        shot("3-rotated")
        let a2 = angle()
        let turned = ((a2 - a1) % 360 + 540) % 360 - 180
        // 手柄有 6pt 起步死区（防按下时指腹滚动），从越过死区那一刻算起：每段少转约 6pt 对应的角度
        let r = hypot(c1.x - m1.x, c1.y - m1.y)
        let lag = 2 * Double(6 / r) * 180 / .pi
        XCTAssertEqual(Double(turned), 90 - lag, accuracy: 5, "拖角绕中心转 90°（减去死区 \(Int(lag))°）：\(a1)° → \(a2)°")
    }

    /// 短文字的选中框四周边距一致（以前右边会被撑到 220pt 宽）
    func testShortTextBoxIsTight() {
        let app = XCUIApplication()
        app.launchClean()
        app.buttons["文字"].firstMatch.tap()
        app.textViews.firstMatch.typeText("短")
        app.buttons["贴上"].firstMatch.tap()
        let t = app.staticTexts["短"].firstMatch
        XCTAssertTrue(t.waitForExistence(timeout: 3))
        sleep(1)
        XCTAssertLessThan(t.frame.width, 40, "一个字的便签不应被撑宽：\(t.frame.width)")
        shot("4-short-text")
    }
}
