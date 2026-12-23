import SwiftUI

/// 分类选择网格（记一笔、批量设置、固定收支共用）
struct CategoryPicker: View {
    let categories: [LedgerCategory]
    @Binding var selection: LedgerCategory?
    var columns = 5

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 12) {
            ForEach(categories) { c in
                let isOn = selection == c
                Button { selection = c } label: {
                    VStack(spacing: 4) {
                        CategoryIcon(c, size: 48, selected: isOn)
                        Text(c.name).font(Theme.hand(12)).foregroundStyle(Theme.ink)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// 支出 / 收入切换（支出红、收入绿）
struct KindSwitch: View {
    @Binding var kind: EntryKind

    var body: some View {
        PaperSegmented(selection: $kind, title: \.title, color: Theme.color(for:), fontSize: 16)
    }
}
