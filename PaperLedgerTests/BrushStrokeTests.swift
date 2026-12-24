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
        let m = SubjectLifter.applying([add], to: SubjectLifter.blankMask(100, 80), photo: redImage())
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
        let m = SubjectLifter.applying([add, erase], to: SubjectLifter.blankMask(100, 80), photo: redImage())
        let box = SubjectLifter.bounds(of: m)!
        XCTAssertEqual(box.minX, 15, accuracy: 1.5)
        XCTAssertEqual(box.maxX, 50, accuracy: 1.5)   // 右边被以 75 为圆心、半径 25 的圆擦掉
        // 先擦后补：顺序不同结果不同
        let m2 = SubjectLifter.applying([erase, add], to: SubjectLifter.blankMask(100, 80), photo: redImage())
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
        let m = SubjectLifter.applying([a, b], to: SubjectLifter.blankMask(200, 100), photo: redImage())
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
        let m = SubjectLifter.applying([dot], to: base, photo: redImage())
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

    // MARK: 贴边

    /// 200×100 的照片：米色底，中间一块红（x 60...140, y 20...80，左上原点）；可选在红块里挖一块白（和底色一样）
    func photo(whiteHole: Bool = false) -> CGImage {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 200, height: 100), format: f).image { c in
            UIColor(red: 0.92, green: 0.9, blue: 0.82, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
            UIColor(red: 0.7, green: 0.15, blue: 0.1, alpha: 1).setFill(); c.fill(CGRect(x: 60, y: 20, width: 80, height: 60))
            if whiteHole { UIColor(red: 0.92, green: 0.9, blue: 0.82, alpha: 1).setFill(); c.fill(CGRect(x: 75, y: 30, width: 50, height: 40)) }
        }.cgImage!
    }

    /// 笔的中心走在红块上，粗笔四边都超出到米色底上：贴边只要红块，不贴边整笔都要
    func testSnapAddKeepsOnlyObject() {
        let stroke = BrushStroke(erase: false, width: 0.4, points: [CGPoint(x: 0.35, y: 0.5), CGPoint(x: 0.65, y: 0.5)], snap: true)
        let m = SubjectLifter.applying([stroke], to: SubjectLifter.blankMask(200, 100), photo: photo())
        XCTAssertGreaterThan(gray(m, 100, 50), 250)   // 红块上：要
        XCTAssertGreaterThan(gray(m, 63, 50), 200)    // 红块边里面一点：要
        XCTAssertGreaterThan(gray(m, 100, 23), 200)
        XCTAssertLessThan(gray(m, 50, 50), 10)        // 超出到底色上：不要
        XCTAssertLessThan(gray(m, 150, 50), 10)
        XCTAssertLessThan(gray(m, 100, 15), 10)
        var plain = stroke; plain.snap = false
        let p = SubjectLifter.applying([plain], to: SubjectLifter.blankMask(200, 100), photo: photo())
        XCTAssertGreaterThan(gray(p, 50, 50), 250)    // 不贴边：涂到哪算哪
    }

    /// 红框里面是和底色一样的白：被红框围住，贴边时一起填上；框外的底色不要
    func testSnapFillsEnclosedArea() {
        let stroke = BrushStroke(erase: false, width: 0.45, points: [CGPoint(x: 0.25, y: 0.5), CGPoint(x: 0.75, y: 0.5)], snap: true)
        let m = SubjectLifter.applying([stroke], to: SubjectLifter.blankMask(200, 100), photo: photo(whiteHole: true))
        XCTAssertGreaterThan(gray(m, 100, 50), 250)   // 框里的白：被围住，填上
        XCTAssertGreaterThan(gray(m, 65, 50), 250)    // 红框本身
        XCTAssertLessThan(gray(m, 45, 50), 10)        // 框外底色
    }

    /// 主体多带了一块底色：贴边擦掉只擦底色，红块留着
    func testSnapEraseKeepsObject() {
        let ctx = CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 40, y: 20, width: 100, height: 60))   // 主体遮罩多出了红块左边 x 40...60 的底色
        let erase = BrushStroke(erase: true, width: 0.15, points: [CGPoint(x: 0.22, y: 0.3), CGPoint(x: 0.22, y: 0.7)], snap: true)
        let m = SubjectLifter.applying([erase], to: ctx.makeImage()!, photo: photo())
        XCTAssertLessThan(gray(m, 45, 50), 10)        // 多出来的底色：擦掉
        XCTAssertGreaterThan(gray(m, 64, 50), 250)    // 红块：笔画盖到了也留着
    }

    /// 0.8.37 存的笔画没有 snap：读出来是 false
    func testOldStrokeDecodesWithoutSnap() throws {
        let json = #"[{"erase":false,"width":0.1,"points":[[0.1,0.2]]}]"#
        let s = try JSONDecoder().decode([BrushStroke].self, from: Data(json.utf8))
        XCTAssertEqual(s.first?.snap, false)
    }

    // MARK: 点选同色

    /// 200×100 黑底；两个块 x 30...90、110...170，y 20...80（左上原点），每块外圈 3 像素白边、里面黑（像 logo 的字）
    func logo() -> CGImage {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 200, height: 100), format: f).image { c in
            UIColor.black.setFill(); c.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
            for x in [30, 110] {
                UIColor.white.setFill(); c.fill(CGRect(x: x, y: 20, width: 60, height: 60))
                UIColor.black.setFill(); c.fill(CGRect(x: x + 3, y: 23, width: 54, height: 54))
            }
        }.cgImage!
    }

    /// 主体把两个字和中间的黑缝一起框进来了：点一下缝，只去掉缝，字里面的黑被白边隔开，留着
    func testPickEraseRemovesOnlyTappedRegion() {
        let ctx = CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 30, y: 20, width: 140, height: 60))
        let tap = BrushStroke(erase: true, width: 0, points: [CGPoint(x: 0.5, y: 0.5)], fill: true)
        let m = SubjectLifter.applying([tap], to: ctx.makeImage()!, photo: logo())
        XCTAssertEqual(gray(m, 100, 50), 0)       // 缝：去掉
        XCTAssertEqual(gray(m, 100, 25), 0)
        XCTAssertEqual(gray(m, 60, 50), 255)      // 字里面的黑：留着
        XCTAssertEqual(gray(m, 140, 50), 255)
        XCTAssertEqual(gray(m, 31, 50), 255)      // 白边：留着
    }

    /// 从空白开始，点一下字里面：只补上那一块黑，白边和外面的黑都不补
    func testPickAddFillsTappedRegion() {
        let tap = BrushStroke(erase: false, width: 0, points: [CGPoint(x: 0.3, y: 0.5)], fill: true)
        let m = SubjectLifter.applying([tap], to: SubjectLifter.blankMask(200, 100), photo: logo())
        XCTAssertEqual(gray(m, 60, 50), 255)
        XCTAssertEqual(gray(m, 31, 50), 0)
        XCTAssertEqual(gray(m, 10, 50), 0)
        XCTAssertEqual(gray(m, 140, 50), 0)
    }

    /// 魔术擦：整张选上，点一下黑底——字之间、字外面的黑都去掉，字里面的黑（被白边围住）和白边留着
    func testMagicEraseKeepsLetters() {
        let tap = BrushStroke(erase: true, width: 0, points: [CGPoint(x: 0.02, y: 0.05)], fill: true)
        let m = SubjectLifter.applying([.wholePhoto, tap], to: SubjectLifter.blankMask(200, 100), photo: logo())
        XCTAssertEqual(gray(m, 5, 5), 0)          // 外面的黑
        XCTAssertEqual(gray(m, 100, 50), 0)       // 字缝
        XCTAssertEqual(gray(m, 60, 50), 255)      // 字里面的黑
        XCTAssertEqual(gray(m, 31, 50), 255)      // 白边
    }

    func testWholePhotoRoundTrip() throws {
        let data = try JSONEncoder().encode([BrushStroke.wholePhoto])
        XCTAssertEqual(try JSONDecoder().decode([BrushStroke].self, from: data), [.wholePhoto])
    }

    // MARK: 只留这块

    /// 两块中间有一条窄桥连着（像两个人挨着）：直接点左边那块，两块都留着（连在一起）；
    /// 先用擦除沿桥切一刀再点左边，右边那块去掉
    func testKeepPieceAfterCut() {
        let ctx = CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 20, y: 20, width: 60, height: 60))
        ctx.fill(CGRect(x: 120, y: 20, width: 60, height: 60))
        ctx.fill(CGRect(x: 80, y: 45, width: 40, height: 10))   // 桥
        let base = ctx.makeImage()!
        let tap = BrushStroke(erase: false, width: 0, points: [CGPoint(x: 0.25, y: 0.5)], keep: true)
        let joined = SubjectLifter.applying([tap], to: base, photo: redImage())
        XCTAssertEqual(gray(joined, 150, 50), 255, "没切开：连着的都算这一块")
        let cut = BrushStroke(erase: true, width: 0.05, points: [CGPoint(x: 0.5, y: 0.3), CGPoint(x: 0.5, y: 0.7)])
        let m = SubjectLifter.applying([cut, tap], to: base, photo: redImage())
        XCTAssertEqual(gray(m, 50, 50), 255)      // 点的那块留着
        XCTAssertEqual(gray(m, 150, 50), 0)       // 切开后的另一块去掉
        XCTAssertEqual(gray(m, 110, 50), 0)       // 桥的另一半也去掉
    }

    func testKeepTapOutsideDoesNothing() {
        let tap = BrushStroke(erase: false, width: 0, points: [CGPoint(x: 0.5, y: 0.5)], keep: true)
        let m = SubjectLifter.applying([.wholePhoto, BrushStroke(erase: true, width: 0.2, points: [CGPoint(x: 0.5, y: 0.5)]), tap],
                                       to: SubjectLifter.blankMask(200, 100), photo: redImage())
        XCTAssertEqual(gray(m, 10, 10), 255, "点在擦掉的地方：不动，其余还在")
    }
}
