import SwiftUI
import SwiftData

/// 自绘月历：系统图形日历的「选中日期」填充色改不了（tint、全局强调色、UIDatePicker.tintColor 都无效），
/// 所以自己画。选中为主题色实心圆，今天为浅主题色圆，记过账的日子下面有小圆点
struct MonthCalendar: View {
    let selection: Date
    let onPick: (Date) -> Void
    @State private var month: Date
    @State private var forward = true

    init(selection: Date, onPick: @escaping (Date) -> Void) {
        self.selection = selection
        self.onPick = onPick
        let c = Calendar.current.dateComponents([.year, .month], from: selection)
        _month = State(initialValue: Calendar.current.date(from: c)!)
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Button { shift(-1) } label: { DoodleIcon(.chevronLeft, size: 16).padding(8) }
                Spacer()
                Text(Fmt.string(month, "yyyy年M月")).font(Theme.handBold(18))
                Spacer()
                Button { shift(1) } label: { DoodleIcon(.chevronRight, size: 16).padding(8) }
            }
            .foregroundStyle(Theme.ink)

            HStack(spacing: 0) {
                ForEach(weekdaySymbols, id: \.self) { w in
                    Text(w).font(Theme.hand(12)).foregroundStyle(Theme.inkSoft).frame(maxWidth: .infinity)
                }
            }

            MonthGrid(month: month, selection: selection, onPick: onPick)
                .id(month)
                .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                                        removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
        }
        .clipped()
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 20).onEnded { v in
            guard abs(v.translation.width) > abs(v.translation.height) * 1.5, abs(v.translation.width) > 50 else { return }
            shift(v.translation.width < 0 ? 1 : -1)
        })
    }

    /// 按系统设置的一周第一天排列
    private var weekdaySymbols: [String] {
        let names = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let first = Calendar.current.firstWeekday - 1
        return Array(names[first...] + names[..<first])
    }

    private func shift(_ n: Int) {
        forward = n > 0
        withAnimation(.snappy(duration: 0.28)) { month = month.adding(months: n) }
    }
}

/// 一个月的日期格子；自己查这个月有记账的日子
private struct MonthGrid: View {
    let month: Date
    let selection: Date
    let onPick: (Date) -> Void
    @Query private var entries: [LedgerEntry]

    init(month: Date, selection: Date, onPick: @escaping (Date) -> Void) {
        self.month = month
        self.selection = selection
        self.onPick = onPick
        let start = month, end = month.adding(months: 1)
        _entries = Query(filter: #Predicate<LedgerEntry> { $0.date >= start && $0.date < end })
    }

    var body: some View {
        let cal = Calendar.current
        let days = cal.range(of: .day, in: .month, for: month)!.count
        let lead = (cal.component(.weekday, from: month) - cal.firstWeekday + 7) % 7
        let marked = Set(entries.map { cal.component(.day, from: $0.date) })

        // 空白占位和日期放在同一个 ForEach 里，编号 0...(lead+days-1) 连续不重复。
        // 以前分成两个 ForEach（空白 0..<lead、日期 1...days），编号重叠，懒加载网格会丢掉重复编号的格子，
        // 于是 1 号不在周首的月份会少显示日期、后面的日期往前挪一格
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 6) {
            ForEach(0..<(lead + days), id: \.self) { cell in
              if cell < lead {
                Color.clear.frame(height: 40)
              } else {
                let d = cell - lead + 1
                let date = month.adding(days: d - 1)
                let isSelected = cal.isDate(date, inSameDayAs: selection)
                let isToday = date.isToday
                Button { onPick(date) } label: {
                    VStack(spacing: 2) {
                        Text("\(d)")
                            .font(Theme.handBold(17))
                            .foregroundStyle(isSelected ? .white : (isToday ? Theme.accent : Theme.ink))
                            .frame(width: 36, height: 36)
                            .background {
                                if isSelected {
                                    Circle().fill(Theme.accent)
                                } else if isToday {
                                    Circle().fill(Theme.accent.opacity(0.15))
                                }
                            }
                        Circle()
                            .fill(marked.contains(d) ? Theme.accent.opacity(isSelected ? 1 : 0.6) : .clear)
                            .frame(width: 4, height: 4)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Fmt.string(date, "M月d日") + (isToday ? "，今天" : "") + (marked.contains(d) ? "，有记账" : ""))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
              }
            }
        }
    }
}

// MARK: - 日期面板 / 日期字段

/// 弹出的日期面板：顶部是当前日期和「今天」快捷键，下面是自绘月历。选了就关
struct CalendarSheet: View {
    let day: Date
    /// 手账页叫「回到今天」，记一笔叫「选今天」；已经是今天时不显示
    var todayLabel: String
    let onPick: (Date) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text(Fmt.string(day, "yyyy年M月d日 EEE")).font(Theme.handBold(16))
                Spacer()
                if !day.isToday {
                    Button {
                        onPick(.now)
                        dismiss()
                    } label: {
                        Text(todayLabel).font(Theme.handBold(14))
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(Theme.accent.opacity(0.12), in: Capsule())
                    }
                    .foregroundStyle(Theme.accent)
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 20)
            .padding(.top, 18)

            MonthCalendar(selection: day) { date in
                onPick(date)
                dismiss()
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            Spacer(minLength: 0)
        }
        .background(Theme.paper.ignoresSafeArea())
        .presentationDetents([.medium])
    }
}

/// 表单里的日期行：显示「2026年12月18日 周五」，点开月历选。只改年月日，原来的时分保留
struct CalendarDateField: View {
    let title: String
    @Binding var date: Date
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            HStack(spacing: 6) {
                DoodleIcon(.calendar, size: 18)
                Text(title).font(Theme.hand(15))
                Spacer()
                Text(Fmt.string(date, "yyyy年M月d日 EEE"))
                    .font(Theme.hand(15))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Theme.desk.opacity(0.7), in: Capsule())
            }
            .foregroundStyle(Theme.ink)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title)，\(Fmt.string(date, "yyyy年M月d日"))")
        .sheet(isPresented: $showing) {
            CalendarSheet(day: date, todayLabel: "选今天") { picked in
                date = Self.keepingTime(of: date, on: picked)
            }
        }
    }

    /// 换成 day 那一天，时分秒沿用 original（同一天里的先后顺序靠它）
    static func keepingTime(of original: Date, on day: Date) -> Date {
        let cal = Calendar.current
        let t = cal.dateComponents([.hour, .minute, .second], from: original)
        return cal.date(bySettingHour: t.hour ?? 12, minute: t.minute ?? 0, second: t.second ?? 0, of: day) ?? day
    }
}
