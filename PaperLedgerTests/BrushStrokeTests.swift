import XCTest
import UIKit
@testable import PaperLedger

/// 涂抹修补：笔画画在遮罩上（补上画白、擦掉画黑），按遮罩抠图、裁到留下部分的外框
final class BrushStrokeTests: XCTestCase {
    /// 100×80 的纯红图
    func redImage() -> CGImage {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 100, height: 80), format: f).image { c in
            UIColor.red.setFill(); c.fill(CGRect(x: 0, y: 0, width: 100, height: 80))
        }.cgImage!
    }

    func alpha(_ img: CGImage, _ x: Int, _ y: Int) -> UInt8 {
        let ctx = CGContext(data: nil, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: img.width * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
        return ctx.data!.assumingMemoryBound(to: UInt8.self)[(y * img.width + x) * 4 + 3]
    }

    func testBlankMaskHasNothing() {
        let m = SubjectLifter.blankMask(100, 80)
        XCTAssertNil(SubjectLifter.bounds(of: m))
        XCTAssertNil(SubjectLifter.compose(redImage(), mask: m, cropped: true))
    }

    func testAddStrokeCutsThatPart() {
        // 左上原点：一笔横线在上半部 y = 0.25，宽 0.1（10px）
        let add = BrushStroke(erase: false, width: 0.1, points: [CGPoint(x: 0.2, y: 0.25), CGPoint(x: 0.6, y: 0.25)])
        let m = SubjectLifter.applying([add], to: SubjectLifter.blankMask(100, 80))
        let box = SubjectLifter.bounds(of: m)!
        XCTAssertEqual(box.minX, 15, accuracy: 1.5)
        XCTAssertEqual(box.maxX, 65, accuracy: 1.5)
        XCTAssertEqual(box.midY, 20, accuracy: 1.5)   // 上半部，没有上下颠倒
        let full = SubjectLifter.compose(redImage(), mask: m, cropped: false)!
        XCTAssertEqual(full.width, 100)
        XCTAssertEqual(alpha(full, 40, 20), 255)      // 笔画上：留下
        XCTAssertEqual(alpha(full, 40, 60), 0)        // 下半部：透明
        let cut = SubjectLifter.compose(redImage(), mask: m, cropped: true)!
        XCTAssertEqual(cut.width, Int(box.width))
        XCTAssertEqual(cut.height, Int(box.height))
    }

    func testEraseAfterAddAndSingleDot() {
        let add = BrushStroke(erase: false, width: 0.1, points: [CGPoint(x: 0.2, y: 0.5), CGPoint(x: 0.8, y: 0.5)])
        let erase = BrushStroke(erase: true, width: 0.5, points: [CGPoint(x: 0.75, y: 0.5)])   // 一个点 = 一个圆
        let m = SubjectLifter.applying([add, erase], to: SubjectLifter.blankMask(100, 80))
        let box = SubjectLifter.bounds(of: m)!
        XCTAssertEqual(box.minX, 15, accuracy: 1.5)
        XCTAssertEqual(box.maxX, 50, accuracy: 1.5)   // 右边被以 75 为圆心、半径 25 的圆擦掉
        // 先擦后补：顺序不同结果不同
        let m2 = SubjectLifter.applying([erase, add], to: SubjectLifter.blankMask(100, 80))
        XCTAssertEqual(SubjectLifter.bounds(of: m2)!.maxX, 85, accuracy: 1.5)
    }

    func testStrokesRoundTripOnSticker() {
        let s = UserSticker(png: Data(), style: .cutout)
        XCTAssertNil(s.touchUps)
        let st = [BrushStroke(erase: true, width: 0.05, points: [CGPoint(x: 0.1, y: 0.2)])]
        s.strokes = st
        XCTAssertEqual(s.strokes, st)
        s.strokes = []
        XCTAssertNil(s.touchUps)
    }

    func gray(_ m: CGImage, _ x: Int, _ y: Int) -> UInt8 {
        let ctx = CGContext(data: nil, width: m.width, height: m.height, bitsPerComponent: 8, bytesPerRow: m.width,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.draw(m, in: CGRect(x: 0, y: 0, width: m.width, height: m.height))
        return ctx.data!.assumingMemoryBound(to: UInt8.self)[y * m.width + x]
    }

    /// 两个点挨着涂：两个圆之间的凹口被填平，边成一条顺的线
    func testTouchUpEdgesAreSmoothed() {
        // 200×100，圆心 (80,50)、(112,50)，直径 40；两圆交点在 x=96，交点处上沿 y = 50-12 = 38，圆顶 y = 30
        let a = BrushStroke(erase: false, width: 0.2, points: [CGPoint(x: 0.4, y: 0.5)])
        let b = BrushStroke(erase: false, width: 0.2, points: [CGPoint(x: 0.56, y: 0.5)])
        let m = SubjectLifter.applying([a, b], to: SubjectLifter.blankMask(200, 100))
        XCTAssertGreaterThan(gray(m, 96, 35), 128)   // 原本在凹口外（y<38），修圆后被填上
        XCTAssertGreaterThan(gray(m, 80, 50), 250)   // 里面还是实的
        XCTAssertLessThan(gray(m, 30, 50), 5)        // 外面还是空的
    }

    /// 修圆只动笔画附近：离笔画远的主体边原样保留（直角还是直角）
    func testSmoothingLeavesFarEdgesAlone() {
        let ctx = CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 10, y: 10, width: 60, height: 60))   // 左下原点：一个方块（主体），角在 (10,10)
        let base = ctx.makeImage()!
        let dot = BrushStroke(erase: false, width: 0.05, points: [CGPoint(x: 0.85, y: 0.5)])
        let m = SubjectLifter.applying([dot], to: base)
        // 方块左上角（左上原点 y = 100-70 = 30）的直角没被修圆
        XCTAssertGreaterThan(gray(m, 11, 31), 250)
        XCTAssertGreaterThan(gray(m, 170, 50), 250)  // 点涂上了
    }

    func testSmoothedKeepsEndsAndRemovesJitter() {
        let zig = (0...20).map { CGPoint(x: CGFloat($0) * 2, y: $0 % 2 == 0 ? 0 : 4) }
        let s = BrushStroke.smoothed(zig)
        XCTAssertEqual(s.first, zig.first)
        XCTAssertEqual(s.last, zig.last)
        let mid = s[10]
        XCTAssertEqual(mid.y, 2, accuracy: 0.5)   // 0、4 来回跳的抖动被平均到中间
    }
}
