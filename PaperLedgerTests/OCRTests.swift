import XCTest
import UIKit
@testable import PaperLedger

final class OCRTests: XCTestCase {
    /// 画一张类似微信账单列表的截图：左边商户、右边金额，下一行是时间
    private func billImage() -> UIImage {
        let rows: [(String, String, String)] = [
            ("美团外卖", "-32.50", "12月15日 12:03"),
            ("工资", "+12,000.00", "12月10日 09:00"),
            ("滴滴出行", "-18.00", "12月9日 08:30"),
        ]
        let size = CGSize(width: 750, height: 600)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            UIColor.white.setFill(); ctx.fill(CGRect(origin: .zero, size: size))
            let big: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 34), .foregroundColor: UIColor.black]
            let small: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 26), .foregroundColor: UIColor.darkGray]
            for (i, r) in rows.enumerated() {
                let y = 40 + CGFloat(i) * 180
                (r.0 as NSString).draw(at: CGPoint(x: 40, y: y), withAttributes: big)
                let w = (r.1 as NSString).size(withAttributes: big).width
                (r.1 as NSString).draw(at: CGPoint(x: size.width - 40 - w, y: y), withAttributes: big)
                (r.2 as NSString).draw(at: CGPoint(x: 40, y: y + 60), withAttributes: small)
            }
        }
    }

    func testBillScreenshotEndToEnd() {
        let lines = OCR.lines(in: billImage())
        print("OCR lines:", lines)
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 20))!
        let d = Extractor.drafts(fromLines: lines, now: now)
        XCTAssertEqual(d.map(\.amountCents), [3250, 1200000, 1800])
        XCTAssertEqual(d.map(\.kind), [.expense, .income, .expense])
        XCTAssertEqual(d.map { Calendar.current.component(.day, from: $0.date!) }, [15, 10, 9])
    }
}
