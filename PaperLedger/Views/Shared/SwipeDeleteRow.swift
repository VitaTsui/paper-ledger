import SwiftUI

/// 列表行的左滑删除（替代系统样式）：整行纸面跟手左移，露出手绘垃圾桶的「删除」。
/// 同一列表同时只展开一行（openID 由列表持有）；点展开的行或右滑就收回
struct SwipeDeleteRow<Content: View>: View {
    let id: AnyHashable
    @Binding var openID: AnyHashable?
    let onDelete: () -> Void
    @ViewBuilder let content: Content

    @State private var drag: CGFloat = 0
    private let actionWidth: CGFloat = 84

    private var isOpen: Bool { openID == id }
    private var offset: CGFloat {
        let base: CGFloat = isOpen ? -actionWidth : 0
        return min(0, max(-actionWidth * 1.25, base + drag))
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            // 只在滑开（或正在滑）时才放出删除按钮：一直放着只是透明的话，读屏会读到每一行都有个看不见的「删除」
            if offset < -6 {
            Button {
                onDelete()
            } label: {
                VStack(spacing: 3) {
                    DoodleIcon(.trash, size: 20, weight: 2)
                    Text("删除").font(Theme.handBold(13))
                }
                .foregroundStyle(.white)
                .frame(width: actionWidth - 14)
                .frame(maxHeight: .infinity)
                .background(Color(hex: "#E07A5F"), in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .padding(.vertical, 6)
            .padding(.trailing, 8)
            .accessibilityLabel("删除")
            .transition(.opacity)
            }

            content
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.paper)
                .overlay {
                    // 展开时点这一行只负责收回，不触发行本身的点击
                    if isOpen {
                        Color.clear.contentShape(Rectangle())
                            .onTapGesture { openID = nil }
                    }
                }
                .offset(x: offset)
                // 只认横向拖动：竖向的滑动直接交给列表滚动（见 HorizontalPan）
                .gesture(HorizontalPan { x in
                    drag = x
                } onEnded: { x, v in
                    let final = (isOpen ? -actionWidth : 0) + x + v * 0.1
                    withAnimation(.snappy(duration: 0.25)) {
                        drag = 0
                        if final < -actionWidth / 2 { openID = id } else if isOpen { openID = nil }
                    }
                })
        }
        .animation(.snappy(duration: 0.25), value: isOpen)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Theme.paper)
    }
}
