import XCTest
import UIKit
@testable import PaperLedger

/// 去底色：黑底上两个白边黑块（像 logo 里的字），主体遮罩把两块和中间的缝一起框进来了
final class MaskHollowTests: XCTestCase {
    /// 200×100 黑底；两个块 x 30...90、110...170，y 20...80（左上原点），每块外圈 3 像素白边、里面黑
    func logo(noise: Bool = false) -> CGImage {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 200, height: 100), format: f).image { c in
            UIColor.black.setFill(); c.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
            if noise {   // 有明暗变化的背景（像照片）
                for x in stride(from: 0, to: 200, by: 10) {
                    UIColor(white: CGFloat(x) / 200, alpha: 1).setFill(); c.fill(CGRect(x: x, y: 0, width: 10, height: 100))
                }
            }
            for x in [30, 110] {
                UIColor.white.setFill(); c.fill(CGRect(x: x, y: 20, width: 60, height: 60))
                UIColor.black.setFill(); c.fill(CGRect(x: x + 3, y: 23, width: 54, height: 54))
            }
        }.cgImage!
    }

    /// 主体遮罩：x 30...170、y 20...80 一整块（两个字和中间的缝）
    func blockMask() -> CGImage {
        let ctx = CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 30, y: 20, width: 140, height: 60))
        return ctx.makeImage()!
    }

    func gray(_ m: CGImage, _ x: Int, _ y: Int) -> UInt8 {
        let ctx = CGContext(data: nil, width: m.width, height: m.height, bitsPerComponent: 8, bytesPerRow: m.width,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.draw(m, in: CGRect(x: 0, y: 0, width: m.width, height: m.height))
        return ctx.data!.assumingMemoryBound(to: UInt8.self)[y * m.width + x]
    }

    func testGapRemovedLettersKept() {
        let photo = StrokeSnap.Photo(logo())
        let m = MaskHollow.apply(to: blockMask(), photo: photo)
        XCTAssertEqual(gray(m, 100, 50), 0)      // 两块中间的黑缝：去掉
        XCTAssertEqual(gray(m, 60, 50), 255)     // 块里面的黑：被白边围住，留着
        XCTAssertEqual(gray(m, 31, 50), 255)     // 白边：留着
        XCTAssertEqual(gray(m, 140, 50), 255)
    }

    func testSuggestedOnlyForFlatBackground() {
        XCTAssertTrue(MaskHollow.suggested(mask: blockMask(), photo: StrokeSnap.Photo(logo())))
        XCTAssertFalse(MaskHollow.suggested(mask: blockMask(), photo: StrokeSnap.Photo(logo(noise: true))))
    }
}
