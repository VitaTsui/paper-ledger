import SwiftUI

/// 金额旁边的币种按钮：显示符号（外币再带代码），点开币种面板
struct CurrencyButton: View {
    @Binding var code: String
    var font: Font = Theme.handBold(22)
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            HStack(spacing: 2) {
                Text(CurrencyBook.symbol(code).trimmingCharacters(in: .whitespaces)).font(font)
                if code != CurrencyBook.base {
                    Text(code).font(Theme.hand(11)).baselineOffset(8)
                }
            }
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Theme.desk.opacity(0.7), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("币种，\(CurrencyBook.info(code).name)")
        .sheet(isPresented: $showing) {
            CurrencyPickerSheet(selection: code, onlineOnly: false) { code = $0 }
        }
    }
}

/// 币种面板：最近用过 + 全部。onlineOnly 用于选本位币（必须能在线查汇率）
struct CurrencyPickerSheet: View {
    let selection: String
    var onlineOnly = false
    let onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage("recentCurrencies") private var recentRaw = ""

    private var candidates: [CurrencyInfo] { CurrencyBook.all.filter { !onlineOnly || $0.online } }
    private var recent: [CurrencyInfo] {
        recentRaw.split(separator: ",").map(String.init)
            .compactMap { code in candidates.first { $0.code == code } }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !recent.isEmpty {
                        section("最近用过", recent)
                    }
                    section(onlineOnly ? "可设为本位币" : "全部币种", candidates)
                }
                .padding()
            }
            .background(Theme.desk.ignoresSafeArea())
            .navigationTitle(onlineOnly ? "选择本位币" : "选择币种")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
        }
        .tint(Theme.accent)
        .presentationDetents([.medium]) // 选择面板固定半屏，内容在里面滚动
        // 内容区的手势默认是「先调整面板大小再滚动」，滚动时面板会被拉大；选择面板只滚动内容
        .presentationContentInteraction(.scrolls)
    }

    private func section(_ title: String, _ list: [CurrencyInfo]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Theme.handBold(14)).foregroundStyle(Theme.inkSoft).padding(.leading, 4)
            VStack(spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element.id) { i, c in
                    if i > 0 { Rectangle().fill(Theme.paperLine).frame(height: 1).padding(.leading, 62) }
                    row(c)
                }
            }
            .background(Theme.paper, in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private func row(_ c: CurrencyInfo) -> some View {
        let isOn = c.code == selection
        return Button {
            remember(c.code)
            onPick(c.code)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Text(c.symbol.trimmingCharacters(in: .whitespaces))
                    .font(Theme.handBold(c.symbol.count > 2 ? 13 : 18))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .foregroundStyle(isOn ? .white : Theme.accent)
                    .frame(width: 38, height: 38)
                    .background(isOn ? Theme.accent : Theme.accent.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(c.name).font(Theme.hand(16))
                        if c.code == CurrencyBook.base { tag("本位币", Theme.income) }
                        if !c.online { tag("需手动填汇率", Theme.inkSoft) }
                    }
                    Text(c.code).font(Theme.hand(12)).foregroundStyle(Theme.inkSoft)
                }
                Spacer()
                if isOn { DoodleIcon(.check, size: 20, weight: 2.4).foregroundStyle(Theme.accent) }
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 12).padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(c.name) \(c.code)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(text).font(Theme.hand(10))
            .foregroundStyle(color)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(color.opacity(0.12), in: Capsule())
    }

    /// 最近用过：最多 4 个，本位币不进（它一直在「全部」最前面）
    private func remember(_ code: String) {
        guard code != CurrencyBook.base else { return }
        var list = recentRaw.split(separator: ",").map(String.init).filter { $0 != code }
        list.insert(code, at: 0)
        recentRaw = list.prefix(4).joined(separator: ",")
    }
}
