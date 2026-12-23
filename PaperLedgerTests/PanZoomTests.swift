import XCTest
@testable import PaperLedger

/// 看图的放大平移：捏合时手指下面那一点跟着手指；平移不让图离开原来的范围
final class PanZoomTests: XCTestCase {
    let size = CGSize(width: 300, height: 400)
    let box = CGRect(x: 20, y: 80, width: 260, height: 240)

    /// 视图上的点 → 图上的点（0...1）
    func imagePoint(_ p: CGPoint, _ v: PanZoom) -> CGPoint {
        let b = v.apply(box, in: size)
        return CGPoint(x: (p.x - b.minX) / b.width, y: (p.y - b.minY) / b.height)
    }

    func testPinchKeepsPointUnderFingers() {
        let a = CGPoint(x: 100, y: 150)
        let before = imagePoint(a, PanZoom())
        let v = PanZoom.pinch(from: PanZoom(), magnification: 2, anchor: a, location: a, in: size)
        XCTAssertEqual(v.zoom, 2)
        let after = imagePoint(a, v)
        XCTAssertEqual(after.x, before.x, accuracy: 0.001)
        XCTAssertEqual(after.y, before.y, accuracy: 0.001)
    }

    func testTwoFingerDragPans() {
        let z = PanZoom.pinch(from: PanZoom(), magnification: 3, anchor: CGPoint(x: 150, y: 200),
                              location: CGPoint(x: 150, y: 200), in: size)
        let moved = PanZoom.pinch(from: z, magnification: 1, anchor: CGPoint(x: 150, y: 200),
                                  location: CGPoint(x: 120, y: 190), in: size)
        XCTAssertEqual(moved.pan.width - z.pan.width, -30, accuracy: 0.001)
        XCTAssertEqual(moved.pan.height - z.pan.height, -10, accuracy: 0.001)
    }

    func testClampKeepsImageCoveringOriginalArea() {
        var v = PanZoom(zoom: 2, pan: CGSize(width: 9999, height: -9999))
        v.clamp(box: box, in: size)
        let b = v.apply(box, in: size)
        XCTAssertLessThanOrEqual(b.minX, box.minX + 0.001)
        XCTAssertGreaterThanOrEqual(b.maxY, box.maxY - 0.001)
        var one = PanZoom(zoom: 1, pan: CGSize(width: 50, height: 50))
        one.clamp(box: box, in: size)
        XCTAssertEqual(one.pan, .zero, "不放大时不能挪")
        XCTAssertEqual(PanZoom.pinch(from: PanZoom(), magnification: 100, anchor: .zero, location: .zero, in: size).zoom,
                       PanZoom.maxZoom)
    }
}

/// 裁剪页缩放图片时框在屏幕上不动：框住的那块图跟着变
final class CropFrameFixedTests: XCTestCase {
    let size = CGSize(width: 300, height: 400)
    let base = CGRect(x: 20, y: 80, width: 260, height: 240)

    func testZoomKeepsFrameOnScreen() {
        let rect = CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6)
        let screen = CropMath.screenRect(rect, in: base)
        let v = PanZoom.pinch(from: PanZoom(), magnification: 2, anchor: CGPoint(x: 150, y: 200),
                              location: CGPoint(x: 150, y: 200), in: size)
        let zoomedBox = v.apply(base, in: size)
        let r2 = CropMath.imageRect(screen, in: zoomedBox)
        let screen2 = CropMath.screenRect(r2, in: zoomedBox)
        XCTAssertEqual(screen2.minX, screen.minX, accuracy: 0.01, "框在屏幕上没动")
        XCTAssertEqual(screen2.width, screen.width, accuracy: 0.01)
        XCTAssertEqual(r2.width, 0.3, accuracy: 0.001, "放大两倍，框住的图只剩一半宽")
    }

    func testFrameOutsideImageIsTrimmed() {
        // 整张框着时缩小回去：框超出图的部分收进来
        let r = CropMath.imageRect(CGRect(x: -100, y: 0, width: 1000, height: 1000), in: base)
        XCTAssertEqual(r, CropMath.full)
        let tiny = CropMath.imageRect(CGRect(x: 100, y: 150, width: 2, height: 2), in: base)
        XCTAssertEqual(tiny.width, CropMath.minSide, accuracy: 0.0001)
    }
}

/// 裁剪编辑：图片在下层随便挪、缩放，框在上层只改大小；图始终盖满框
final class CropCoverTests: XCTestCase {
    let size = CGSize(width: 300, height: 400)
    let base = CGRect(x: 20, y: 80, width: 260, height: 240)

    func testPanImageUnderFixedFrame() {
        // 框住中间一块，不放大也能把图往右挪：框住的那块往图的左边移
        let f = CropMath.screenRect(CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2), in: base)
        var v = PanZoom(zoom: 1, pan: CGSize(width: 30, height: 0))
        v.cover(f, box: base, in: size)
        XCTAssertEqual(v.pan.width, 30, accuracy: 0.001, "图盖得住框就照拖")
        let r = CropMath.imageRect(f, in: v.apply(base, in: size))
        XCTAssertLessThan(r.minX, 0.4)
        XCTAssertEqual(r.width, 0.2, accuracy: 0.001)
    }

    func testImageAlwaysCoversFrame() {
        let f = CropMath.screenRect(CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8), in: base)
        var v = PanZoom(zoom: 1, pan: CGSize(width: 9999, height: -9999))
        v.cover(f, box: base, in: size)
        let b = v.apply(base, in: size)
        XCTAssertLessThanOrEqual(b.minX, f.minX + 0.001); XCTAssertGreaterThanOrEqual(b.maxY, f.maxY - 0.001)
        // 框比原始大小的图还大（框伸进了留白）：图至少放大到盖住框
        let wide = CGRect(x: 5, y: 100, width: 290, height: 100)
        var w = PanZoom()
        w.cover(wide, box: base, in: size)
        XCTAssertGreaterThanOrEqual(w.apply(base, in: size).width, 290 - 0.001)
    }
}

