import Foundation
import SwiftData

struct CurrencyInfo: Identifiable, Hashable {
    let code: String
    let name: String
    let symbol: String
    var digits: Int = 2
    /// Frankfurter（欧洲央行数据）能查到汇率；不能查的只能手动填
    var online = true
    var id: String { code }
}

/// 币种表和本位币设置
enum CurrencyBook {
    static let baseKey = "baseCurrency"

    static var base: String { UserDefaults.standard.string(forKey: baseKey) ?? "CNY" }

    static let all: [CurrencyInfo] = [
        CurrencyInfo(code: "CNY", name: "人民币", symbol: "¥"),
        CurrencyInfo(code: "USD", name: "美元", symbol: "$"),
        CurrencyInfo(code: "HKD", name: "港币", symbol: "HK$"),
        CurrencyInfo(code: "JPY", name: "日元", symbol: "JP¥", digits: 0),
        CurrencyInfo(code: "EUR", name: "欧元", symbol: "€"),
        CurrencyInfo(code: "GBP", name: "英镑", symbol: "£"),
        CurrencyInfo(code: "KRW", name: "韩元", symbol: "₩", digits: 0),
        CurrencyInfo(code: "TWD", name: "新台币", symbol: "NT$", online: false),
        CurrencyInfo(code: "MOP", name: "澳门元", symbol: "MOP$", online: false),
        CurrencyInfo(code: "SGD", name: "新加坡元", symbol: "S$"),
        CurrencyInfo(code: "THB", name: "泰铢", symbol: "฿"),
        CurrencyInfo(code: "MYR", name: "马来西亚林吉特", symbol: "RM"),
        CurrencyInfo(code: "AUD", name: "澳元", symbol: "A$"),
        CurrencyInfo(code: "CAD", name: "加元", symbol: "C$"),
        CurrencyInfo(code: "NZD", name: "新西兰元", symbol: "NZ$"),
        CurrencyInfo(code: "CHF", name: "瑞士法郎", symbol: "CHF "),
        CurrencyInfo(code: "VND", name: "越南盾", symbol: "₫", digits: 0, online: false),
        CurrencyInfo(code: "IDR", name: "印尼盾", symbol: "Rp", digits: 0),
        CurrencyInfo(code: "PHP", name: "菲律宾比索", symbol: "₱"),
        CurrencyInfo(code: "INR", name: "印度卢比", symbol: "₹"),
    ]

    static func info(_ code: String) -> CurrencyInfo {
        all.first { $0.code == code } ?? CurrencyInfo(code: code, name: code, symbol: code + " ")
    }

    /// 本位币是人民币时，人民币就显示 ¥；本位币换成别的，日元也是 ¥，要区分时用 JP¥
    static func symbol(_ code: String) -> String { info(code).symbol }
}

// MARK: - 汇率

enum FXError: Error { case unsupported, network }

/// 汇率：Frankfurter 免费接口（欧洲央行数据，无需注册）。请求里只有币种代码和日期
enum FX {
    private static let host = "https://api.frankfurter.dev/v1"
    private static let cacheKey = "fxLatestCache" // [「USD>CNY」: 汇率]，离线时兜底展示用

    static func dayString(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    /// 某一天 1 from = ? to。周末和节假日接口会返回之前最近一个工作日的汇率
    static func rate(from: String, to: String, on date: Date) async throws -> Double {
        if from == to { return 1 }
        guard CurrencyBook.info(from).online, CurrencyBook.info(to).online else { throw FXError.unsupported }
        let day = date > .now ? "latest" : dayString(date)
        let url = URL(string: "\(host)/\(day)?base=\(from)&symbols=\(to)")!
        struct Resp: Decodable { let rates: [String: Double] }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            guard let r = try JSONDecoder().decode(Resp.self, from: data).rates[to] else { throw FXError.network }
            remember(from: from, to: to, rate: r)
            return r
        } catch let e as FXError { throw e } catch { throw FXError.network }
    }

    /// 一段时间内每个工作日的汇率，用于批量补算
    static func series(from: String, to: String, start: Date, end: Date) async throws -> [(Date, Double)] {
        if from == to { return [(start, 1)] }
        guard CurrencyBook.info(from).online, CurrencyBook.info(to).online else { throw FXError.unsupported }
        // 往前多取 7 天，保证区间第一天是周末时也有前一个工作日的汇率
        let url = URL(string: "\(host)/\(dayString(start.adding(days: -7)))..\(dayString(end))?base=\(from)&symbols=\(to)")!
        struct Resp: Decodable { let rates: [String: [String: Double]] }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let resp = try JSONDecoder().decode(Resp.self, from: data)
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd"
            return resp.rates.compactMap { k, v in
                guard let d = f.date(from: k), let r = v[to] else { return nil }
                return (d, r)
            }
            .sorted { $0.0 < $1.0 }
        } catch { throw FXError.network }
    }

    static func remember(from: String, to: String, rate: Double) {
        var cache = UserDefaults.standard.dictionary(forKey: cacheKey) as? [String: Double] ?? [:]
        cache["\(from)>\(to)"] = rate
        UserDefaults.standard.set(cache, forKey: cacheKey)
    }

    /// 最近一次查到的汇率（只用来在输入时预填，不当作那一天的真实汇率保存）
    static func cached(from: String, to: String) -> Double? {
        if from == to { return 1 }
        return (UserDefaults.standard.dictionary(forKey: cacheKey) as? [String: Double])?["\(from)>\(to)"]
    }

    /// 把所有「待换算」的外币账按各自日期补上汇率。启动、回到前台、换本位币后调用
    @MainActor
    static func resolvePending(in context: ModelContext) async -> (resolved: Int, failed: Int) {
        let pending = (try? context.fetch(FetchDescriptor<LedgerEntry>(predicate: #Predicate { $0.fxPending }))) ?? []
        guard !pending.isEmpty else { return (0, 0) }
        let base = CurrencyBook.base
        var resolved = 0, failed = 0
        for (code, list) in Dictionary(grouping: pending, by: \.currencyCode) {
            if code == base {
                list.forEach { $0.fxRate = 1; $0.fxPending = false }
                resolved += list.count
                continue
            }
            let dates = list.map(\.date)
            guard let series = try? await series(from: code, to: base, start: dates.min()!, end: dates.max()!),
                  !series.isEmpty else {
                failed += list.count
                continue
            }
            for e in list {
                // 取当天或之前最近一个工作日的汇率
                if let r = series.last(where: { $0.0 <= e.date.startOfDay.adding(days: 1) })?.1 ?? series.first?.1 {
                    e.fxRate = r
                    e.fxPending = false
                    resolved += 1
                }
            }
        }
        return (resolved, failed)
    }

    /// 换本位币：所有账重新按各自日期折算；预算按当前汇率换成新币种
    @MainActor
    static func changeBase(to newBase: String, in context: ModelContext) async throws {
        let old = CurrencyBook.base
        guard newBase != old else { return }
        let budgetRate = try await rate(from: old, to: newBase, on: .now) // 先确认能联网再改，避免改到一半
        UserDefaults.standard.set(newBase, forKey: CurrencyBook.baseKey)
        for b in (try? context.fetch(FetchDescriptor<MonthBudget>())) ?? [] {
            b.amountCents = Int((Double(b.amountCents) * budgetRate).rounded())
        }
        for e in (try? context.fetch(FetchDescriptor<LedgerEntry>())) ?? [] {
            if e.currencyCode == newBase {
                e.fxRate = 1
                e.fxPending = false
            } else {
                // 先放一个临时汇率，补算失败时统计也不至于是 0
                e.fxRate = cached(from: e.currencyCode, to: newBase) ?? 0
                e.fxPending = true
            }
        }
        _ = await resolvePending(in: context)
    }
}

// MARK: - 显示

import SwiftUI

/// 外币账的本位币折算提示：「≈¥89.5」或「待换算」
struct BaseAmountHint: View {
    let entry: LedgerEntry
    var size: CGFloat = 11

    var body: some View {
        if entry.isForeign {
            Group {
                if entry.fxPending && entry.fxRate == 0 {
                    Text("待换算")
                } else {
                    Text("≈" + Money.format(entry.baseCents) + (entry.fxPending ? "（暂估）" : ""))
                }
            }
            .font(Theme.hand(size))
            .foregroundStyle(Theme.inkSoft)
        }
    }
}
