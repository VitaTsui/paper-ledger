import XCTest
import SwiftUI
@testable import PaperLedger

/// 字本身的描边：加了以后字外面多一圈描边色，整体也更大
@MainActor
final class TextOutlineTests: XCTestCase {
    func render(_ v: some View) -> CGImage {
        let r = ImageRenderer(content: v); r.scale = 2
        return r.cgImage!
    }

    func redPixels(_ img: CGImage) -> Int {
        let ctx = CGContext(data: nil, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: img.width * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
        let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
        return (0..<(img.width * img.height)).filter { p[$0 * 4] > 200 && p[$0 * 4 + 1] < 60 && p[$0 * 4 + 3] > 200 }.count
    }

    func testOutlineDrawsAroundGlyphs() {
        for pen in [PenKind.none, .pen, .neon] {
            let plain = render(DecoratedText(text: "手账", inkHex: "#3A3631", pen: pen))
            let thin = render(DecoratedText(text: "手账", inkHex: "#3A3631", pen: pen, outlineWidth: TextOutline.thin.rawValue, outlineHex: "#FF0000"))
            let thick = render(DecoratedText(text: "手账", inkHex: "#3A3631", pen: pen, outlineWidth: TextOutline.thick.rawValue, outlineHex: "#FF0000"))
            XCTAssertEqual(redPixels(plain), 0, "\(pen)")
            XCTAssertGreaterThan(redPixels(thin), 50, "\(pen) 细描边画出来了")
            XCTAssertGreaterThan(redPixels(thick), redPixels(thin), "\(pen) 粗描边更多")
            XCTAssertGreaterThan(thick.width, plain.width, "\(pen) 描边算进大小")
        }
    }
}
