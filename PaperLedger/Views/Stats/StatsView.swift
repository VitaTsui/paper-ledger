import SwiftUI
import SwiftData
import Charts

struct StatsView: View {
    @AppStorage(Period.startDayKey) private var startDay = 1
    @State private var period = Period.containing(.now)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    PeriodStatsContent(period: period).id(period)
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

struct PeriodStatsContent: View {
    let period: Period
    @Query private var entries: [LedgerEntry]
    @State private var kind: EntryKind = .expense
    @State private var showAllNotes = false
    @State private var exporting = false

    init(period: Period) {
        self.period = period
        let start = period.start
        let end = period.end
        _entries = Query(filter: #Predicate<LedgerEntry> { $0.date >= start && $0.date < end },
                         sort: \LedgerEntry.date, order: .reverse)
    }

    var body: some View {
        let sums = Stats.byCategory(entries, kind: kind)
        let total = Stats.total(entries, kind: kind)

        VStack(spacing: 16) {
            StatsSummaryCard(entries: entries)

            let pending = entries.filter(\.fxPending).count
            if pending > 0 {
                Text("有 \(pending) 笔外币账还在等当天汇率，暂按最近汇率估算；联网后自动更新")
                    .font(Theme.hand(12)).foregroundStyle(Theme.inkSoft)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            KindSwitch(kind: $kind)

            if sums.isEmpty {
                StatsEmptyCard(period: period, kind: kind)
            } else {
                StatsDonut(sums: sums, total: total, kind: kind)
                StatsRanking(sums: sums, total: total)
                StatsNotes(notes: Stats.byNote(entries, kind: kind), showAll: $showAllNotes)
                StatsDaily(entries: entries, kind: kind, period: period)
            }

            NavigationLink {
                EntryListView(period: period)
            } label: {
                HStack {
                    DoodleIcon(.list, size: 20)
                    Text("\(period.noun)明细（\(entries.count) 笔）").font(Theme.handBold(16))
                    Spacer()
                    DoodleIcon(.chevronRight, size: 14).foregroundStyle(Theme.inkSoft)
                }
                .foregroundStyle(Theme.ink)
                .paperCard()
            }

            Button { exporting = true } label: {
                HStack {
                    DoodleIcon(.export, size: 20)
                    Text("导出统计图片").font(Theme.handBold(16))
                    Spacer()
                    DoodleIcon(.chevronRight, size: 14).foregroundStyle(Theme.inkSoft)
                }
                .foregroundStyle(Theme.ink)
                .paperCard()
            }
            .accessibilityLabel("导出统计图片")
        }
        .sheet(isPresented: $exporting) {
            StatsExportSheet(period: period, entries: entries, kind: kind)
        }
    }
}

// MARK: - 统计的各块：统计页和导出图共用

/// 支出、收入、结余
struct StatsSummaryCard: View {
    let entries: [LedgerEntry]

    var body: some View {
        let expense = Stats.total(entries, kind: .expense)
        let income = Stats.total(entries, kind: .income)
        HStack {
            cell("支出", expense, Theme.expense)
            Divider().frame(height: 36)
            cell("收入", income, Theme.income)
            Divider().frame(height: 36)
            cell("结余", income - expense, Theme.ink)
        }
        .paperCard()
    }

    private func cell(_ title: String, _ cents: Int, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Text(title).font(Theme.hand(13)).foregroundStyle(Theme.inkSoft)
            Text(Money.format(cents)).font(Theme.handBold(18)).foregroundStyle(color)
                .minimumScaleFactor(0.6).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

struct StatsEmptyCard: View {
    let period: Period
    let kind: EntryKind

    var body: some View {
        Text("\(period.noun)还没有\(kind.title)记录")
            .font(Theme.hand(16))
            .foregroundStyle(Theme.inkSoft)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
            .paperCard()
    }
}

/// 分类占比环图，中间是总额
struct StatsDonut: View {
    let sums: [CategorySum]
    let total: Int
    let kind: EntryKind

    var body: some View {
        Chart(sums) { s in
            SectorMark(angle: .value("金额", s.cents), innerRadius: .ratio(0.62), angularInset: 1.5)
                .foregroundStyle(Color(hex: s.colorHex))
                .cornerRadius(3)
        }
        .chartBackground { proxy in
            GeometryReader { geo in
                if let frame = proxy.plotFrame {
                    let r = geo[frame]
                    VStack(spacing: 2) {
                        Text("总\(kind.title)").font(Theme.hand(13)).foregroundStyle(Theme.inkSoft)
                        Text(Money.format(total)).font(Theme.handBold(20)).foregroundStyle(Theme.color(for: kind))
                    }
                    .position(x: r.midX, y: r.midY)
                }
            }
        }
        .frame(height: 220)
        .paperCard()
    }
}

struct StatsRanking: View {
    let sums: [CategorySum]
    let total: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("分类排行").font(Theme.handBold(16))
            ForEach(sums) { s in
                let ratio = total > 0 ? Double(s.cents) / Double(total) : 0
                HStack(spacing: 10) {
                    CategoryIcon(icon: s.icon, colorHex: s.colorHex, size: 34)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(s.name).font(Theme.hand(15))
                            Text(String(format: "%.1f%%", ratio * 100)).font(Theme.hand(12)).foregroundStyle(Theme.inkSoft)
                            Spacer()
                            Text(Money.format(s.cents)).font(Theme.handBold(15))
                        }
                        GeometryReader { geo in
                            Capsule().fill(Theme.paperLine)
                                .overlay(alignment: .leading) {
                                    Capsule().fill(Color(hex: s.colorHex)).frame(width: geo.size.width * ratio)
                                }
                        }
                        .frame(height: 6)
                    }
                }
            }
        }
        .foregroundStyle(Theme.ink)
        .paperCard()
    }
}

/// 名目统计：同一名目记了几次、一共多少。有 showAll 时默认只列前 8 个、可展开；没有（导出图）就全列
struct StatsNotes: View {
    let notes: [NoteSum]
    var showAll: Binding<Bool>?
    private let limit = 8

    var body: some View {
        if !notes.isEmpty {
            let expanded = showAll?.wrappedValue ?? true
            let shown = expanded ? notes : Array(notes.prefix(limit))
            VStack(alignment: .leading, spacing: 10) {
                Text("名目统计").font(Theme.handBold(16))
                ForEach(shown) { n in
                    HStack(spacing: 8) {
                        Text(n.name).font(Theme.hand(15)).lineLimit(1)
                        Text("×\(n.count)").font(Theme.hand(12)).foregroundStyle(Theme.inkSoft)
                        Spacer()
                        Text(Money.format(n.cents)).font(Theme.handBold(15))
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(n.name) \(n.count)次 \(Money.format(n.cents))")
                    .accessibilityIdentifier("noteSum")
                }
                if let showAll, notes.count > limit {
                    Button(showAll.wrappedValue ? "收起" : "展开全部 \(notes.count) 个") {
                        withAnimation(.snappy) { showAll.wrappedValue.toggle() }
                    }
                    .font(Theme.hand(14))
                    .frame(maxWidth: .infinity)
                }
            }
            .foregroundStyle(Theme.ink)
            .paperCard()
        }
    }
}

struct StatsDaily: View {
    let entries: [LedgerEntry]
    let kind: EntryKind
    let period: Period

    var body: some View {
        let byDay = Dictionary(grouping: entries.filter { $0.kind == kind }) { $0.date.startOfDay }
            .map { (day: $0.key, cents: $0.value.reduce(0) { $0 + $1.baseCents }) }
        VStack(alignment: .leading, spacing: 10) {
            Text("每日\(kind.title)").font(Theme.handBold(16)).foregroundStyle(Theme.ink)
            Chart(byDay, id: \.day) { d in
                BarMark(x: .value("日期", d.day, unit: .day), y: .value("金额", Double(d.cents) / 100))
                    .foregroundStyle(Theme.color(for: kind).opacity(0.8))
                    .cornerRadius(3)
            }
            .chartXScale(domain: period.start...period.end)
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 5)) { _ in
                    AxisValueLabel(format: .dateTime.day())
                }
            }
            .frame(height: 160)
        }
        .paperCard()
    }
}

/// 某月全部账目，按天分组；点开可编辑，左滑删除
struct EntryListView: View {
    let period: Period
    @Environment(\.modelContext) private var context
    @Query private var entries: [LedgerEntry]
    @State private var editing: LedgerEntry?
    @State private var openRow: AnyHashable?

    init(period: Period) {
        self.period = period
        let start = period.start
        let end = period.end
        _entries = Query(filter: #Predicate<LedgerEntry> { $0.date >= start && $0.date < end },
                         sort: \LedgerEntry.date, order: .reverse)
    }

    var body: some View {
        let days = Dictionary(grouping: entries) { $0.date.startOfDay }.keys.sorted(by: >)
        List {
            if entries.isEmpty {
                Text("\(period.noun)还没有记录").font(Theme.hand(15)).foregroundStyle(Theme.inkSoft)
            }
            ForEach(days, id: \.self) { day in
                let list = entries.filter { $0.date.startOfDay == day }
                Section {
                    ForEach(list) { e in
                        SwipeDeleteRow(id: e.persistentModelID, openID: $openRow, onDelete: {
                            context.delete(e)
                            openRow = nil
                        }) {
                            Button { editing = e } label: { row(e) }
                        }
                    }
                } header: {
                    HStack {
                        Text(Fmt.string(day, "M月d日 EEE"))
                        Spacer()
                        Text("支 \(Money.format(Stats.total(list, kind: .expense)))  收 \(Money.format(Stats.total(list, kind: .income)))")
                    }
                    .font(Theme.hand(13))
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.desk.ignoresSafeArea())
        .navigationTitle(period.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { EntryEditorView(entry: $0, defaultDate: $0.date) }
    }

    private func row(_ e: LedgerEntry) -> some View {
        HStack(spacing: 12) {
            CategoryIcon(e.category, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(e.category?.name ?? "未分类").font(Theme.hand(16))
                if !e.note.isEmpty {
                    Text(e.note).font(Theme.hand(12)).foregroundStyle(Theme.inkSoft).lineLimit(1)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Text(Money.format(e.amountCents, sign: e.kind, currency: e.currencyCode))
                    .font(Theme.handBold(16))
                    .foregroundStyle(Theme.color(for: e.kind))
                BaseAmountHint(entry: e)
            }
        }
        .foregroundStyle(Theme.ink)
    }
}
