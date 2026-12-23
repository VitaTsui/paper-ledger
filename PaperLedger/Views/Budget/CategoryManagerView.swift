import SwiftUI
import SwiftData

struct CategoryManagerView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \LedgerCategory.sortOrder) private var all: [LedgerCategory]
    @State private var kind: EntryKind = .expense
    @State private var editing: LedgerCategory?
    @State private var creating = false
    @State private var openRow: AnyHashable?
    @State private var pendingDelete: LedgerCategory?

    private var list: [LedgerCategory] { all.filter { $0.kind == kind } }

    var body: some View {
        List {
            Section {
                KindSwitch(kind: $kind)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            }
            Section {
                ForEach(list) { c in
                    SwipeDeleteRow(id: c.persistentModelID, openID: $openRow, onDelete: { pendingDelete = c }) {
                        Button { editing = c } label: {
                            HStack(spacing: 12) {
                                CategoryIcon(c, size: 36)
                                Text(c.name).font(Theme.hand(16)).foregroundStyle(Theme.ink)
                                Spacer()
                                Text("\(c.entries?.count ?? 0) 笔").font(Theme.hand(12)).foregroundStyle(Theme.inkSoft)
                            }
                        }
                    }
                }
                .onMove(perform: move)
            } footer: {
                Text("左滑删除；删除分类后，原来的账目显示为「未分类」。按住拖动可排序。")
                    .font(Theme.hand(12))
            }
        }
        // 分段开关和列表之间、顶部留白都收紧（系统默认的分组间距偏大）
        .listSectionSpacing(10)
        .contentMargins(.top, 4, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .background(Theme.desk.ignoresSafeArea())
        .navigationTitle("分类管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { creating = true } label: { DoodleIcon(.plus, size: 20) }
                    .accessibilityLabel("新建")
            }
            ToolbarItem(placement: .topBarTrailing) { EditButton() }
        }
        .paperConfirm(Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                      title: "删除分类「\(pendingDelete?.name ?? "")」？",
                      message: {
                          let n = pendingDelete?.entries?.count ?? 0
                          return n > 0 ? "这个分类下的 \(n) 笔账会变成「未分类」，账本身不会删除。" : "这个分类下还没有账。"
                      }()) {
            if let c = pendingDelete { context.delete(c) }
            pendingDelete = nil
            openRow = nil
        }
        .sheet(item: $editing) { c in
            CategoryEditSheet(category: c, kind: c.kind) { _ in }
        }
        .sheet(isPresented: $creating) {
            CategoryEditSheet(category: nil, kind: kind) { new in
                new.sortOrder = (list.map(\.sortOrder).max() ?? 0) + 1
                context.insert(new)
            }
        }
    }

    private func move(from source: IndexSet, to destination: Int) {
        var items = list
        items.move(fromOffsets: source, toOffset: destination)
        for (i, c) in items.enumerated() { c.sortOrder = i }
    }
}

struct CategoryEditSheet: View {
    let category: LedgerCategory?
    let kind: EntryKind
    let onCreate: (LedgerCategory) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var icon: String
    @State private var color: String
    /// 空 = 跟随分类颜色
    @State private var cardHex: String

    init(category: LedgerCategory?, kind: EntryKind, onCreate: @escaping (LedgerCategory) -> Void) {
        self.category = category
        self.kind = kind
        self.onCreate = onCreate
        _name = State(initialValue: category?.name ?? "")
        // 新建时不预选图标，让用户自己挑；没挑之前不能保存
        _icon = State(initialValue: category?.icon ?? "")
        _color = State(initialValue: category?.colorHex ?? Theme.palette[0])
        _cardHex = State(initialValue: category?.cardHex ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        if icon.isEmpty {
                            Text("选图标").font(Theme.hand(12)).foregroundStyle(Theme.inkSoft)
                                .frame(width: 48, height: 48)
                                .overlay(Circle().stroke(Theme.inkSoft, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                        } else {
                            CategoryIcon(icon: icon, colorHex: color, size: 48)
                        }
                        TextField("分类名称", text: $name).font(Theme.hand(18))
                    }
                }
                // 分类颜色和卡片颜色各配自己的预览：之前只有一张卡片预览，「同上」时改哪个都只看到卡片在变，分不出区别
                Section {
                    colorUsagePreview
                    swatches(Theme.palette, selected: color) { color = $0 }
                } header: {
                    Text("分类颜色")
                } footer: {
                    Text("用在分类图标和统计图表里").font(Theme.hand(12))
                }
                Section {
                    HStack {
                        Spacer()
                        EntryCardFace(name: name.isEmpty ? "分类名称" : name, icon: icon.isEmpty ? CategoryIcons.fallback : icon,
                                      iconHex: color,
                                      cardHex: cardHex.isEmpty ? color : cardHex,
                                      note: "卡片预览", amount: Money.format(2650, sign: kind),
                                      amountColor: Theme.color(for: kind))
                            .rotationEffect(.degrees(-2))
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity)
                            .background(Theme.paper)
                        Spacer()
                    }
                    .listRowBackground(Theme.paper)
                    followToggle
                    swatches(Theme.cardPalette, selected: cardHex) { cardHex = $0 }
                        .opacity(cardHex.isEmpty ? 0.55 : 1)
                } header: {
                    Text("手账卡片颜色")
                } footer: {
                    Text("记账卡片的底色和顶上的胶带一起变").font(Theme.hand(12))
                }
                // 图标有两百多个，放在颜色后面、按组分节
                ForEach(CategoryIcons.groups, id: \.title) { group in
                    Section(group.title) {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 10) {
                            ForEach(group.icons, id: \.self) { e in
                                CategoryIcon(icon: e, colorHex: icon == e ? color : Theme.uncategorizedHex,
                                             size: 40, selected: icon == e)
                                    .onTapGesture { icon = e }
                                    .accessibilityElement()
                                    .accessibilityAddTraits(icon == e ? [.isButton, .isSelected] : .isButton)
                                    .accessibilityLabel("图标\(e)")
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.paper.ignoresSafeArea())
            .navigationTitle(category == nil ? "新建\(kind.title)分类" : "编辑分类")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || icon.isEmpty)
                }
            }
        }
        .tint(Theme.accent)
    }

    /// 分类颜色用在哪：图标 + 统计图里的一条
    private var colorUsagePreview: some View {
        HStack(spacing: 12) {
            CategoryIcon(icon: icon.isEmpty ? CategoryIcons.fallback : icon, colorHex: color, size: 34)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(name.isEmpty ? "分类名称" : name).font(Theme.hand(14)).foregroundStyle(Theme.ink)
                    Spacer()
                    Text("统计图").font(Theme.hand(11)).foregroundStyle(Theme.inkSoft)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.ink.opacity(0.06))
                        Capsule().fill(Color(hex: color)).frame(width: geo.size.width * 0.62)
                    }
                }
                .frame(height: 8)
            }
        }
        .padding(.vertical, 2)
        .animation(.snappy(duration: 0.2), value: color)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("分类颜色预览")
    }

    /// 卡片颜色跟随分类颜色的开关（代替原来色板里的「同上」圆点）
    private var followToggle: some View {
        let on = cardHex.isEmpty
        return Button {
            // 关掉跟随：先用当前分类颜色（卡片色板里没有的灰米色就用第一个），之后再自己挑
            withAnimation(.snappy(duration: 0.2)) {
                cardHex = on ? (Theme.cardPalette.contains(color) ? color : Theme.cardPalette[0]) : ""
            }
        } label: {
            HStack(spacing: 10) {
                Circle().fill(Color(hex: color)).frame(width: 18, height: 18)
                    .overlay(Circle().stroke(Theme.deep(color).opacity(0.4), lineWidth: 0.8))
                Text("跟随分类颜色").font(Theme.hand(15)).foregroundStyle(Theme.ink)
                Spacer()
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20))
                    .foregroundStyle(on ? Theme.accent : Theme.inkSoft)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("卡片颜色跟随分类颜色")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// 一排排色块，选中的描深色圈
    private func swatches(_ colors: [String], selected: String, pick: @escaping (String) -> Void) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: 10) {
            ForEach(colors, id: \.self) { hex in
                Circle()
                    .fill(Color(hex: hex))
                    .frame(width: 28, height: 28)
                    .overlay(Circle().stroke(Theme.ink, lineWidth: selected == hex ? 2 : 0).padding(-3))
                    .onTapGesture { pick(hex) }
                    .accessibilityElement()
                    .accessibilityAddTraits(selected == hex ? [.isButton, .isSelected] : .isButton)
                    .accessibilityLabel(colors == Theme.cardPalette ? "卡片颜色\(hex)" : "分类颜色\(hex)")
            }
        }
        .padding(.vertical, 4)
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if let category {
            category.name = trimmed
            category.icon = icon
            category.colorHex = color
            category.cardHex = cardHex
        } else {
            let c = LedgerCategory(name: trimmed, icon: icon, colorHex: color, kind: kind, sortOrder: 0)
            c.cardHex = cardHex
            onCreate(c)
        }
        dismiss()
    }
}
