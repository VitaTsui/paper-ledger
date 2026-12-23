import SwiftUI
import SwiftData
import PhotosUI

/// 记一笔 / 编辑一笔。entry 为 nil 时是新建
struct EntryEditorView: View {
    let entry: LedgerEntry?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \LedgerCategory.sortOrder) private var categories: [LedgerCategory]

    @State private var kind: EntryKind
    @State private var amountText: String
    @State private var category: LedgerCategory?
    @State private var note: String
    @State private var date: Date
    @State private var photo: PhotosPickerItem?
    @State private var importHint: String?
    @State private var currency: String
    @State private var rateText: String
    @State private var rateState: RateState
    @State private var makeRecurring = false
    @State private var rateLoadedOnce = false
    @Query private var rules: [RecurringRule]
    /// 正在用系统键盘输入的框。nil 时显示记账数字键盘，同一时间只有一个键盘
    @FocusState private var focus: Field?
    enum Field { case amount, note, rate }

    /// 汇率从哪来：fetched 当天汇率 / manual 手动填 / estimated 离线时用的最近汇率（保存后联网自动换成当天的）
    enum RateState: Equatable { case base, loading, fetched, manual, estimated, missing }

    /// draft：剪贴板 / 图片识别出来的预填内容
    init(entry: LedgerEntry?, defaultDate: Date, draft: Draft? = nil) {
        self.entry = entry
        _kind = State(initialValue: entry?.kind ?? draft?.kind ?? .expense)
        _amountText = State(initialValue: entry.map { Money.plain($0.amountCents) }
                            ?? draft.map { Money.plain($0.amountCents) } ?? "")
        _category = State(initialValue: entry?.category ?? draft?.category)
        _note = State(initialValue: entry?.note ?? draft?.note ?? "")
        _date = State(initialValue: draft?.date ?? defaultDate)
        _importHint = State(initialValue: draft == nil ? nil : "已自动识别，确认一下就能保存")
        let code = entry?.currencyCode ?? draft?.currency ?? CurrencyBook.base
        _currency = State(initialValue: code)
        if let entry, entry.isForeign {
            _rateText = State(initialValue: entry.fxRate > 0 ? Self.rateString(entry.fxRate) : "")
            _rateState = State(initialValue: entry.fxPending ? .estimated : .fetched)
        } else {
            _rateText = State(initialValue: "1")
            _rateState = State(initialValue: code == CurrencyBook.base ? .base : .loading)
        }
    }

    static func rateString(_ r: Double) -> String {
        String(format: "%.6f", r).replacingOccurrences(of: "0+$", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\.$", with: "", options: .regularExpression)
    }

    private var rate: Double? { Double(rateText).flatMap { $0 > 0 ? $0 : nil } }

    private var visibleCategories: [LedgerCategory] { categories.filter { $0.kind == kind } }
    private var amountCents: Int { Money.parse(amountText) ?? 0 }
    private var canSave: Bool { amountCents > 0 }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if entry == nil { importRow }
                        KindSwitch(kind: $kind)
                        amountDisplay
                        if currency != CurrencyBook.base { rateRow }
                        CategoryPicker(categories: visibleCategories, selection: $category)
                        noteAndDate
                        if let entry { recurringRow(entry) }
                    }
                    .padding()
                }
            }
            .background(Theme.paper.ignoresSafeArea())
            .navigationTitle(entry == nil ? "记一笔" : "改一笔")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save).disabled(!canSave)
                }
            }
            // 金额、汇率是数字键盘，没有回车键：贴着键盘放一条「完成」
            .safeAreaInset(edge: .bottom) {
                if focus == .amount || focus == .rate {
                    KeyboardDoneBar(action: finish)
                }
            }
            .onAppear {
                ensureCategory()
                // 新记一笔：直接聚焦金额，系统数字键盘弹出就能输
                if entry == nil && amountText.isEmpty { focus = .amount }
            }
            .sheet(isPresented: $makeRecurring) {
                if let entry { RecurringEditSheet(rule: nil, template: entry) }
            }
            .task(id: "\(currency)|\(date.startOfDay.timeIntervalSince1970)") {
                // 打开已有的外币账时沿用保存的汇率；之后改了日期或币种才重新查
                if !rateLoadedOnce, let entry, entry.isForeign, !entry.fxPending {
                    rateLoadedOnce = true
                    return
                }
                rateLoadedOnce = true
                await refreshRate()
            }
            .onChange(of: currency) { _, _ in if rateState == .manual { rateState = .loading } }
            .onChange(of: kind) { _, _ in
                if category?.kind != kind { category = visibleCategories.first }
            }
        }
        .tint(Theme.accent)
    }


    private var amountDisplay: some View {
        HStack(alignment: .firstTextBaseline) {
            if let c = category {
                CategoryIcon(c, size: 32)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
                Text(c.name).font(Theme.hand(16)).foregroundStyle(Theme.inkSoft)
            }
            Spacer()
            CurrencyButton(code: $currency)
            TextField("0", text: $amountText)
                .keyboardType(.decimalPad)
                .focused($focus, equals: .amount)
                .font(Theme.handBold(42))
                .multilineTextAlignment(.trailing)
                .fixedSize()
                .onChange(of: amountText) { _, v in
                    let clean = Money.sanitizeInput(v)
                    if clean != v { amountText = clean }
                }
                .amountFieldStyle(focused: focus == .amount, tint: Theme.color(for: kind))
                .accessibilityIdentifier("amountField")
        }
        .foregroundStyle(Theme.color(for: kind))
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .onTapGesture { focus = .amount } // 点金额这一行任何地方都进入输入
    }

    /// 已记的账一键设为固定收支；已经属于某条固定收支的显示它的周期。
    /// 和上面「日期」同一种排法：左边图标 + 标题，右边胶囊，两行左右对齐
    @ViewBuilder
    private func recurringRow(_ entry: LedgerEntry) -> some View {
        if let id = entry.recurringRuleID, let rule = rules.first(where: { $0.uid == id }) {
            HStack(spacing: 6) {
                DoodleIcon(.repeatCycle, size: 18)
                Text("固定收支").font(Theme.hand(15))
                Spacer()
                Text(Recurrence.describe(rule))
                    .font(Theme.hand(15))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Theme.desk.opacity(0.7), in: Capsule())
            }
            .foregroundStyle(Theme.ink)
            .accessibilityElement(children: .combine)
        } else {
            Button { makeRecurring = true } label: {
                HStack(spacing: 6) {
                    DoodleIcon(.repeatCycle, size: 18)
                    Text("固定收支").font(Theme.hand(15))
                    Spacer()
                    Text("设为每月自动记 ›")
                        .font(Theme.hand(15))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Theme.accent.opacity(0.1), in: Capsule())
                }
                .foregroundStyle(Theme.ink)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("设为固定收支")
        }
    }

    /// 外币：显示汇率（可改）和折算后的本位币金额
    private var rateRow: some View {
        let base = CurrencyBook.base
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("1 \(currency) =").font(Theme.hand(14))
                TextField("汇率", text: $rateText)
                    .keyboardType(.decimalPad)
                    .focused($focus, equals: .rate)
                    .font(Theme.handBold(15))
                    .frame(width: 90)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Theme.desk.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                    .onChange(of: rateText) { _, _ in if focus == .rate { rateState = .manual } }
                Text(base).font(Theme.hand(14))
                Spacer()
                if let rate, amountCents > 0 {
                    Text("≈" + Money.format(Int((Double(amountCents) * rate).rounded())))
                        .font(Theme.handBold(15))
                }
            }
            Text(rateHint).font(Theme.hand(12)).foregroundStyle(rateState == .missing ? Theme.expense : Theme.inkSoft)
        }
        .foregroundStyle(Theme.ink)
    }

    private var rateHint: String {
        switch rateState {
        case .base: return ""
        case .loading: return "正在查 \(Fmt.string(date, "M月d日")) 的汇率…"
        case .fetched: return "\(Fmt.string(date, "M月d日")) 的汇率（欧洲央行数据），可以手动改"
        case .manual: return "手动填写的汇率"
        case .estimated: return "没联网，先用最近一次的汇率，联网后自动换成当天的"
        case .missing: return CurrencyBook.info(currency).online
            ? "没联网也没有历史汇率，可以手动填；不填也能保存，联网后自动补"
            : "这个币种查不到在线汇率，请手动填写"
        }
    }

    /// 币种或日期变了就重新查汇率；手动填过的不覆盖
    private func refreshRate() async {
        let base = CurrencyBook.base
        guard currency != base else { rateText = "1"; rateState = .base; return }
        guard rateState != .manual else { return }
        rateState = .loading
        do {
            let r = try await FX.rate(from: currency, to: base, on: date)
            rateText = Self.rateString(r)
            rateState = .fetched
        } catch {
            if let cached = FX.cached(from: currency, to: base) {
                rateText = Self.rateString(cached)
                rateState = .estimated
            } else {
                rateText = ""
                rateState = .missing
            }
        }
    }

    /// 粘贴 / 识图：把识别结果填进当前表单
    private var importRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                // 系统粘贴按钮：用户点了才读剪贴板，不会弹「允许粘贴」
                PasteButton(payloadType: String.self) { strings in
                    let drafts = Extractor.drafts(fromText: strings.joined(separator: "\n"))
                    Task { @MainActor in apply(drafts.first, source: "剪贴板") }
                }
                .buttonBorderShape(.capsule)
                .labelStyle(.titleOnly)
                .tint(Theme.accent)

                PhotosPicker(selection: $photo, matching: .images) {
                    HStack(spacing: 5) {
                        DoodleIcon(.photo, size: 16)
                        Text("从图片识别").font(Theme.hand(14))
                    }
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Theme.desk, in: Capsule())
                }
                Spacer()
            }
            if let importHint {
                Text(importHint).font(Theme.hand(12)).foregroundStyle(Theme.inkSoft)
            }
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            importHint = "正在识别图片…"
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                let drafts: [Draft] = await Task.detached {
                    guard let data, let image = UIImage(data: data) else { return [] }
                    return Extractor.drafts(fromLines: OCR.lines(in: image))
                }.value
                apply(drafts.first, source: "图片", more: drafts.count - 1)
                photo = nil
            }
        }
    }

    @MainActor
    private func apply(_ draft: Draft?, source: String, more: Int = 0) {
        guard let draft else {
            importHint = "\(source)里没找到金额"
            return
        }
        kind = draft.kind
        currency = draft.currency
        amountText = Money.plain(draft.amountCents)
        if !draft.note.isEmpty { note = draft.note }
        if let d = draft.date { date = d }
        category = Extractor.guessCategory(note: draft.note, kind: draft.kind, in: categories)
        importHint = "已从\(source)填入" + (more > 0 ? "（图里还有 \(more) 笔，可在手账页用「识图」批量导入）" : "")
    }

    private var noteAndDate: some View {
        VStack(spacing: 12) {
            HStack {
                DoodleIcon(.pencil, size: 18).foregroundStyle(Theme.inkSoft)
                TextField("写个名目…", text: $note)
                    .font(Theme.hand(16))
                    .focused($focus, equals: .note)
                    .submitLabel(.done)
                    .onSubmit(finish)
            }
            .padding(12)
            .background(Theme.desk.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))

            CalendarDateField(title: "日期", date: $date)
        }
    }

    /// 所有「完成」同一个意思：金额填了就保存；没填就收起系统键盘、回到数字键盘
    private func finish() {
        if canSave { save() } else { focus = nil }
    }

    private func ensureCategory() {
        guard category == nil || category?.kind != kind else { return }
        category = note.isEmpty ? visibleCategories.first
            : Extractor.guessCategory(note: note, kind: kind, in: categories)
    }

    private func save() {
        guard canSave else { return }
        // 当天汇率（查到的或手动填的）直接用；没有就先放临时汇率并标记待换算，联网后按当天补
        let isBase = currency == CurrencyBook.base
        let confirmed = isBase || rateState == .fetched || rateState == .manual
        let fxRate = isBase ? 1 : (rate ?? 0)
        func applyCurrency(_ e: LedgerEntry) {
            e.currencyCode = currency
            e.fxRate = fxRate
            e.fxPending = !confirmed
        }
        defer {
            if !confirmed { Task { @MainActor in _ = await FX.resolvePending(in: context) } }
        }
        if let entry {
            applyCurrency(entry)
            entry.amountCents = amountCents
            entry.kind = kind
            entry.category = category
            entry.note = note.trimmingCharacters(in: .whitespaces)
            entry.date = date
            if entry.cards?.isEmpty ?? true {
                JournalLayout.addCard(for: entry, in: context)
            } else {
                JournalLayout.moveCard(of: entry, in: context)
            }
        } else {
            let new = LedgerEntry(amountCents: amountCents, kind: kind,
                                  note: note.trimmingCharacters(in: .whitespaces),
                                  date: date, category: category)
            applyCurrency(new)
            context.insert(new)
            JournalLayout.addCard(for: new, in: context)
        }
        dismiss()
    }
}
