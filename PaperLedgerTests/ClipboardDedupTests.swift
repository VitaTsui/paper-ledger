import XCTest
import UIKit
@testable import PaperLedger

/// 同一段剪贴板文字只弹一次「记一笔」，即使 changeCount 变了（输入法 / 通用剪贴板会把同样的文字重新写入）
@MainActor
final class ClipboardDedupTests: XCTestCase {
    /// 用独立的剪贴板和 UserDefaults：单元测试跑在 App 进程里，动了 standard 里的去重记录，
    /// 之后的界面测试一启动就会把模拟器剪贴板当成新内容，顶部弹出「剪贴板里可能有账单」挡住页眉
    let suite = "ClipboardDedupTests"
    var board: UIPasteboard!
    var defaults: UserDefaults!

    override func setUp() {
        board = UIPasteboard.withUniqueName()
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
    }
    override func tearDown() {
        UIPasteboard.remove(withName: board.name)
        UserDefaults().removePersistentDomain(forName: suite)
    }

    func testSameTextRewrittenPromptsOnce() {
        let center = ImportCenter()
        board.string = "午饭 ¥25.80"
        center.checkClipboard(isBusyElsewhere: false, board: board, defaults: defaults)
        XCTAssertEqual(center.single?.amountCents, 2580)
        center.single = nil

        // 同一段文字被重新写入：changeCount +1，内容没变
        let before = board.changeCount
        board.string = "午饭 ¥25.80"
        XCTAssertNotEqual(board.changeCount, before)
        center.checkClipboard(isBusyElsewhere: false, board: board, defaults: defaults)
        XCTAssertNil(center.single, "同一段文字不应再弹")

        // 换了内容：照常识别
        board.string = "打车 ¥31"
        center.checkClipboard(isBusyElsewhere: false, board: board, defaults: defaults)
        XCTAssertEqual(center.single?.amountCents, 3100)
    }
}
