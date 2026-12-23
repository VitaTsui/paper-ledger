import XCTest
import CoreGraphics
@testable import PaperLedger

/// 抠出的主体可以裁剪：裁剪框计算 + 真的裁掉像素
final class CutoutCropTests: XCTestCase {
    func testDragCornerShrinksAndClamps() {
        let full = CropMath.full
        let r = CropMath.apply(.topLeading, to: full, delta: CGSize(width: 0.2, height: 0.3))
        XCTAssertEqual(r.minX, 0.2, accuracy: 1e-9); XCTAssertEqual(r.minY, 0.3, accuracy: 1e-9)
        XCTAssertEqual(r.maxX, 1, accuracy: 1e-9); XCTAssertEqual(r.maxY, 1, accuracy: 1e-9)
        // 往外拖不会超出图片
        let out = CropMath.apply(.bottomTrailing, to: r, delta: CGSize(width: 0.5, height: 0.5))
        XCTAssertEqual(out.maxX, 1, accuracy: 1e-9); XCTAssertEqual(out.maxY, 1, accuracy: 1e-9)
        // 拖过头不会翻转或缩成线
        let tiny = CropMath.apply(.topLeading, to: r, delta: CGSize(width: 5, height: 5))
        XCTAssertEqual(tiny.width, CropMath.minSide, accuracy: 1e-9)
        XCTAssertEqual(tiny.height, CropMath.minSide, accuracy: 1e-9)
    }

    func testDragEdgeMovesOneSide() {
        let r = CGRect(x: 0.2, y: 0.2, width: 0.5, height: 0.5)
        let t = CropMath.apply(.top, to: r, delta: CGSize(width: 0.3, height: -0.1))
        XCTAssertEqual(t.minX, 0.2, accuracy: 1e-9, "拖上边不动左右")
        XCTAssertEqual(t.minY, 0.1, accuracy: 1e-9); XCTAssertEqual(t.maxY, 0.7, accuracy: 1e-9)
        let tr = CropMath.apply(.trailing, to: r, delta: CGSize(width: 0.9, height: 0.9))
        XCTAssertEqual(tr.maxX, 1, accuracy: 1e-9); XCTAssertEqual(tr.minY, 0.2, accuracy: 1e-9)
        // 放大时框不出看得到的那块
        let vis = CGRect(x: 0.1, y: 0.1, width: 0.7, height: 0.7)
        let b = CropMath.apply(.bottomLeading, to: r, delta: CGSize(width: -0.5, height: 0.5), bounds: vis)
        XCTAssertEqual(b.minX, 0.1, accuracy: 1e-9); XCTAssertEqual(b.maxY, 0.8, accuracy: 1e-9)
    }

    func testCropCutsPixels() {
        let ctx = CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        let art = ctx.makeImage()!
        XCTAssertTrue(StickerBaker.crop(art, CropMath.full) === art, "整张不裁")
        let c = StickerBaker.crop(art, CGRect(x: 0.25, y: 0.5, width: 0.5, height: 0.5))
        XCTAssertEqual(c.width, 100); XCTAssertEqual(c.height, 50)
        // 裁过的图加白边后比没裁的小
        XCTAssertLessThan(StickerBaker.diecut(c).width, StickerBaker.diecut(art).width)
    }
}

/// 多选一起拖：整组按最靠边的元素限制在纸面内
final class GroupMoveClampTests: XCTestCase {
    func testClampByOutermostItem() {
        let size = CGSize(width: 400, height: 600)
        let pos = [CGPoint(x: 0.2, y: 0.5), CGPoint(x: 0.9, y: 0.5)]
        // 往右拖 100：最右那个只能再走 (0.98-0.9)*400 = 32
        let d = JournalLayout.clampGroupMove(CGSize(width: 100, height: 0), positions: pos, size: size)
        XCTAssertEqual(d.width, 32, accuracy: 0.01)
        // 往左拖 100：最左那个能走 (0.2-0.02)*400 = 72
        XCTAssertEqual(JournalLayout.clampGroupMove(CGSize(width: -100, height: 0), positions: pos, size: size).width, -72, accuracy: 0.01)
        // 范围内不变
        XCTAssertEqual(JournalLayout.clampGroupMove(CGSize(width: 10, height: -20), positions: pos, size: size), CGSize(width: 10, height: -20))
    }
}

/// 多选整组：外框包住所有元素；整组缩放旋转以外框中心为基准
final class GroupTransformTests: XCTestCase {
    func testBoxWrapsMembers() {
        let box = GroupBox.bounds([
            .init(center: CGPoint(x: 100, y: 100), size: CGSize(width: 40, height: 20), rotation: 0),
            .init(center: CGPoint(x: 200, y: 160), size: CGSize(width: 40, height: 20), rotation: 90),
        ])!
        // 第二个转了 90°：占 20×40。x 80...210，y 90...180
        XCTAssertEqual(box.center.x, 145, accuracy: 0.001)
        XCTAssertEqual(box.center.y, 135, accuracy: 0.001)
        XCTAssertEqual(box.size.width, 130, accuracy: 0.001)
        XCTAssertEqual(box.size.height, 90, accuracy: 0.001)
    }

    func testScaleAndRotateAroundPivot() {
        let pivot = CGPoint(x: 100, y: 100)
        let p = GroupTransform(scale: 2).apply(CGPoint(x: 110, y: 100), pivot: pivot)
        XCTAssertEqual(p.x, 120, accuracy: 0.001); XCTAssertEqual(p.y, 100, accuracy: 0.001)
        let q = GroupTransform(rotation: 90).apply(CGPoint(x: 110, y: 100), pivot: pivot)
        XCTAssertEqual(q.x, 100, accuracy: 0.001); XCTAssertEqual(q.y, 110, accuracy: 0.001)
        XCTAssertEqual(GroupTransform(offset: CGSize(width: 5, height: -5)).apply(pivot, pivot: pivot), CGPoint(x: 105, y: 95))
    }

    func testScaleClampedSoEveryItemStaysInRange() {
        // 一个已经 5 倍（上限 6）：整组最多再放大 1.2 倍；一个 0.5 倍（下限 0.4）：最多缩到 0.8
        XCTAssertEqual(GroupBox.clampScale(2, itemScales: [1, 5]), 1.2, accuracy: 0.0001)
        XCTAssertEqual(GroupBox.clampScale(0.1, itemScales: [0.5, 1]), 0.8, accuracy: 0.0001)
    }

    func testShiftInside() {
        let s = JournalLayout.shiftInside([CGPoint(x: 1.1, y: 0.5), CGPoint(x: 0.6, y: 0.5)])
        XCTAssertEqual(s.width, -0.12, accuracy: 0.0001)
        XCTAssertEqual(s.height, 0)
    }
}

/// 多选外框：竖直矩形，刚好包住旋转后的元素
final class GroupBoundsTests: XCTestCase {
    func testRotatedMemberBoundsAreTight() {
        // 80×40 转 90°：占 40×80
        let box = GroupBox.bounds([.init(center: CGPoint(x: 100, y: 100), size: CGSize(width: 80, height: 40), rotation: 90)])!
        XCTAssertEqual(box.size.width, 40, accuracy: 0.01)
        XCTAssertEqual(box.size.height, 80, accuracy: 0.01)
    }

    func testTransformedMembers() {
        let m = GroupBox.Member(center: CGPoint(x: 110, y: 100), size: CGSize(width: 10, height: 10), rotation: 0)
        let t = m.transformed(GroupTransform(scale: 2, rotation: 90), pivot: CGPoint(x: 100, y: 100))
        XCTAssertEqual(t.center.x, 100, accuracy: 0.001); XCTAssertEqual(t.center.y, 120, accuracy: 0.001)
        XCTAssertEqual(t.size, CGSize(width: 20, height: 20)); XCTAssertEqual(t.rotation, 90)
    }

    func testRotatedBoxFollowsGroup() {
        // 两个都转了 30° 的元素沿 30° 方向排开：30° 的外框刚好是 170×40
        let r = Double.pi / 6
        let ms: [GroupBox.Member] = [
            .init(center: CGPoint(x: 100, y: 100), size: CGSize(width: 80, height: 40), rotation: 30),
            .init(center: CGPoint(x: 100 + 90 * cos(r), y: 100 + 90 * sin(r)), size: CGSize(width: 80, height: 40), rotation: 30),
        ]
        let box = GroupBox.around(ms, angle: 30)!
        XCTAssertEqual(box.size.width, 170, accuracy: 0.01)
        XCTAssertEqual(box.size.height, 40, accuracy: 0.01)
        XCTAssertEqual(box.center.x, 100 + 45 * cos(r), accuracy: 0.01)
        XCTAssertEqual(box.center.y, 100 + 45 * sin(r), accuracy: 0.01)
        // 竖直框更大
        XCTAssertGreaterThan(GroupBox.bounds(ms)!.size.height, 40)
    }
}
