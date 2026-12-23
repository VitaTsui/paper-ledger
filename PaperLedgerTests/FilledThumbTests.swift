import XCTest
import SwiftUI
@testable import PaperLedger

/// 纸张面板「换做法」格子：宽照片不能把格子撑宽
@MainActor
final class FilledThumbTests: XCTestCase {
    /// 1320×577 这种横图（和用户截图里的一样宽）
    let wide = UIGraphicsImageRenderer(size: CGSize(width: 1320, height: 577)).image { ctx in
        UIColor.gray.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 1320, height: 577))
    }

    func width<V: View>(_ v: V, in w: CGFloat) -> CGFloat {
        UIHostingController(rootView: v).sizeThatFits(in: CGSize(width: w, height: 400)).width
    }

    func testWidePhotoStaysInCell() {
        XCTAssertEqual(width(FilledThumb(image: wide, height: 120), in: 110), 110, accuracy: 0.5)
    }

    /// 原来的写法：照片按铺满后的宽度（120 高 → 约 275 宽）排版，比格子宽
    func testOldLayoutOverflowed() {
        let old = Image(uiImage: wide).resizable().scaledToFill()
            .frame(maxWidth: .infinity).frame(height: 120)
        XCTAssertGreaterThan(width(old, in: 110), 200)
    }
}
