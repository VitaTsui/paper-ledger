import SwiftUI

/// 账期起始日面板：1~28 排成月历格子，顶部实时显示「每月 X 日 ~ 次月 Y 日」
struct StartDaySheet: View {
    let current: Int
    let onPick: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var hover: Int

    init(current: Int, onPick: @escaping (Int) -> Void) {
        self.current = current
        self.onPick = onPick
        _hover = State(initialValue: current)
    }

    static func describe(_ day: Int) -> String {
        day == 1 ? "自然月（每月 1 日 ~ 月底）" : "每月 \(day) 日 ~ 次月 \(day - 1) 日"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("账期起始日").font(Theme.handBold(18))
                Text(Self.describe(hover)).font(Theme.handBold(15)).foregroundStyle(Theme.accent)
                    .contentTransition(.numericText())
                Text("统计和预算按这个周期算。信用卡记账可以设成账单日；29~31 日不是每个月都有，所以不提供")
                    .font(Theme.hand(12)).foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Theme.ink)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 8) {
                ForEach(1...28, id: \.self) { d in
                    let isOn = d == current
                    Button {
                        hover = d
                        onPick(d)
                        dismiss()
                    } label: {
                        Text("\(d)")
                            .font(Theme.handBold(17))
                            .foregroundStyle(isOn ? .white : Theme.ink)
                            .frame(width: 38, height: 38)
                            .background {
                                if isOn { Circle().fill(Theme.accent) }
                                else if d == 1 { Circle().stroke(Theme.accent.opacity(0.4), lineWidth: 1.2) }
                            }
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("每月 \(d) 日" + (d == 1 ? "，自然月" : ""))
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
        .padding(20)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.paper.ignoresSafeArea())
        .presentationDetents([.height(400)])
        .animation(.snappy, value: hover)
    }
}
