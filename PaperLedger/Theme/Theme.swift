import SwiftUI

enum Theme {
    static let desk = Color(hex: "#E9DFC9")
    static let paper = Color(hex: "#FBF6EA")
    static let paperLine = Color(hex: "#E6DCC6")
    static let ink = Color(hex: "#3A3631")
    static let inkSoft = Color(hex: "#3A3631").opacity(0.55)
    static let accent = Color(hex: "#D9785F")
    static let expense = Color(hex: "#C8553D")
    static let income = Color(hex: "#4F8A5B")

    /// 手写体：数字和拉丁字母用 Noteworthy；Noteworthy 没有汉字，汉字经回落链交给霞鹜文楷
    static func hand(_ size: CGFloat) -> Font { Font(uiHand(size)) }
    static func handBold(_ size: CGFloat) -> Font { Font(uiHand(size, bold: true)) }

    static let cjkRegular = "LXGWWenKaiLite-Regular"
    static let cjkMedium = "LXGWWenKaiLite-Medium"

    private static var fontCache: [String: UIFont] = [:]

    /// 笔触专用字体（毛笔、钢笔等）；字库里缺的字回落到霞鹜文楷
    static func uiNamed(_ name: String, _ size: CGFloat) -> UIFont {
        let key = "\(name)-\(size)"
        if let cached = fontCache[key] { return cached }
        let descriptor = UIFontDescriptor(fontAttributes: [
            .name: name,
            .cascadeList: [UIFontDescriptor(fontAttributes: [.name: cjkRegular])],
        ])
        let font = UIFont(descriptor: descriptor, size: size)
        fontCache[key] = font
        return font
    }

    static func uiHand(_ size: CGFloat, bold: Bool = false) -> UIFont {
        let key = "\(bold)-\(size)"
        if let cached = fontCache[key] { return cached }
        let cjk = UIFontDescriptor(fontAttributes: [.name: bold ? cjkMedium : cjkRegular])
        let descriptor = UIFontDescriptor(fontAttributes: [
            .name: bold ? "Noteworthy-Bold" : "Noteworthy-Light",
            .cascadeList: [cjk],
        ])
        let font = UIFont(descriptor: descriptor, size: size)
        fontCache[key] = font
        return font
    }

    /// 系统控件（导航标题、导航栏按钮）里的中文也用文楷；分段切换已换成自绘的 PaperSegmented
    static func applyAppearance() {
        let title = UIFont(name: cjkMedium, size: 17) ?? .systemFont(ofSize: 17, weight: .semibold)
        let large = UIFont(name: cjkMedium, size: 32) ?? .systemFont(ofSize: 32, weight: .bold)
        let nav = UINavigationBar.appearance()
        nav.titleTextAttributes = [.font: title]
        nav.largeTitleTextAttributes = [.font: large]

        let barButton = UIFont(name: cjkRegular, size: 17) ?? .systemFont(ofSize: 17)
        for state in [UIControl.State.normal, .highlighted, .disabled] {
            UIBarButtonItem.appearance().setTitleTextAttributes([.font: barButton], for: state)
        }

    }

    static func color(for kind: EntryKind) -> Color { kind == .expense ? expense : income }

    static let palette = ["#E8A87C", "#C9A27E", "#7FA7C9", "#E5989B", "#A7C4A0", "#B5A0C9",
                          "#F2C46D", "#8CC7C0", "#9DB4E0", "#F0A6CA", "#D4B483", "#B8B0A2",
                          "#7FB77E", "#E07A5F", "#81B29A", "#F2CC8F"]
    /// 账目卡片可选底色（去掉和纸面太接近的灰米色）
    static let cardPalette = palette.filter { $0 != "#B8B0A2" }
}

extension Color {
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255)
    }
}

// MARK: - 卡片

struct PaperCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.paper, in: RoundedRectangle(cornerRadius: 16))
            .shadow(color: .black.opacity(0.06), radius: 3, x: 0, y: 2)
    }
}

extension View {
    func paperCard() -> some View { modifier(PaperCard()) }
}

// MARK: - 账期切换

extension View {
    /// 统计 / 预算页顶部的账期切换固定在上方，内容在它下面滚动
    func pinnedPeriodHeader(_ period: Binding<Period>) -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            PeriodSwitcher(period: period)
                .padding([.horizontal, .top])
                // 和下面的内容留点空：不留的话第一张卡片贴着「xxxx年x月账期」那行
                .padding(.bottom, 10)
                .background(Theme.desk)
        }
    }
}

struct PeriodSwitcher: View {
    @Binding var period: Period

    var body: some View {
        HStack {
            Button { period = period.shifted(-1) } label: {
                DoodleIcon(.chevronLeft, size: 18).padding(8)
            }
            Spacer()
            VStack(spacing: 0) {
                Text(period.title).font(Theme.handBold(22))
                if let sub = period.subtitle {
                    Text(sub).font(Theme.hand(12)).foregroundStyle(Theme.inkSoft)
                }
            }
            Spacer()
            Button { period = period.shifted(1) } label: {
                DoodleIcon(.chevronRight, size: 18).padding(8)
            }
        }
        .foregroundStyle(Theme.ink)
    }
}
