import XCTest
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
}
