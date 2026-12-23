import SwiftUI
import SwiftData

/// 一次识别出多笔时的确认页：勾选要保存的，可「批量设置」统一改，也可「挨个设置」逐笔确认
struct DraftReviewView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \LedgerCategory.sortOrder) private var categories: [LedgerCategory]

    @State private var drafts: [Draft]
    @State private var showBatch = false
    @State private var stepStart: StepStart?

    struct StepStart: Identifiable { let id = UUID(); let index: Int }

    init(batch: DraftBatch) {
        _drafts = State(initialValue: batch.drafts)
    }

    private var includedCount: Int { drafts.filter { $0.included && $0.amountCents > 0 }.count }
    private var allOn: Bool { drafts.allSatisfy(\.included) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Array(drafts.enumerated()), id: \.element.id) { i, d in
                        row(d, index: i)
                            .listRowBackground(Theme.paper)
                    }
                } header: {
                    Text("识别到 \(drafts.count) 笔，勾选的会被保存；点一行可单独修改")
                        .font(Theme.hand(13))
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.desk.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) { bottomBar }
            .navigationTitle("确认导入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button(allOn ? "全不选" : "全选") {
                        let target = !allOn
                        for i in drafts.indices { drafts[i].included = target }
                    }
                }
            }
            .sheet(isPresented: $showBatch) {
                BatchSetSheet(count: drafts.filter(\.included).count) { change in
                    for i in drafts.indices where drafts[i].included { change.apply(to: &drafts[i]) }
                }
            }
            .sheet(item: $stepStart) { start in
                DraftStepView(drafts: $drafts, index: start.index)
            }
            .onAppear(perform: guessCategories)
        }
        .tint(Theme.accent)
        .interactiveDismissDisabled()
    }

    private func row(_ d: Draft, index: Int) -> some View {
        HStack(spacing: 12) {
            Button { drafts[index].included.toggle() } label: {
                ZStack {
                    Circle().stroke(Theme.inkSoft, lineWidth: 1.5).frame(width: 24, height: 24)
                    if d.included { DoodleIcon(.check, size: 18, weight: 2.6).foregroundStyle(Theme.accent) }
                }
            }
            .buttonStyle(.plain)

            Button { stepStart = StepStart(index: index) } label: {
                HStack(spacing: 10) {
                    CategoryIcon(d.category, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(d.note.isEmpty ? (d.category?.name ?? "未分类") : d.note)
                            .font(Theme.hand(15)).lineLimit(1)
                        Text(d.date.map { Fmt.string($0, "yyyy年M月d日") } ?? "日期未识别 · 保存为今天")
                            .font(Theme.hand(12)).foregroundStyle(Theme.inkSoft)
                    }
                    Spacer()
                    Text(Money.format(d.amountCents, sign: d.kind, currency: d.currency))
                        .font(Theme.handBold(16))
                        .foregroundStyle(Theme.color(for: d.kind))
                }
                .foregroundStyle(Theme.ink)
                .opacity(d.included ? 1 : 0.4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 10) {
            Button { showBatch = true } label: {
                Text("批量设置").font(Theme.handBold(15)).frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(Theme.paper, in: RoundedRectangle(cornerRadius: 12))
            }
            .disabled(!drafts.contains(where: \.included))
            Button { stepStart = StepStart(index: 0) } label: {
                Text("挨个设置").font(Theme.handBold(15)).frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(Theme.paper, in: RoundedRectangle(cornerRadius: 12))
            }
            Button(action: save) {
                Text("保存 \(includedCount) 笔").font(Theme.handBold(15)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(includedCount > 0 ? Theme.accent : Theme.inkSoft.opacity(0.4),
                                in: RoundedRectangle(cornerRadius: 12))
            }
            .disabled(includedCount == 0)
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(Theme.desk)
    }

    private func guessCategories() {
        for i in drafts.indices where drafts[i].category == nil {
            drafts[i].category = Extractor.guessCategory(note: drafts[i].note, kind: drafts[i].kind, in: categories)
        }
    }

    private func save() {
        for d in drafts where d.included && d.amountCents > 0 {
            let entry = LedgerEntry(amountCents: d.amountCents, kind: d.kind, note: d.note,
                                    date: d.date ?? .now, category: d.category)
            if d.currency != CurrencyBook.base {
                // 外币：先放最近一次的汇率，再按各自日期补当天汇率
                entry.currencyCode = d.currency
                entry.fxRate = FX.cached(from: d.currency, to: CurrencyBook.base) ?? 0
                entry.fxPending = true
            }
            context.insert(entry)
            JournalLayout.addCard(for: entry, in: context)
        }
        Task { @MainActor in _ = await FX.resolvePending(in: context) }
        dismiss()
    }
}

// MARK: - 批量设置

struct BatchChange {
    var category: LedgerCategory?
    var date: Date?
    var note: String?

    func apply(to d: inout Draft) {
        if let category {
            d.category = category
            d.kind = category.kind
        }
        if let date { d.date = date }
        if let note { d.note = note }
    }
}

struct BatchSetSheet: View {
    let count: Int
    let onApply: (BatchChange) -> Void
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \LedgerCategory.sortOrder) private var categories: [LedgerCategory]

    @State private var setCategory = true
    @State private var kind: EntryKind = .expense
    @State private var category: LedgerCategory?
    @State private var setDate = false
    @State private var date = Date.now
    @State private var setNote = false
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("统一设置分类", isOn: $setCategory)
                    if setCategory {
                        KindSwitch(kind: $kind)
                        CategoryPicker(categories: categories.filter { $0.kind == kind }, selection: $category)
                            .padding(.vertical, 4)
                    }
                }
                Section {
                    Toggle("统一设置日期", isOn: $setDate)
                    if setDate {
                        CalendarDateField(title: "日期", date: $date)
                    }
                }
                Section {
                    Toggle("统一设置名目", isOn: $setNote)
                    if setNote { TextField("名目", text: $note) }
                }
            }
            .font(Theme.hand(16))
            .scrollContentBackground(.hidden)
            .background(Theme.paper.ignoresSafeArea())
            .navigationTitle("批量设置 \(count) 笔")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("应用") {
                        onApply(BatchChange(category: setCategory ? category : nil,
                                            date: setDate ? date : nil,
                                            note: setNote ? note : nil))
                        dismiss()
                    }
                    .disabled(setCategory && category == nil && !setDate && !setNote)
                }
            }
            .onChange(of: kind) { _, _ in category = nil }
        }
        .tint(Theme.accent)
    }
}

// MARK: - 挨个设置

struct DraftStepView: View {
    @Binding var drafts: [Draft]
    @State var index: Int
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \LedgerCategory.sortOrder) private var categories: [LedgerCategory]
    @State private var amountText = ""

    private var draft: Binding<Draft> { $drafts[index] }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Toggle(isOn: draft.included) {
                        Text("保存这一笔").font(Theme.handBold(16))
                    }
                    KindSwitch(kind: draft.kind)
                    HStack(alignment: .firstTextBaseline) {
                        CurrencyButton(code: draft.currency)
                        TextField("0", text: $amountText)
                            .keyboardType(.decimalPad)
                            .font(Theme.handBold(40))
                            .onChange(of: amountText) { _, v in drafts[index].amountCents = Money.parse(v) ?? 0 }
                    }
                    .foregroundStyle(Theme.color(for: drafts[index].kind))
                    CategoryPicker(categories: categories.filter { $0.kind == drafts[index].kind },
                                   selection: draft.category)
                    TextField("名目", text: draft.note)
                        .font(Theme.hand(16))
                        .padding(12)
                        .background(Theme.desk.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                    CalendarDateField(title: "日期", date: Binding(get: { drafts[index].date ?? .now },
                                                                    set: { drafts[index].date = $0 }))
                }
                .padding()
                .opacity(drafts[index].included ? 1 : 0.5)
            }
            .background(Theme.paper.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 10) {
                    Button { move(-1) } label: { stepLabel("上一笔") }.disabled(index == 0)
                    if index < drafts.count - 1 {
                        Button { move(1) } label: { stepLabel("下一笔", filled: true) }
                    } else {
                        Button { dismiss() } label: { stepLabel("完成", filled: true) }
                    }
                }
                .padding()
                .background(Theme.desk)
            }
            .navigationTitle("第 \(index + 1) / \(drafts.count) 笔")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
            .onAppear(perform: load)
            .onChange(of: index) { _, _ in load() }
            .onChange(of: drafts[index].kind) { _, k in
                if drafts[index].category?.kind != k {
                    drafts[index].category = Extractor.guessCategory(note: drafts[index].note, kind: k, in: categories)
                }
            }
        }
        .tint(Theme.accent)
    }

    private func load() { amountText = Money.plain(drafts[index].amountCents) }

    private func move(_ delta: Int) {
        index = min(max(index + delta, 0), drafts.count - 1)
    }

    private func stepLabel(_ title: String, filled: Bool = false) -> some View {
        Text(title)
            .font(Theme.handBold(16))
            .foregroundStyle(filled ? .white : Theme.ink)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(filled ? Theme.accent : Theme.paper, in: RoundedRectangle(cornerRadius: 12))
    }
}
