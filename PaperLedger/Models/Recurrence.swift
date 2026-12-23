import Foundation
import SwiftData

enum Recurrence {
    /// 第 n 次发生的时间：始终从 startDate 往后推 n×interval 个单位（31 号在 2 月落到 28/29 号，3 月又回到 31 号）
    static func occurrence(_ rule: RecurringRule, _ n: Int) -> Date? {
        Calendar.current.date(byAdding: rule.unit.component, value: n * max(rule.interval, 1), to: rule.startDate)
    }

    /// 下一次（晚于 now 和已生成时间）的发生时间；已结束返回 nil
    static func next(_ rule: RecurringRule, after now: Date = .now) -> Date? {
        let floor = max(now, rule.lastGeneratedAt ?? .distantPast)
        for n in 0..<5000 {
            guard let d = occurrence(rule, n) else { return nil }
            if let end = rule.endDate, d > end.startOfDay.adding(days: 1) { return nil }
            if d > floor { return d }
        }
        return nil
    }

    static func describe(_ rule: RecurringRule) -> String {
        let every = rule.interval <= 1 ? "每\(rule.unit.title)" : "每 \(rule.interval) \(rule.unit.title)"
        let start = rule.startDate
        switch rule.unit {
        case .day: return every
        case .week: return every + " " + Fmt.string(start, "EEE")
        case .month: return every + " \(Calendar.current.component(.day, from: start)) 号"
        case .year: return every + " " + Fmt.string(start, "M月d日")
        }
    }

    /// 折算成每月大约多少（用于汇总）
    /// 每月大约多少（原币）。折算成本位币由调用方用汇率乘，见 RecurringListView
    static func monthlyAmount(_ rule: RecurringRule) -> Double {
        let perUnit: Double
        switch rule.unit {
        case .day: perUnit = 30.44
        case .week: perUnit = 4.35
        case .month: perUnit = 1
        case .year: perUnit = 1.0 / 12
        }
        return Double(rule.amountCents) * perUnit / Double(max(rule.interval, 1))
    }

    /// 按给定汇率表（币种 → 1 单位折合多少本位币）汇总每月固定收支。
    /// 没有汇率的币种不会按 0 悄悄算进去，而是放进 missing 里交给界面提示
    static func monthlyTotal(_ rules: [RecurringRule], kind: EntryKind, rates: [String: Double])
        -> (cents: Int, missing: Set<String>) {
        var total = 0.0
        var missing = Set<String>()
        for r in rules where r.enabled && r.kind == kind {
            guard let rate = r.currencyCode == CurrencyBook.base ? 1 : rates[r.currencyCode] else {
                missing.insert(r.currencyCode)
                continue
            }
            total += monthlyAmount(r) * rate
        }
        return (Int(total.rounded()), missing)
    }

    /// 把所有已到期、还没记的发生补记成账目。启动和回到前台时调用
    @discardableResult
    static func generateDue(in context: ModelContext, now: Date = .now) -> Int {
        let rules = (try? context.fetch(FetchDescriptor<RecurringRule>(predicate: #Predicate { $0.enabled }))) ?? []
        var created = 0
        for rule in rules where rule.amountCents > 0 {
            let floor = rule.lastGeneratedAt ?? .distantPast
            var latest = rule.lastGeneratedAt
            for n in 0..<5000 {
                guard let d = occurrence(rule, n), d <= now else { break }
                if let end = rule.endDate, d > end.startOfDay.adding(days: 1) { break }
                guard d > floor else { continue }
                let entry = LedgerEntry(amountCents: rule.amountCents, kind: rule.kind, note: rule.name,
                                        date: d, category: rule.category)
                entry.recurringRuleID = rule.uid
                if rule.currencyCode != CurrencyBook.base {
                    entry.currencyCode = rule.currencyCode
                    entry.fxRate = FX.cached(from: rule.currencyCode, to: CurrencyBook.base) ?? 0
                    entry.fxPending = true // 由 FX.resolvePending 按当天补汇率
                }
                context.insert(entry)
                JournalLayout.addCard(for: entry, in: context)
                latest = d
                created += 1
            }
            rule.lastGeneratedAt = latest
        }
        return created
    }
}
