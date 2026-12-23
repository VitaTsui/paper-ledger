import SwiftUI
import SwiftData

/// 当日合计装饰的样式，存在 PageItem.variant 里
enum TotalStyle: String, CaseIterable, Identifiable {
    case hand, receipt, tag
    var id: String { rawValue }
    var title: String {
        switch self {
        case .hand: return "手写"
        case .receipt: return "小票"
        case .tag: return "标签"
        }
    }
}

/// 合计的外观，只管画：给什么数字画什么（装饰面板里的预览用示例数字）
struct TotalFace: View {
    let expense: Int
    let income: Int
    let style: TotalStyle

    private let expenseColor = Theme.expense
    private let incomeColor = Theme.income

    private func amount(_ text: String, _ color: Color, size: CGFloat) -> some View {
        Text(text).font(Theme.handBold(size)).foregroundStyle(color)
    }

    var body: some View {
        content
            // 读屏、UI 测试里是一个元素，里面的金额不会和账目卡片上的金额混在一起
            .accessibilityRepresentation { Text(Self.spoken(expense: expense, income: income)) }
            .accessibilityIdentifier("dayTotal")
    }

    static func spoken(expense: Int, income: Int) -> String {
        "当日合计 支出\(Money.format(expense)) 收入\(Money.format(income))"
    }

    @ViewBuilder private var content: some View {
        switch style {
        case .hand: hand
        case .receipt: receipt
        case .tag: tag
        }
    }

    private var expenseText: String { Money.format(expense, sign: .expense) }
    private var incomeText: String { Money.format(income, sign: .income) }
    /// 都是 0 时也显示支出 ¥0，元素不会变成看不见、点不到的空壳
    private var showExpense: Bool { expense > 0 || income == 0 }

    private var hand: some View {
        VStack(alignment: .trailing, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("合计").font(Theme.hand(14)).foregroundStyle(Theme.inkSoft)
                if showExpense { amount(expense > 0 ? expenseText : Money.format(0), expenseColor, size: 17) }
                if income > 0 { amount(incomeText, incomeColor, size: 17) }
            }
            VStack(spacing: 2) {
                Rectangle().frame(height: 1)
                Rectangle().frame(height: 1)
            }
            .foregroundStyle(Theme.ink.opacity(0.45))
        }
        .fixedSize()
        .padding(4)
    }

    private var receipt: some View {
        VStack(spacing: 5) {
            Text("今日小结").font(Theme.handBold(13)).foregroundStyle(Theme.ink)
            DashLine()
            if showExpense { row("支出", expense > 0 ? expenseText : Money.format(0), expenseColor) }
            if income > 0 { row("收入", incomeText, incomeColor) }
            if expense > 0 && income > 0 {
                DashLine()
                row("结余", Money.format(income - expense), Theme.ink)
            }
        }
        .frame(width: 118)
        .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 14)
        .background(ReceiptShape().fill(Color.white).shadow(color: .black.opacity(0.12), radius: 2, y: 1))
    }

    private func row(_ title: String, _ value: String, _ color: Color) -> some View {
        HStack {
            Text(title).font(Theme.hand(13)).foregroundStyle(Theme.inkSoft)
            Spacer(minLength: 6)
            amount(value, color, size: 15)
        }
    }

    private var tag: some View {
        HStack(spacing: 0) {
            Text("合计").font(Theme.handBold(13)).foregroundStyle(.white)
                .padding(.horizontal, 9).frame(maxHeight: .infinity)
                .background(Theme.accent)
            HStack(spacing: 8) {
                if showExpense { amount(expense > 0 ? expenseText : Money.format(0), expenseColor, size: 16) }
                if income > 0 { amount(incomeText, incomeColor, size: 16) }
            }
            .padding(.horizontal, 10)
        }
        .frame(height: 32)
        .fixedSize()
        .background(Theme.paper)
        .clipShape(Capsule())
        .overlay(Capsule().stroke(Theme.accent, lineWidth: 1.5))
        .padding(2)
    }
}

/// 纸面上的合计：按日期自己查这一天的账，改账、删账都实时跟着变
struct DayTotalBadge: View {
    let style: TotalStyle
    @Query private var entries: [LedgerEntry]

    init(day: Date, style: TotalStyle) {
        self.style = style
        let start = day, end = day.adding(days: 1)
        _entries = Query(filter: #Predicate<LedgerEntry> { $0.date >= start && $0.date < end })
    }

    var body: some View {
        TotalFace(expense: Stats.total(entries, kind: .expense),
                  income: Stats.total(entries, kind: .income), style: style)
    }
}

/// 选中合计后点「编辑」：换样式
struct TotalStyleSheet: View {
    let item: PageItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("合计样式").font(Theme.handBold(17)).foregroundStyle(Theme.ink)
            HStack(alignment: .top, spacing: 12) {
                ForEach(TotalStyle.allCases) { s in
                    let isOn = s == (TotalStyle(rawValue: item.variant) ?? .hand)
                    Button {
                        item.variant = s.rawValue
                        dismiss()
                    } label: {
                        VStack(spacing: 6) {
                            DayTotalBadge(day: item.day, style: s)
                                .scaleEffect(0.75)
                                .frame(width: 104, height: 110)
                                .background(Theme.paper, in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12)
                                    .stroke(isOn ? Theme.accent : Theme.paperLine, lineWidth: isOn ? 2.5 : 1))
                            Text(s.title).font(Theme.hand(12)).foregroundStyle(Theme.ink)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("合计样式\(s.title)")
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .frame(maxWidth: .infinity)
            Spacer(minLength: 0)
        }
        .padding(20)
        .background(Theme.desk.ignoresSafeArea())
        .presentationDetents([.height(240)])
    }
}

private struct DashLine: View {
    var body: some View {
        Line().stroke(Theme.inkSoft.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            .frame(height: 1)
    }
    private struct Line: Shape {
        func path(in r: CGRect) -> Path { Path { $0.move(to: CGPoint(x: 0, y: r.midY)); $0.addLine(to: CGPoint(x: r.maxX, y: r.midY)) } }
    }
}

/// 下沿撕成锯齿的小票
struct ReceiptShape: Shape {
    func path(in r: CGRect) -> Path {
        let tooth: CGFloat = 8, depth: CGFloat = 4
        var p = Path()
        p.move(to: .zero)
        p.addLine(to: CGPoint(x: r.maxX, y: 0))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - depth))
        let n = max(Int(r.width / tooth), 1)
        let step = r.width / CGFloat(n)
        for i in 0..<n {
            let x = r.maxX - CGFloat(i) * step
            p.addLine(to: CGPoint(x: x - step / 2, y: r.maxY))
            p.addLine(to: CGPoint(x: x - step, y: r.maxY - depth))
        }
        p.closeSubpath()
        return p
    }
}
