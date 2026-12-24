import Foundation

/// 识别出来、还没保存的一笔账
struct Draft: Identifiable {
    var id = UUID()
    var amountCents: Int
    /// 识别出的币种；文字里没写就是本位币
    var currency: String = CurrencyBook.base
    var kind: EntryKind = .expense
    var date: Date?
    var note: String = ""
    var category: LedgerCategory?
    var included = true
}

/// 从剪贴板文字 / 图片 OCR 文字里提取金额、日期、备注
enum Extractor {
    // MARK: 正则

    private static func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }

    private static let num = #"\d{1,3}(?:,\d{3})+(?:\.\d{1,2})?|\d+(?:\.\d{1,2})?"#
    /// 两位小数的金额（列表里无货币符号时只认这种，避免把编号当金额）
    private static let num2 = #"\d{1,3}(?:,\d{3})+\.\d{2}|\d+\.\d{2}"#
    private static let kwWords = "实付款?|实际支付|支付金额|付款金额|应付|实收|合计|总计|总额|订单金额|消费金额|交易金额|金额"
    // 币种写法：写在数字前的符号 / 代码，写在数字后的中文名 / 代码。长的放前面，避免 HK$ 被当成 $
    private static let prefixTokens = #"HK\$|NT\$|US\$|NZ\$|MOP\$?|S\$|A\$|C\$|JP¥|[¥￥]|\$|€|£|₩|฿|₫|₱|₹|RM|Rp|人民币|RMB|CNY|USD|HKD|JPY|EUR|GBP|KRW|TWD|MOP|SGD|THB|MYR|AUD|CAD|NZD|CHF|VND|IDR|PHP|INR"#
    private static let suffixTokens = #"人民币|美元|美金|港币|港元|日元|日圆|円|欧元|英镑|韩元|新台币|台币|澳门元|澳门币|澳门幣|新加坡元|新币|泰铢|林吉特|澳元|澳币|加元|加币|新西兰元|瑞士法郎|越南盾|印尼盾|菲律宾比索|卢比|元|RMB|CNY|USD|HKD|JPY|EUR|GBP|KRW|TWD|MOP|SGD|THB|MYR|AUD|CAD|NZD|CHF|VND|IDR|PHP|INR"#
    /// 关键词后面跟着的金额：实付 ¥25.80 / 合计：25.8 元 / 合计 USD 12.00
    private static let keyword = re("(?:" + kwWords + #")[:：\s]*(?<pre>"# + prefixTokens + #")?\s*(?<amt>-?(?:"# + num + #"))\s*(?<suf>"# + suffixTokens + ")?")
    /// 关键词单独一行（金额在下一行）
    private static let keywordOnly = re("^(?:" + kwWords + #")\s*[:：]?\s*$"#)
    /// 「强」金额的几种写法，命名分组：sign 正负号、cur 币种、amt 金额
    private static let strongPatterns = [
        re(#"(?<sign>[-+－−]?)\s*(?<cur>"# + prefixTokens + #")\s*(?<amt>"# + num + ")"),  // ¥25.8 / 人民币10158.97 / HK$50
        re(#"(?<sign>[-+－−])\s*(?<amt>"# + num2 + #")(?![\d:])"#),                       // -32.50 / +12,000.00（账单列表）
        re(#"(?<amt>"# + num + #")\s*(?<cur>"# + suffixTokens + ")"),                       // 11.90人民币 / 100美元 / 1000円
    ]
    private static let bare = re(#"^\s*(?<cur>"# + prefixTokens + #")?\s*(?<amt>"# + num + #")\s*(?<suf>"# + suffixTokens + #")?\s*$"#)

    private static let fullDate = re(#"(20\d{2})\s*[-/.年]\s*(\d{1,2})\s*[-/.月]\s*(\d{1,2})\s*日?(?:\s*(\d{1,2})[:：](\d{2}))?"#)
    private static let monthDay = re(#"(\d{1,2})月(\d{1,2})日(?:\s*(\d{1,2})[:：](\d{2}))?"#)
    private static let dashMonthDayTime = re(#"(?<![\d-])(\d{1,2})-(\d{1,2})\s+(\d{1,2}):(\d{2})"#)
    private static let relative = re(#"(今天|昨天|前天)\s*(?:(\d{1,2})[:：](\d{2}))?"#)
    private static let time = re(#"\b\d{1,2}[:：]\d{2}(?::\d{2})?\b"#)

    private static let merchant = re(#"(?:商户|商家|收款方|店铺|商品|交易对方|对方)(?:名称|全称)?[:：\s]+(\S{1,20})"#)
    private static let bankName = re(#"^\s*【([^】]{2,12})】"#)

    /// 收支方向的关键词。一段文字里谁先出现听谁的（「入账工资」→ 收入，「微信支付…退款说明」→ 支出）
    private static let incomeWords = ["入账", "收入", "到账", "收款", "退款", "退回", "转入", "存入",
                                      "工资", "薪资", "奖金", "利息", "返现"]
    private static let expenseWords = ["消费", "支出", "支付", "付款", "扣款", "扣费", "转出", "取现", "取款",
                                       "还款", "缴费", "购买"]
    /// 短信备注里用的「用途」词，按优先级
    private static let purposeWords = ["工资", "奖金", "报销", "退款", "利息", "红包", "转账", "还款", "取现", "消费", "支出", "入账"]

    // MARK: 入口

    /// 剪贴板：一段文字
    static func drafts(fromText text: String, now: Date = .now) -> [Draft] {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if lines.count == 1, let m = bare.firstMatch(in: lines[0], range: ns(lines[0])),
           let raw = named(lines[0], m, "amt"), let cents = cents(raw) {
            let token = named(lines[0], m, "cur") ?? named(lines[0], m, "suf")
            // 纯数字：带币种、带小数，或者不超过 4 位整数（排除 6 位验证码这类）
            if token != nil || raw.contains(".") || raw.replacingOccurrences(of: ",", with: "").count <= 4 {
                return [Draft(amountCents: cents, currency: currencyCode(token, context: text))]
            }
            return []
        }
        return drafts(fromLines: lines, now: now)
    }

    /// 图片 OCR：已按从上到下、同一行从左到右排好的文字行
    static func drafts(fromLines lines: [String], now: Date = .now) -> [Draft] {
        let all = lines.joined(separator: "\n")
        let docDate = firstDate(in: all, now: now)
        let docKind = direction(in: all) ?? .expense
        let shop = smsNote(all) ?? merchant.firstMatch(in: all, range: ns(all)).flatMap { group(all, $0, 1) } ?? ""

        // 1) 小票 / 支付结果页：有「实付 / 合计」之类的关键词 → 只取一笔
        for (i, line) in lines.enumerated() {
            if let m = keyword.firstMatch(in: line, range: ns(line)), let c = cents(named(line, m, "amt")), c != 0 {
                let token = named(line, m, "pre") ?? named(line, m, "suf")
                return [Draft(amountCents: abs(c), currency: currencyCode(token, context: all),
                              kind: docKind, date: docDate, note: shop)]
            }
            // 关键词单独一行、金额在下一行
            if keywordOnly.firstMatch(in: line, range: ns(line)) != nil, i + 1 < lines.count,
               let a = strongAmount(in: lines[i + 1]) {
                return [Draft(amountCents: a.cents, currency: currencyCode(a.token, context: all),
                              kind: docKind, date: docDate, note: shop)]
            }
        }

        // 2) 账单列表截图：每行一笔（带 ¥ / 正负号 / 元 的金额）
        var drafts: [Draft] = []
        var lastDate: Date? = nil
        for (i, line) in lines.enumerated() {
            if let d = firstDate(in: line, now: now) { lastDate = d }
            guard let a = strongAmount(in: line) else { continue }
            let (c, sign) = (a.cents, a.sign)
            var date = firstDate(in: line, now: now)
            if date == nil, i + 1 < lines.count, strongAmount(in: lines[i + 1]) == nil {
                date = firstDate(in: lines[i + 1], now: now) // 微信/支付宝账单：日期在金额下一行
            }
            var note = smsNote(line) ?? cleanNote(line)
            if note.isEmpty { note = shop }
            if note.isEmpty, i > 0, strongAmount(in: lines[i - 1]) == nil { note = cleanNote(lines[i - 1]) }
            // 正负号最可靠；没有符号就看这一行的关键词，再看整段文字
            let kind: EntryKind = sign == "+" ? .income : sign == "-" ? .expense : (direction(in: line) ?? docKind)
            drafts.append(Draft(amountCents: c, currency: currencyCode(a.token, context: all), kind: kind,
                                date: date ?? lastDate ?? docDate, note: note))
        }
        return drafts
    }

    // MARK: 金额

    /// 一行里最靠前的「强」金额：金额（分）、正负号、币种写法
    private static func strongAmount(in line: String) -> (cents: Int, sign: String, token: String?)? {
        let masked = maskDates(line)
        let best = strongPatterns
            .compactMap { $0.firstMatch(in: masked, range: ns(masked)) }
            .min { $0.range.location < $1.range.location }
        guard let m = best, let c = cents(named(masked, m, "amt")), c > 0 else { return nil }
        return (c, normalizeSign(named(masked, m, "sign")), named(masked, m, "cur"))
    }

    /// 币种写法 → 币种代码。没写币种就是本位币；「¥」默认人民币，文字里提到日元才算日元
    static func currencyCode(_ token: String?, context: String) -> String {
        guard let t = token?.trimmingCharacters(in: .whitespaces), !t.isEmpty else { return CurrencyBook.base }
        let table: [String: String] = [
            "人民币": "CNY", "RMB": "CNY", "元": "CNY", "$": "USD", "US$": "USD", "美元": "USD", "美金": "USD",
            "HK$": "HKD", "港币": "HKD", "港元": "HKD", "JP¥": "JPY", "日元": "JPY", "日圆": "JPY", "円": "JPY",
            "€": "EUR", "欧元": "EUR", "£": "GBP", "英镑": "GBP", "₩": "KRW", "韩元": "KRW",
            "NT$": "TWD", "新台币": "TWD", "台币": "TWD", "MOP": "MOP", "MOP$": "MOP", "澳门元": "MOP", "澳门币": "MOP", "澳门幣": "MOP",
            "S$": "SGD", "新加坡元": "SGD", "新币": "SGD", "฿": "THB", "泰铢": "THB", "RM": "MYR", "林吉特": "MYR",
            "A$": "AUD", "澳元": "AUD", "澳币": "AUD", "C$": "CAD", "加元": "CAD", "加币": "CAD",
            "NZ$": "NZD", "新西兰元": "NZD", "瑞士法郎": "CHF", "₫": "VND", "越南盾": "VND",
            "Rp": "IDR", "印尼盾": "IDR", "₱": "PHP", "菲律宾比索": "PHP", "₹": "INR", "卢比": "INR",
        ]
        if t == "¥" || t == "￥" {
            return ["日元", "円", "JPY", "日本"].contains(where: { context.contains($0) }) ? "JPY" : "CNY"
        }
        if let code = table[t] { return code }
        if CurrencyBook.all.contains(where: { $0.code == t }) { return t }
        return CurrencyBook.base
    }

    /// 收入还是支出：最先出现的关键词决定。「收款方」是付款页面里的商户字段，不算收入
    static func direction(in text: String) -> EntryKind? {
        let t = text.replacingOccurrences(of: "收款方", with: "")
        func first(_ words: [String]) -> String.Index? {
            words.compactMap { t.range(of: $0)?.lowerBound }.min()
        }
        switch (first(incomeWords), first(expenseWords)) {
        case let (i?, e?): return i < e ? .income : .expense
        case (_?, nil): return .income
        case (nil, _?): return .expense
        default: return nil
        }
    }

    /// 银行短信的备注：「招商银行 工资」「招商银行 信用卡消费」；不是【银行】开头的短信返回 nil
    private static func smsNote(_ text: String) -> String? {
        guard let m = bankName.firstMatch(in: text, range: ns(text)), let bank = group(text, m, 1) else { return nil }
        guard var purpose = purposeWords.first(where: { text.contains($0) }) else { return bank }
        if purpose == "消费", text.contains("信用卡") { purpose = "信用卡消费" }
        return bank + " " + purpose
    }

    private static func normalizeSign(_ s: String?) -> String {
        guard let s, !s.isEmpty else { return "" }
        return s == "+" ? "+" : "-"
    }

    private static func cents(_ s: String?) -> Int? {
        guard let s else { return nil }
        return Money.parse(s.replacingOccurrences(of: ",", with: ""))
    }

    /// 日期和时间里的数字不能被当成金额
    private static func maskDates(_ s: String) -> String {
        var out = s
        for r in [fullDate, monthDay, dashMonthDayTime, time] {
            out = r.stringByReplacingMatches(in: out, range: ns(out), withTemplate: "#")
        }
        return out
    }

    private static func cleanNote(_ line: String) -> String {
        var s = maskDates(line)
        for r in strongPatterns { s = r.stringByReplacingMatches(in: s, range: ns(s), withTemplate: "") }
        s = s.replacingOccurrences(of: "#", with: "")
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: " :：-—|·,，").union(.whitespaces))
        return String(s.prefix(20))
    }

    // MARK: 日期

    static func firstDate(in text: String, now: Date = .now) -> Date? {
        let cal = Calendar.current
        func make(_ y: Int, _ mo: Int, _ d: Int, _ h: Int?, _ mi: Int?) -> Date? {
            guard (1...12).contains(mo), (1...31).contains(d) else { return nil }
            return cal.date(from: DateComponents(year: y, month: mo, day: d, hour: h ?? 12, minute: mi ?? 0))
        }
        func int(_ m: NSTextCheckingResult, _ i: Int) -> Int? { group(text, m, i).flatMap { Int($0) } }
        let year = cal.component(.year, from: now)
        /// 没写年份：默认今年，算出来在未来就是去年
        func guessYear(_ mo: Int, _ d: Int, _ h: Int?, _ mi: Int?) -> Date? {
            guard let date = make(year, mo, d, h, mi) else { return nil }
            return date > now.adding(days: 1) ? make(year - 1, mo, d, h, mi) : date
        }

        if let m = fullDate.firstMatch(in: text, range: ns(text)),
           let y = int(m, 1), let mo = int(m, 2), let d = int(m, 3) {
            return make(y, mo, d, int(m, 4), int(m, 5))
        }
        if let m = monthDay.firstMatch(in: text, range: ns(text)), let mo = int(m, 1), let d = int(m, 2) {
            return guessYear(mo, d, int(m, 3), int(m, 4))
        }
        if let m = dashMonthDayTime.firstMatch(in: text, range: ns(text)), let mo = int(m, 1), let d = int(m, 2) {
            return guessYear(mo, d, int(m, 3), int(m, 4))
        }
        if let m = relative.firstMatch(in: text, range: ns(text)), let word = group(text, m, 1) {
            let offset = word == "今天" ? 0 : (word == "昨天" ? -1 : -2)
            let day = now.startOfDay.adding(days: offset)
            let c = cal.dateComponents([.year, .month, .day], from: day)
            return make(c.year!, c.month!, c.day!, int(m, 2), int(m, 3))
        }
        return nil
    }

    // MARK: 分类猜测

    private static let categoryHints: [(String, [String])] = [
        // AI、订阅放最前：「腾讯视频会员」「ChatGPT Plus」不该被归到娱乐
        ("AI", ["ChatGPT", "OpenAI", "Claude", "Anthropic", "Gemini", "Cursor", "Copilot", "Midjourney", "DeepSeek",
                "Kimi", "月之暗面", "豆包", "通义", "文心", "智谱", "Perplexity", "Poe", "Grok", "AI"]),
        ("订阅", ["会员", "VIP", "大会员", "爱奇艺", "腾讯视频", "优酷", "芒果TV", "哔哩哔哩", "网易云", "QQ音乐", "酷狗",
                 "Netflix", "Spotify", "YouTube", "iCloud", "Apple Music", "Apple One", "京东PLUS", "88VIP",
                 "续费", "订阅", "包月", "包年", "App Store"]),
        // 聚会、随礼放在餐饮前：「同学聚餐」「喜酒」不该被「餐」「酒」先抢走
        ("随礼", ["随礼", "份子", "礼金", "喜酒", "婚礼", "满月酒", "白事", "奠仪"]),
        ("聚会", ["聚会", "聚餐", "团建", "派对", "生日会", "同学会", "AA"]),
        ("饮品", ["奶茶", "咖啡", "瑞幸", "星巴克", "喜茶", "蜜雪", "茶百道", "古茗", "霸王茶姬", "Manner", "库迪"]),
        ("餐饮", ["美团外卖", "饿了么", "外卖", "餐", "饭", "面", "麦当劳", "肯德基", "火锅", "烧烤", "食堂", "便当", "早餐", "午餐", "晚餐"]),
        ("停车", ["停车", "车位"]),
        ("交通", ["滴滴", "地铁", "公交", "打车", "高德", "加油", "铁路", "12306", "航空", "机票", "出行", "单车"]),
        ("购物", ["淘宝", "天猫", "京东", "拼多多", "抖音商城", "唯品会", "闲鱼", "得物"]),
        ("日用", ["超市", "便利店", "盒马", "全家", "罗森", "7-Eleven", "物美", "永辉", "朴朴", "叮咚"]),
        ("住房", ["房租", "物业", "水费", "电费", "燃气", "宽带"]),
        ("生活", ["理发", "美发", "洗衣", "干洗", "快递", "维修", "家政", "保洁", "话费"]),
        ("娱乐", ["电影", "猫眼", "KTV", "游戏", "Steam", "视频", "音乐"]),
        ("医疗", ["药", "医院", "诊所", "体检"]),
        ("学习", ["书", "课程", "学费", "培训"]),
        ("宠物", ["宠物", "猫粮", "狗粮"]),
        ("工资", ["工资", "薪资"]),
        ("红包", ["红包"]),
        ("理财", ["理财", "利息", "收益", "基金"]),
    ]

    static func guessCategory(note: String, kind: EntryKind, in categories: [LedgerCategory]) -> LedgerCategory? {
        let candidates = categories.filter { $0.kind == kind }
        for (name, words) in categoryHints where words.contains(where: { note.localizedCaseInsensitiveContains($0) }) {
            if let c = candidates.first(where: { $0.name == name }) { return c }
        }
        // 猜不出来就归「其他」，而不是排在第一个的「餐饮」
        return candidates.first(where: { $0.name == "其他" }) ?? candidates.first
    }

    // MARK: 工具

    private static func ns(_ s: String) -> NSRange { NSRange(s.startIndex..., in: s) }

    private static func named(_ s: String, _ m: NSTextCheckingResult, _ name: String) -> String? {
        let r = m.range(withName: name)
        guard r.location != NSNotFound, r.length > 0, let range = Range(r, in: s) else { return nil }
        return String(s[range])
    }

    private static func group(_ s: String, _ m: NSTextCheckingResult, _ i: Int) -> String? {
        guard i < m.numberOfRanges, let r = Range(m.range(at: i), in: s) else { return nil }
        return String(s[r])
    }
}
