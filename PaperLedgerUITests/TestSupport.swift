import XCTest

extension XCUIApplication {
    /// 用干净的内存数据启动：测试之间不共用数据，不受当天已有内容影响
    func launchClean() {
        // 新记的账用的卡片样式存在 UserDefaults 里，模拟器上会跨测试留着；命令行参数优先，固定成便签
        launchArguments += ["-inMemoryStore", "-defaultCardStyle", "note"]
        launch()
    }
}

extension XCUIApplication {
    /// 在「记一笔」的金额框里输入（系统数字键盘）
    func enterAmount(_ amount: String) {
        let field = textFields["amountField"].firstMatch
        if !field.waitForExistence(timeout: 3) { return }
        if !(field.value(forKey: "hasKeyboardFocus") as? Bool ?? false) { field.tap() }
        field.typeText(amount)
    }

    /// 底栏「图片」→ 装饰面板的图片页 →「从相册选图片」
    /// 做贴纸页：切到「拍立得」，可选写字，点「贴上」。等页面出现最多 8 秒；没出现返回 false
    @discardableResult
    func makePolaroid(caption: String? = nil) -> Bool {
        let seg = buttons["segment-拍立得"].firstMatch
        guard seg.waitForExistence(timeout: 8) else { return false }
        seg.tap()
        if let caption {
            let field = textFields["polaroidCaption"]
            field.tap()
            field.typeText(caption)
        }
        buttons["贴上"].firstMatch.tap()
        return true
    }

    func openImagePicker() {
        buttons["图片"].firstMatch.tap()
        let chip = buttons["从相册选图片"].firstMatch
        _ = chip.waitForExistence(timeout: 3)
        chip.tap()
    }
}

extension XCUIElement {
    /// 裁剪编辑区里图片左上角（手柄）的位置：编辑区的 accessibilityValue 是图片框「x,y,w,h」
    var cropImageTopLeft: XCUICoordinate {
        let v = (value as? String ?? "0,0,0,0").split(separator: ",").compactMap { Double($0) }
        return coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: v[0] + 2, dy: v[1] + 2))
    }
}
