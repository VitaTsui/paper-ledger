import XCTest
import UIKit
@testable import PaperLedger

final class TextLinesTests: XCTestCase {
    let font = Theme.uiHand(18)

    func testLongTextWrapsIntoSeveralLinesWithoutLosingText() {
        let text = "今天去超市买了好多水果和零食，还顺便买了一束花放在桌上，心情很好"
        let lines = TextLines.split(text, font: font, width: 220)
        XCTAssertGreaterThan(lines.count, 1)
        XCTAssertEqual(lines.joined(), text, "断行后拼回去应该和原文一致")
        for l in lines {
            let w = (l as NSString).size(withAttributes: [.font: font]).width
            XCTAssertLessThanOrEqual(w, 221, "每一行都不应超过宽度：\(l) = \(w)")
        }
    }

    func testManualNewlinesSplit() {
        XCTAssertEqual(TextLines.split("第一行\n\n第三行", font: font, width: 220), ["第一行", "", "第三行"])
    }

    func testShortTextIsOneLine() {
        XCTAssertEqual(TextLines.split("还信用卡", font: font, width: 220), ["还信用卡"])
    }
}
