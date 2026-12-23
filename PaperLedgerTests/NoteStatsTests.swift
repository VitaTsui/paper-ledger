import XCTest
import SwiftData
@testable import PaperLedger

/// 名目统计：同一名目合并计次数和金额；空名目不计；只算当前收支类型
@MainActor
final class NoteStatsTests: XCTestCase {
    var holder: ModelContainer!

    func testByNote() throws {
        holder = try ModelContainer(for: LedgerCategory.self, LedgerEntry.self, PageItem.self, MonthBudget.self,
                                    RecurringRule.self, PagePaper.self,
                                    configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = holder.mainContext
        let data: [(Int, String, EntryKind)] = [
            (1500, "咖啡", .expense), (1800, " 咖啡 ", .expense), (3000, "午饭", .expense),
            (999, "", .expense), (5000, "咖啡", .income),
        ]
        let entries = data.map { cents, note, kind in
            let e = LedgerEntry(amountCents: cents, kind: kind, note: note, date: .now, category: nil)
            ctx.insert(e)
            return e
        }
        let sums = Stats.byNote(entries, kind: .expense)
        XCTAssertEqual(sums.map(\.name), ["咖啡", "午饭"])
        XCTAssertEqual(sums.map(\.count), [2, 1])
        XCTAssertEqual(sums.map(\.cents), [3300, 3000])
        XCTAssertEqual(Stats.byNote(entries, kind: .income).map(\.count), [1])
    }
}
