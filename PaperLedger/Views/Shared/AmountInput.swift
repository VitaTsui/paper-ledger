import SwiftUI

extension Money {
    /// 系统数字键盘输入的规整：只留数字和一个小数点，最多两位小数、整数最多 8 位（逗号当小数点）
    static func sanitizeInput(_ raw: String) -> String {
        var out = ""
        var seenDot = false
        var decimals = 0, integers = 0
        for ch in raw.replacingOccurrences(of: ",", with: ".") {
            if ch == "." {
                guard !seenDot else { continue }
                seenDot = true
                out += out.isEmpty ? "0." : "."
            } else if ch.isASCII, ch.isNumber {
                if seenDot {
                    guard decimals < 2 else { continue }
                    decimals += 1
                } else {
                    guard integers < 8 else { continue }
                    if out == "0" { out = "" ; integers = 0 } // 去掉前导 0
                    integers += 1
                }
                out.append(ch)
            }
        }
        return out
    }
}

/// 金额输入框的选中样式：选中时主题色圆角描边 + 淡色底；没选中时只有一条下划线
struct AmountFieldStyle: ViewModifier {
    let focused: Bool
    var tint: Color = Theme.accent

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background {
                RoundedRectangle(cornerRadius: 12)
                    .fill(focused ? tint.opacity(0.08) : .clear)
            }
            .overlay {
                if focused {
                    RoundedRectangle(cornerRadius: 12).stroke(tint, lineWidth: 2)
                } else {
                    VStack { Spacer(); Rectangle().fill(Theme.paperLine).frame(height: 1.5) }
                }
            }
            .animation(.snappy(duration: 0.18), value: focused)
    }
}

extension View {
    func amountFieldStyle(focused: Bool, tint: Color = Theme.accent) -> some View {
        modifier(AmountFieldStyle(focused: focused, tint: tint))
    }
}

/// 数字键盘上方的「完成」条。数字键盘没有回车键；系统的 ToolbarItemGroup(placement: .keyboard)
/// 在当前 iOS 的弹出页里不显示，所以用 safeAreaInset 自己放一条（底部安全区会自动让开键盘，正好贴在键盘上方）
struct KeyboardDoneBar: View {
    var title = "完成"
    var enabled = true
    let action: () -> Void

    var body: some View {
        HStack {
            Spacer()
            Button(action: action) {
                Text(title).font(Theme.handBold(16))
                    .foregroundStyle(enabled ? Theme.accent : Theme.inkSoft)
                    .padding(.horizontal, 16).padding(.vertical, 8)
            }
            .disabled(!enabled)
            .accessibilityIdentifier("keyboardDone")
        }
        .padding(.horizontal, 8)
        .background(Theme.desk)
        .overlay(alignment: .top) { Rectangle().fill(Theme.paperLine).frame(height: 1) }
    }
}
