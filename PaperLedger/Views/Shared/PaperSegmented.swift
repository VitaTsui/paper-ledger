import SwiftUI

/// 自绘分段切换：米色胶囊底，选中项是彩色实心胶囊 + 白色文楷，切换时选中块滑过去。
/// 替代系统 Picker(.segmented)，全 App 的分段切换都用它
struct PaperSegmented<Value: Hashable>: View {
    struct Option: Identifiable {
        let value: Value
        let title: String
        var id: Value { value }
    }

    @Binding var selection: Value
    let options: [Option]
    /// 选中块的颜色，默认主题色；收支切换用红 / 绿
    var color: (Value) -> Color = { _ in Theme.accent }
    var fontSize: CGFloat = 15
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options) { o in
                let isOn = o.value == selection
                Button {
                    withAnimation(.snappy(duration: 0.22)) { selection = o.value }
                } label: {
                    Text(o.title)
                        .font(Theme.handBold(fontSize))
                        .foregroundStyle(isOn ? .white : Theme.ink)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background {
                            if isOn {
                                Capsule().fill(color(o.value)).matchedGeometryEffect(id: "pill", in: ns)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("segment-\(o.title)")
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Theme.desk, in: Capsule())
    }
}

extension PaperSegmented where Value: CaseIterable, Value.AllCases: RandomAccessCollection {
    init(selection: Binding<Value>, title: @escaping (Value) -> String,
         color: @escaping (Value) -> Color = { _ in Theme.accent }, fontSize: CGFloat = 15) {
        self.init(selection: selection, options: Value.allCases.map { Option(value: $0, title: title($0)) },
                  color: color, fontSize: fontSize)
    }
}
