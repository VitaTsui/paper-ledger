import XCTest
import SwiftUI
@testable import PaperLedger

@MainActor
final class CategoryIconGroupTests: XCTestCase {
    /// 新增分类里每个图标都要有资源（ph-<名字>），分组标题不重复
    func testEveryGroupedIconHasAsset() {
        let titles = CategoryIcons.groups.map(\.title)
        XCTAssertEqual(Set(titles).count, titles.count)
        XCTAssertTrue(titles.contains("生活"))
        for g in CategoryIcons.groups {
            for name in g.icons {
                XCTAssertNotNil(UIImage(named: "ph-" + name), "\(g.title) 组缺图标 \(name)")
            }
        }
    }
}
