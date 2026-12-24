import XCTest
import SwiftUI
import SwiftData
@testable import PaperLedger

final class AngleMathTests: XCTestCase {
    func testNormalize() {
        XCTAssertEqual(AngleMath.normalized(195), -165)
        XCTAssertEqual(AngleMath.normalized(-195), 165)
        XCTAssertEqual(AngleMath.normalized(360), 0)
        XCTAssertEqual(AngleMath.normalized(180), 180)
        XCTAssertEqual(AngleMath.normalized(-180), 180)
        XCTAssertEqual(AngleMath.normalized(-15), -15)
    }

    /// 真机崩溃：两指捏到重合时手势报 NaN，存进角度后底栏 Int(NaN) 闪退
    func testGestureReadingDropsNaN() {
        XCTAssertEqual(GestureReading.rotation(.degrees(.nan)), .zero)
        XCTAssertEqual(GestureReading.rotation(.degrees(.infinity)), .zero)
        XCTAssertEqual(GestureReading.rotation(.degrees(30)), .degrees(30))
        XCTAssertEqual(GestureReading.magnification(.nan), 1)
        XCTAssertEqual(GestureReading.magnification(0), 1)
        XCTAssertEqual(GestureReading.magnification(.infinity), 1)
        XCTAssertEqual(GestureReading.magnification(0.5), 0.5)
    }

    /// 已经存下 NaN 的元素启动时修回来
    @MainActor func testRepairStoredNaN() throws {
        let c = try ModelContainer(for: PageItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = c.mainContext
        let bad = PageItem(day: .now, kind: .image, x: 0.5, y: 0.5, z: 0, content: "")
        bad.rotation = .nan; bad.scale = .nan
        let ok = PageItem(day: .now, kind: .image, x: 0.5, y: 0.5, rotation: 30, z: 1, content: "")
        ok.scale = 2
        ctx.insert(bad); ctx.insert(ok)
        XCTAssertEqual(PageItemRepair.run(in: ctx), 1)
        XCTAssertEqual(bad.rotation, 0); XCTAssertEqual(bad.scale, 1)
        XCTAssertEqual(ok.rotation, 30); XCTAssertEqual(ok.scale, 2)
        XCTAssertEqual(PageItemRepair.run(in: ctx), 0)
    }
}
