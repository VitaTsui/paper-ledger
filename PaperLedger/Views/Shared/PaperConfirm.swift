import SwiftUI

/// 纸质风格的确认框（替代系统 confirmationDialog）：压暗背景 + 纸色卡片 + 文楷 + 主题色按钮
struct PaperConfirm: ViewModifier {
    @Binding var isPresented: Bool
    let title: String
    let message: String
    var confirmTitle = "删除"
    let onConfirm: () -> Void

    func body(content: Content) -> some View {
        content.overlay {
            if isPresented {
                ZStack {
                    Color.black.opacity(0.25).ignoresSafeArea()
                        .onTapGesture { isPresented = false }
                    VStack(spacing: 14) {
                        Text(title).font(Theme.handBold(18))
                        Text(message).font(Theme.hand(14)).foregroundStyle(Theme.inkSoft)
                            .multilineTextAlignment(.center)
                        HStack(spacing: 10) {
                            Button { isPresented = false } label: {
                                Text("取消").font(Theme.handBold(15)).foregroundStyle(Theme.ink)
                                    .frame(maxWidth: .infinity).frame(height: 42)
                                    .background(Theme.desk, in: RoundedRectangle(cornerRadius: 12))
                            }
                            .accessibilityIdentifier("paperConfirm.cancel")
                            Button {
                                // 先执行再关闭：调用方的 isPresented 常常是由「待删除的对象」派生的，
                                // 先关闭会把那个对象清成 nil，onConfirm 里就拿不到要删的东西
                                onConfirm()
                                isPresented = false
                            } label: {
                                Text(confirmTitle).font(Theme.handBold(15)).foregroundStyle(.white)
                                    .frame(maxWidth: .infinity).frame(height: 42)
                                    .background(Theme.expense, in: RoundedRectangle(cornerRadius: 12))
                            }
                            .accessibilityIdentifier("paperConfirm.confirm")
                        }
                        .buttonStyle(.plain)
                    }
                    .foregroundStyle(Theme.ink)
                    .padding(20)
                    .frame(maxWidth: 300)
                    .background(Theme.paper, in: RoundedRectangle(cornerRadius: 18))
                    .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
                }
                .accessibilityAddTraits(.isModal)
            }
        }
        .animation(.snappy(duration: 0.2), value: isPresented)
    }
}

extension View {
    func paperConfirm(_ isPresented: Binding<Bool>, title: String, message: String,
                      confirmTitle: String = "删除", onConfirm: @escaping () -> Void) -> some View {
        modifier(PaperConfirm(isPresented: isPresented, title: title, message: message,
                              confirmTitle: confirmTitle, onConfirm: onConfirm))
    }
}

/// 纸质风格的操作菜单（替代系统 confirmationDialog 的动作列表）：同一套压暗背景 + 纸色卡片，按钮竖排，最后是取消
struct PaperAction: Identifiable {
    let id = UUID()
    let title: String
    var destructive = false
    let action: () -> Void
}

struct PaperActions: ViewModifier {
    @Binding var isPresented: Bool
    let title: String
    let actions: [PaperAction]

    func body(content: Content) -> some View {
        content.overlay {
            if isPresented {
                ZStack {
                    Color.black.opacity(0.25).ignoresSafeArea()
                        .onTapGesture { isPresented = false }
                    VStack(spacing: 10) {
                        Text(title).font(Theme.handBold(18)).padding(.bottom, 4)
                        ForEach(actions) { a in
                            Button {
                                a.action()
                                isPresented = false
                            } label: {
                                Text(a.title).font(Theme.handBold(15))
                                    .foregroundStyle(a.destructive ? .white : Theme.ink)
                                    .frame(maxWidth: .infinity).frame(height: 42)
                                    .background(a.destructive ? Theme.expense : Theme.desk, in: RoundedRectangle(cornerRadius: 12))
                            }
                        }
                        Button { isPresented = false } label: {
                            Text("取消").font(Theme.hand(15)).foregroundStyle(Theme.inkSoft)
                                .frame(maxWidth: .infinity).frame(height: 36)
                        }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.ink)
                    .padding(20)
                    .frame(maxWidth: 300)
                    .background(Theme.paper, in: RoundedRectangle(cornerRadius: 18))
                    .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
                }
                .accessibilityAddTraits(.isModal)
            }
        }
        .animation(.snappy(duration: 0.2), value: isPresented)
    }
}

extension View {
    func paperActions(_ isPresented: Binding<Bool>, title: String, actions: [PaperAction]) -> some View {
        modifier(PaperActions(isPresented: isPresented, title: title, actions: actions))
    }
}
