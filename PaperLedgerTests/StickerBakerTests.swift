import XCTest
import UIKit
@testable import PaperLedger

final class StickerBakerTests: XCTestCase {
    /// 透明背景上一个红色圆形，当作「抠出的主体」
    func subject() -> CGImage {
        let size = CGSize(width: 300, height: 200)
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in
            UIColor.systemRed.setFill()
            UIBezierPath(ovalIn: CGRect(x: 50, y: 20, width: 200, height: 160)).fill()
        }.cgImage!
    }

    func pixel(_ img: CGImage, _ x: Int, _ y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        let ctx = CGContext(data: nil, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: img.width * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
        let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
        let i = ((img.height - 1 - y) * img.width + x) * 4 // 转成左上原点
        return (p[i], p[i+1], p[i+2], p[i+3])
    }

    func testDiecutAddsWhiteBorderAndKeepsCornersTransparent() {
        let out = StickerBaker.diecut(subject())
        XCTAssertGreaterThan(out.width, 300)
        XCTAssertEqual(pixel(out, 0, 0).a, 0, "四角应透明")
        // 从中心往左扫：红色主体之后应该先遇到白边，再到透明
        let y = out.height / 2 - 3
        var sawRed = false, sawWhiteAfterRed = false
        for x in stride(from: out.width / 2, through: 0, by: -1) {
            let p = pixel(out, x, y)
            if p.r > 180 && p.g < 90 { sawRed = true }
            if sawRed && p.a > 240 && p.r > 240 && p.g > 240 && p.b > 240 { sawWhiteAfterRed = true; break }
        }
        XCTAssertTrue(sawRed && sawWhiteAfterRed, "主体外面应该有一圈白边")
    }

    func testPolaroidHasWiderBottomFrame() {
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 400)).image { ctx in
            UIColor.systemBlue.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 400))
        }.cgImage!
        let out = StickerBaker.polaroid(photo)
        XCTAssertGreaterThan(out.height, out.width, "拍立得下边留宽，所以比宽更高")
        XCTAssertFalse(StickerBaker.png(out).isEmpty)
    }
}

/// 原图 / 拍立得的圆角；框选范围
final class StickerCornerTests: XCTestCase {
    let base = StickerBakerTests()

    func photo(_ w: Int = 400, _ h: Int = 300) -> CGImage {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: f).image { ctx in
            UIColor.systemBlue.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }.cgImage!
    }

    func testRoundedPhotoHasTransparentCorners() {
        let src = photo()
        XCTAssertEqual(base.pixel(StickerBaker.rounded(src, .none), 1, 1).a, 255, "无圆角：角上不透明")
        for c in [StickerCorner.small, .medium, .large] {
            let out = StickerBaker.rounded(src, c)
            XCTAssertEqual(out.width, 400); XCTAssertEqual(out.height, 300)
            XCTAssertEqual(base.pixel(out, 1, 1).a, 0, "\(c.title)圆角：左上角透明")
            XCTAssertEqual(base.pixel(out, 398, 298).a, 0, "\(c.title)圆角：右下角透明")
            XCTAssertEqual(base.pixel(out, 200, 150).a, 255, "中间不受影响")
        }
        // 圆角越大，角上透明的范围越大
        let inset = 300 * 0.07  // 介于小（5%）和中（10%）之间
        XCTAssertEqual(base.pixel(StickerBaker.rounded(src, .small), Int(inset / 2), Int(inset / 2)).a, 255)
        XCTAssertEqual(base.pixel(StickerBaker.rounded(src, .large), Int(inset / 2), Int(inset / 2)).a, 0)
    }

    /// 原图贴纸的白边按透明度描：切了圆角后白边也是圆的（角上外面一圈透明）
    func testRoundedPhotoBorderFollowsCorners() {
        let square = StickerBaker.diecut(photo(), border: .thick)
        let round = StickerBaker.diecut(StickerBaker.rounded(photo(), .large), border: .thick)
        XCTAssertEqual(square.width, round.width)
        // 同样大小，圆角版四个角被切掉：整张不透明的像素更少
        func opaque(_ img: CGImage) -> Int {
            let ctx = CGContext(data: nil, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: img.width * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
            let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
            return (0..<(img.width * img.height)).filter { p[$0 * 4 + 3] > 200 }.count
        }
        XCTAssertLessThan(opaque(round), opaque(square))
    }

    func testPolaroidCorner() {
        let plain = StickerBaker.polaroid(photo(400, 400))
        let round = StickerBaker.polaroid(photo(400, 400), corner: .large)
        XCTAssertEqual(plain.width, round.width, "圆角不改变大小")
        // 相框的四个角（外边距 18，相框向上错开 3 留阴影）：直角时是相框的白色，圆角时透明。
        // 上下各取一个点，不依赖取像素时 y 轴的方向
        for y in [24, round.height - 24] {
            XCTAssertGreaterThan(base.pixel(plain, 20, y).a, 200, "直角相框 y=\(y)")
            XCTAssertLessThan(base.pixel(round, 20, y).a, 100, "圆角相框 y=\(y)")
        }
    }

    func testRegionCrop() {
        let img = UIImage(cgImage: photo(1000, 500))
        XCTAssertTrue(SubjectLifter.region(img, []) === img, "没框选用整张")
        let r = SubjectLifter.region(img, [0.5, 0, 0.5, 0.5])
        XCTAssertEqual(r.cgImage?.width, 500)
        XCTAssertEqual(r.cgImage?.height, 250)
    }
}

final class CutoutBorderTests: XCTestCase {
    func subject() -> CGImage {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: 300, height: 200), format: f).image { _ in
            UIColor.systemRed.setFill(); UIBezierPath(ovalIn: CGRect(x: 50, y: 20, width: 200, height: 160)).fill()
        }.cgImage!
    }

    /// 白边越粗，成品越大；「无」最小
    func testBorderWidthsOrdered() {
        let widths = CutoutBorder.allCases.map { StickerBaker.diecut(subject(), border: $0).width }
        XCTAssertEqual(widths, widths.sorted())
        XCTAssertEqual(Set(widths).count, 4, "四档宽度应各不相同：\(widths)")
    }
}
