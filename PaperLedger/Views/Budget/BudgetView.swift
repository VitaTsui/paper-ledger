import SwiftUI
import SwiftData

struct BudgetView: View {
    @AppStorage(Period.startDayKey) private var startDay = 1
    @State private var period = Period.containing(.now)
    @State private var pickingStartDay = false
    @AppStorage(ImportCenter.clipboardEnabledKey) private var clipboardDetect = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    BudgetPeriodContent(period: period).id(period)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            DoodleIcon(.calendar, size: 20)
                            Text("账期起始日").font(Theme.handBold(16))
                            Spacer()
                            Button { pickingStartDay = true } label: {
                                HStack(spacing: 4) {
                                    Text("每月 \(startDay) 日").font(Theme.hand(16))
                                    DoodleIcon(.chevronRight, size: 12)
                                }
                                .foregroundStyle(Theme.accent)
                            }
                            .accessibilityLabel("账期起始日，每月 \(startDay) 日")
                        }
                        Text(startDay == 1
                             ? "统计和预算按自然月计算。信用卡记账可以改成账单日，比如 17 日"
                             : "统计和预算按「\(StartDaySheet.describe(startDay))」计算")
                            .font(Theme.hand(12)).foregroundStyle(Theme.inkSoft)
                    }
                    .foregroundStyle(Theme.ink)
                    .paperCard()
                    .sheet(isPresented: $pickingStartDay) {
                        StartDaySheet(current: startDay) { startDay = $0 }
                    }

                    BaseCurrencyCard()

                    NavigationLink { RecurringListView() } label: {
                        HStack {
                            DoodleIcon(.repeatCycle, size: 20)
                            Text("固定收支").font(Theme.handBold(16))
                            Spacer()
                            DoodleIcon(.chevronRight, size: 14).foregroundStyle(Theme.inkSoft)
                        }
                        .foregroundStyle(Theme.ink)
                        .paperCard()
                    }

                    Toggle(isOn: $clipboardDetect) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("自动识别剪贴板金额").font(Theme.handBold(16))
                            Text("复制了带金额的文字，打开 App 直接进入记一笔。iOS 每次会问「允许粘贴」，在 设置 → 纸上账本 → 从其他 App 粘贴 选「允许」就不再问").font(Theme.hand(12)).foregroundStyle(Theme.inkSoft)
                        }
                    }
                    .tint(Theme.accent)
                    .foregroundStyle(Theme.ink)
                    .paperCard()

                    NavigationLink { CategoryManagerView() } label: {
                        HStack {
                            DoodleIcon(.grid, size: 20)
                            Text("分类管理").font(Theme.handBold(16))
                            Spacer()
                            DoodleIcon(.chevronRight, size: 14).foregroundStyle(Theme.inkSoft)
                        }
                        .foregroundStyle(Theme.ink)
                        .paperCard()
                    }
                }
                .padding()
            }
            .pinnedPeriodHeader($period)
            .background(Theme.desk.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .onChange(of: startDay) { _, _ in period = Period.containing(.now) }
        }
    }
}

struct BudgetPeriodContent: View {
    let period: Period
    @Environment(\.modelContext) private var context
    @Query private var spentEntries: [LedgerEntry]
    @Query(sort: \MonthBudget.monthKey, order: .reverse) private var budgets: [MonthBudget]
    @State private var editing = false

    init(period: Period) {
        self.period = period
        let start = period.start
        let end = period.end
        let expense = EntryKind.expense.rawValue
        _spentEntries = Query(filter: #Predicate<LedgerEntry> {
            $0.date >= start && $0.date < end && $0.kindRaw == expense
        })
    }

    var body: some View {
        let spent = spentEntries.reduce(0) { $0 + $1.baseCents }
        let budget = BudgetCalc.budget(for: period.key, in: budgets)
        let ownSetting = budgets.first { $0.monthKey == period.key }

        VStack(spacing: 16) {
            if let budget {
                let remain = budget - spent
                let ratio = Double(spent) / Double(budget)
                let color = ratio >= 1 ? Theme.expense : (ratio >= 0.8 ? Color(hex: "#E0A030") : Theme.income)

                VStack(spacing: 18) {
                    ZStack {
                        Circle().stroke(Theme.paperLine, lineWidth: 16)
                        Circle()
                            .trim(from: 0, to: min(ratio, 1))
                            .stroke(color, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        VStack(spacing: 4) {
                            Text(remain >= 0 ? "还能花" : "超支").font(Theme.hand(15)).foregroundStyle(Theme.inkSoft)
                            Text(Money.format(abs(remain))).font(Theme.handBold(28)).foregroundStyle(color)
                            Text(String(format: "已用 %.0f%%", ratio * 100)).font(Theme.hand(13)).foregroundStyle(Theme.inkSoft)
                        }
                    }
                    .frame(width: 190, height: 190)
                    .animation(.easeOut, value: ratio)

                    HStack {
                        stat("预算", Money.format(budget))
                        stat("已花", Money.format(spent))
                        if let days = period.daysLeft() {
                            stat("日均可花", remain > 0 ? Money.format(remain / days) : "¥0")
                        }
                    }

                    if ratio >= 1 {
                        tip("smiley-x-eyes", "\(period.noun)预算已经花完了，接下来省着点～", Theme.expense)
                    } else if ratio >= 0.8 {
                        tip("warning", "已经用掉八成预算了", Color(hex: "#C08020"))
                    }
                }
                .frame(maxWidth: .infinity)
                .paperCard()
            } else {
                VStack(spacing: 10) {
                    CategoryIcon(icon: "piggy-bank", colorHex: "#F0A6CA", size: 72)
                    Text("还没有设置预算").font(Theme.handBold(18))
                    Text("\(period.noun)已花 \(Money.format(spent))").font(Theme.hand(15)).foregroundStyle(Theme.inkSoft)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
                .paperCard()
            }

            Button { editing = true } label: {
                Text(budget == nil ? "设置预算" : "修改预算")
                    .font(Theme.handBold(17))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14))
            }

            if ownSetting == nil, budget != nil {
                Text("\(period.noun)沿用之前设置的预算")
                    .font(Theme.hand(13))
                    .foregroundStyle(Theme.inkSoft)
            }
        }
        .foregroundStyle(Theme.ink)
        .sheet(isPresented: $editing) {
            BudgetEditSheet(period: period, current: budget) { cents in
                if let own = ownSetting {
                    own.amountCents = cents
                } else {
                    context.insert(MonthBudget(monthKey: period.key, amountCents: cents))
                }
            }
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(title).font(Theme.hand(13)).foregroundStyle(Theme.inkSoft)
            Text(value).font(Theme.handBold(16)).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
    }

    private func tip(_ icon: String, _ text: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            PhosphorImage(icon, size: 18)
            Text(text)
        }
            .font(Theme.hand(14))
            .foregroundStyle(color)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct BudgetEditSheet: View {
    let period: Period
    let onSave: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @FocusState private var focused: Bool

    init(period: Period, current: Int?, onSave: @escaping (Int) -> Void) {
        self.period = period
        self.onSave = onSave
        _text = State(initialValue: current.map(Money.plain) ?? "")
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("\(period.title)的预算").font(Theme.hand(15)).foregroundStyle(Theme.inkSoft)
                    HStack(alignment: .firstTextBaseline) {
                        Spacer()
                        Text(CurrencyBook.symbol(CurrencyBook.base)).font(Theme.handBold(24))
                        TextField("0", text: $text)
                            .keyboardType(.decimalPad)
                            .focused($focused)
                            .font(Theme.handBold(42))
                            .multilineTextAlignment(.trailing)
                            .fixedSize()
                            .onChange(of: text) { _, v in
                                let clean = Money.sanitizeInput(v)
                                if clean != v { text = clean }
                            }
                            .amountFieldStyle(focused: focused)
                            .accessibilityIdentifier("amountField")
                    }
                    .foregroundStyle(Theme.accent)
                    Text("之后没单独设置的账期会沿用这个金额；设为 0 表示从这一期起不设预算。")
                        .font(Theme.hand(13))
                        .foregroundStyle(Theme.inkSoft)
                }
                .padding()
                Spacer()
            }
            .background(Theme.paper.ignoresSafeArea())
            .navigationTitle("预算")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save).disabled(Money.parse(text) == nil)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if focused { KeyboardDoneBar(title: "完成", enabled: Money.parse(text) != nil, action: save) }
            }
            .onAppear { focused = true }
        }
        .tint(Theme.accent)
        .presentationDetents([.large])
    }
}

extension BudgetEditSheet {
    func save() {
        onSave(Money.parse(text) ?? 0)
        dismiss()
    }
}

/// 本位币：统计和预算都折算成这个币种
struct BaseCurrencyCard: View {
    @Environment(\.modelContext) private var context
    @AppStorage(CurrencyBook.baseKey) private var base = "CNY"
    @State private var working = false
    @State private var error: String?
    @State private var picking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("本位币").font(Theme.handBold(16))
                Spacer()
                if working { ProgressView().tint(Theme.accent) }
                Button { picking = true } label: {
                    Text("\(CurrencyBook.info(base).name) \(base)").font(Theme.hand(16)).foregroundStyle(Theme.accent)
                }
                .disabled(working)
            }
            Text(error ?? "记外币时会按记账当天的汇率折算成本位币，统计和预算都按本位币算。切换本位币会重新折算所有账，需要联网")
                .font(Theme.hand(12))
                .foregroundStyle(error == nil ? Theme.inkSoft : Theme.expense)
        }
        .foregroundStyle(Theme.ink)
        .paperCard()
        .sheet(isPresented: $picking) {
            CurrencyPickerSheet(selection: base, onlineOnly: true) { change(to: $0) }
        }
    }

    private func change(to code: String) {
        guard code != base else { return }
        working = true
        error = nil
        Task { @MainActor in
            do {
                try await FX.changeBase(to: code, in: context)
                base = code
            } catch {
                self.error = "没能切换：需要联网查汇率。现在仍是 \(CurrencyBook.info(base).name)"
            }
            working = false
        }
    }
}
