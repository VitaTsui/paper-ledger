import SwiftUI
import SwiftData

/// 固定收支列表
struct RecurringListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \RecurringRule.createdAt) private var rules: [RecurringRule]
    @State private var editing: RecurringRule?
    @State private var creating = false
    @State private var openRow: AnyHashable?
    @State private var pendingDelete: RecurringRule?
    /// 外币 → 1 单位折合多少本位币。打开页面时现查；查不到用最近一次缓存
    @State private var rates: [String: Double] = [:]

    private var foreignCodes: [String] {
        Array(Set(rules.map(\.currencyCode).filter { $0 != CurrencyBook.base })).sorted()
    }

    var body: some View {
        let out = Recurrence.monthlyTotal(rules, kind: .expense, rates: rates)
        let inc = Recurrence.monthlyTotal(rules, kind: .income, rates: rates)
        let monthlyOut = out.cents, monthlyIn = inc.cents
        let missing = out.missing.union(inc.missing).sorted()

        List {
            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("每月固定支出约").font(Theme.hand(13)).foregroundStyle(Theme.inkSoft)
                        Text(Money.format(monthlyOut)).font(Theme.handBold(20)).foregroundStyle(Theme.expense)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("每月固定收入约").font(Theme.hand(13)).foregroundStyle(Theme.inkSoft)
                        Text(Money.format(monthlyIn)).font(Theme.handBold(20)).foregroundStyle(Theme.income)
                    }
                }
                .listRowBackground(Theme.paper)
                if !foreignCodes.isEmpty {
                    Text(missing.isEmpty
                         ? "外币按当前汇率折算成\(CurrencyBook.info(CurrencyBook.base).name)"
                         : "\(missing.map { CurrencyBook.info($0).name }.joined(separator: "、"))暂时查不到汇率，没有计入；联网后再打开这页会自动补上")
                        .font(Theme.hand(12)).foregroundStyle(missing.isEmpty ? Theme.inkSoft : Theme.expense)
                        .listRowBackground(Theme.paper)
                }
            }

            Section {
                if rules.isEmpty {
                    Text("还没有固定收支。房租、话费、会员订阅、工资都可以加进来，到日子自动记一笔。")
                        .font(Theme.hand(14)).foregroundStyle(Theme.inkSoft)
                        .listRowBackground(Theme.paper)
                }
                ForEach(rules) { rule in
                    SwipeDeleteRow(id: rule.persistentModelID, openID: $openRow, onDelete: { pendingDelete = rule }) {
                        Button { editing = rule } label: { row(rule) }
                    }
                }
            } footer: {
                Text("到期时自动记账，补记离开期间错过的。删除规则不会删掉已经记下的账。")
                    .font(Theme.hand(12))
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.desk.ignoresSafeArea())
        .task(id: foreignCodes) { await loadRates() }
        .navigationTitle("固定收支")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { creating = true } label: { DoodleIcon(.plus, size: 20) }
                    .accessibilityLabel("新建")
            }
        }
        .paperConfirm(Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                      title: "删除固定收支「\(pendingDelete?.name ?? "")」？",
                      message: "以后不再自动记账；已经记下的账会保留。") {
            if let r = pendingDelete { context.delete(r) }
            pendingDelete = nil
            openRow = nil
        }
        .sheet(item: $editing) { RecurringEditSheet(rule: $0) }
        .sheet(isPresented: $creating) { RecurringEditSheet(rule: nil) }
    }

    private func loadRates() async {
        let base = CurrencyBook.base
        var out: [String: Double] = [:]
        for code in foreignCodes {
            if let r = try? await FX.rate(from: code, to: base, on: .now) { out[code] = r }
            else if let cached = FX.cached(from: code, to: base) { out[code] = cached }
        }
        rates = out
    }

    private func row(_ rule: RecurringRule) -> some View {
        HStack(spacing: 12) {
            CategoryIcon(rule.category, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(rule.name.isEmpty ? (rule.category?.name ?? "固定收支") : rule.name).font(Theme.hand(16))
                Group {
                    if !rule.enabled {
                        Text(Recurrence.describe(rule) + " · 已暂停")
                    } else if let next = Recurrence.next(rule) {
                        Text(Recurrence.describe(rule) + " · 下次 " + Fmt.string(next, "M月d日"))
                    } else {
                        Text(Recurrence.describe(rule) + " · 已结束")
                    }
                }
                .font(Theme.hand(12)).foregroundStyle(Theme.inkSoft)
            }
            Spacer()
            Text(Money.format(rule.amountCents, sign: rule.kind, currency: rule.currencyCode))
                .font(Theme.handBold(16))
                .foregroundStyle(Theme.color(for: rule.kind))
        }
        .foregroundStyle(Theme.ink)
        .opacity(rule.enabled ? 1 : 0.5)
    }
}

struct RecurringEditSheet: View {
    let rule: RecurringRule?
    /// 从一笔已记的账创建：这笔账就是第一期，不会再重复记一次
    let template: LedgerEntry?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \LedgerCategory.sortOrder) private var categories: [LedgerCategory]

    @State private var name: String
    @State private var amountText: String
    @State private var kind: EntryKind
    @State private var category: LedgerCategory?
    @State private var unit: RepeatUnit
    @State private var interval: Int
    @State private var startDate: Date
    @State private var hasEnd: Bool
    @State private var endDate: Date
    @State private var enabled: Bool
    @State private var currency: String

    init(rule: RecurringRule?, template: LedgerEntry? = nil) {
        self.rule = rule
        self.template = template
        let templateName = template.map { $0.note.isEmpty ? ($0.category?.name ?? "") : $0.note }
        _name = State(initialValue: rule?.name ?? templateName ?? "")
        _amountText = State(initialValue: rule.map { Money.plain($0.amountCents) }
                            ?? template.map { Money.plain($0.amountCents) } ?? "")
        _kind = State(initialValue: rule?.kind ?? template?.kind ?? .expense)
        _category = State(initialValue: rule?.category ?? template?.category)
        _currency = State(initialValue: rule?.currencyCode ?? template?.currencyCode ?? CurrencyBook.base)
        _unit = State(initialValue: rule?.unit ?? .month)
        _interval = State(initialValue: rule?.interval ?? 1)
        // 新建默认：今天上午 9 点开始
        let defaultStart = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: .now) ?? .now
        _startDate = State(initialValue: rule?.startDate ?? template?.date ?? defaultStart)
        _hasEnd = State(initialValue: rule?.endDate != nil)
        _endDate = State(initialValue: rule?.endDate ?? Date.now.adding(months: 12))
        _enabled = State(initialValue: rule?.enabled ?? true)
    }

    private var amountCents: Int { Money.parse(amountText) ?? 0 }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("名称，比如：房租、视频会员", text: $name)
                    HStack {
                        CurrencyButton(code: $currency, font: Theme.handBold(20))
                        TextField("金额", text: $amountText)
                            .keyboardType(.decimalPad)
                            .font(Theme.handBold(22))
                    }
                    .foregroundStyle(Theme.color(for: kind))
                }
                Section("分类") {
                    KindSwitch(kind: $kind)
                    CategoryPicker(categories: categories.filter { $0.kind == kind }, selection: $category)
                        .padding(.vertical, 4)
                }
                Section {
                    // 单位一行、间隔一行：挤在同一行时分段控件被压得很窄
                    PaperSegmented(selection: $unit, title: \.title)
                    HStack {
                        Text("每")
                        Text("\(interval)").font(Theme.handBold(18)).monospacedDigit()
                            .frame(minWidth: 24)
                        Text(unit.title)
                        Spacer()
                        Stepper("间隔", value: $interval, in: 1...99).labelsHidden()
                    }
                    CalendarDateField(title: "第一次", date: $startDate)
                    Toggle("设置结束日期", isOn: $hasEnd)
                    if hasEnd {
                        CalendarDateField(title: "结束于", date: $endDate)
                    }
                } header: {
                    Text("周期")
                } footer: {
                    Text(previewText).font(Theme.hand(12))
                }
                if rule != nil {
                    Section { Toggle("启用", isOn: $enabled) }
                }
            }
            .font(Theme.hand(16))
            .environment(\.locale, Locale(identifier: "zh_CN"))
            .scrollContentBackground(.hidden)
            .background(Theme.paper.ignoresSafeArea())
            .navigationTitle(rule == nil ? "新建固定收支" : "编辑固定收支")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save).disabled(amountCents <= 0 || category == nil)
                }
            }
            .onAppear { if category == nil { category = categories.first { $0.kind == kind } } }
            .onChange(of: kind) { _, k in if category?.kind != k { category = categories.first { $0.kind == k } } }
        }
        .tint(Theme.accent)
    }

    private var previewText: String {
        let probe = RecurringRule(name: "", amountCents: 1, kind: kind, category: nil, unit: unit,
                                  interval: interval, startDate: startDate, endDate: hasEnd ? endDate : nil)
        var text = Recurrence.describe(probe)
        let past = (0..<400).compactMap { Recurrence.occurrence(probe, $0) }
            .filter { $0 <= .now && (!hasEnd || $0 <= endDate.startOfDay.adding(days: 1)) }.count
        if template != nil {
            text += "。这笔账算第一期"
            if past > 1 { text += "，保存后会补记之后已经过去的 \(past - 1) 笔" }
        } else if rule == nil, past > 0 {
            text += "。开始日期在过去，保存后会补记已经过去的 \(past) 笔"
        }
        return text
    }

    private func save() {
        let end = hasEnd ? endDate : nil
        if let rule {
            rule.name = name.trimmingCharacters(in: .whitespaces)
            rule.amountCents = amountCents
            rule.kind = kind
            rule.category = category
            rule.unit = unit
            rule.interval = interval
            rule.startDate = startDate
            rule.endDate = end
            rule.enabled = enabled
            rule.currencyCode = currency
        } else {
            let new = RecurringRule(name: name.trimmingCharacters(in: .whitespaces), amountCents: amountCents,
                                    kind: kind, category: category, unit: unit, interval: interval,
                                    startDate: startDate, endDate: end)
            new.currencyCode = currency
            if let template {
                // 模板这笔就是第一期：标记为已生成，并把它归到这条规则下
                new.lastGeneratedAt = startDate
                template.recurringRuleID = new.uid
            }
            context.insert(new)
        }
        Recurrence.generateDue(in: context)
        Task { @MainActor in _ = await FX.resolvePending(in: context) }
        dismiss()
    }
}
