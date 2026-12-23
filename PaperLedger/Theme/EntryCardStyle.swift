import SwiftUI

/// 账目卡片的样式。存在 PageItem.variant 里（每张卡片各自一种）；空字符串 = 便签（老数据）
enum CardStyle: String, CaseIterable, Identifiable {
    case note, receipt, ticket, tag, clip, sticker

    var id: String { rawValue }
    var title: String {
        switch self {
        case .note: "便签"
        case .receipt: "小票"
        case .ticket: "票根"
        case .tag: "吊牌"
        case .clip: "回形针"
        case .sticker: "贴纸"
        }
    }

    init(variant: String) { self = CardStyle(rawValue: variant) ?? .note }

    /// 新记的账用哪种样式（在样式面板里勾「新记的账也用这个」）
    static let defaultKey = "defaultCardStyle"
    static var defaultForNew: CardStyle {
        CardStyle(variant: UserDefaults.standard.string(forKey: defaultKey) ?? "")
    }
}

/// 票根：在 notchX 处上下各挖一个半圆缺口（撕票的打孔线）
struct CardTicketShape: Shape {
    var notchX: CGFloat
    var radius: CGFloat = 6

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: notchX - radius, y: r.minY))
        // 上缺口：往里凹的半圆（y 向下，sin 为正就是往卡片里）
        for i in 0...16 {
            let t = Double.pi - Double.pi * Double(i) / 16
            p.addLine(to: CGPoint(x: notchX + radius * cos(t), y: r.minY + radius * sin(t)))
        }
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: notchX + radius, y: r.maxY))
        for i in 0...16 {
            let t = -Double.pi * Double(i) / 16
            p.addLine(to: CGPoint(x: notchX + radius * cos(t), y: r.maxY + radius * sin(t)))
        }
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// 吊牌：左边是尖头
struct CardTagShape: Shape {
    var point: CGFloat = 16
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c: CGFloat = 4
        p.move(to: CGPoint(x: r.minX + point, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - c, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + c), control: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - c))
        p.addQuadCurve(to: CGPoint(x: r.maxX - c, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + point, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.midY))
        p.closeSubpath()
        return p
    }
}

/// 回形针：两圈套在一起的长圆环
struct PaperClip: View {
    var body: some View {
        ZStack(alignment: .top) {
            Capsule().stroke(Color(hex: "#9AA0A6"), lineWidth: 1.8)
                .frame(width: 11, height: 34)
            Capsule().stroke(Color(hex: "#9AA0A6"), lineWidth: 1.8)
                .frame(width: 5.5, height: 22)
                .padding(.top, 4)
        }
        .frame(width: 11, height: 34)
        .shadow(color: .black.opacity(0.15), radius: 0.6, x: 0.6, y: 0.8)
    }
}

/// 横线信纸的底纹
struct RuledLines: View {
    var body: some View {
        Canvas { ctx, size in
            var y: CGFloat = 26
            while y < size.height - 2 {
                ctx.stroke(Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) },
                           with: .color(Color(hex: "#9DB4E0").opacity(0.45)), lineWidth: 0.7)
                y += 13
            }
            ctx.stroke(Path { $0.move(to: CGPoint(x: 9, y: 0)); $0.addLine(to: CGPoint(x: 9, y: size.height)) },
                       with: .color(Color(hex: "#E5989B").opacity(0.55)), lineWidth: 0.8)
        }
    }
}

/// 选中账目卡片后点「样式」：换这张卡片的样子
struct CardStyleSheet: View {
    let item: PageItem
    @Environment(\.dismiss) private var dismiss
    @AppStorage(CardStyle.defaultKey) private var defaultRaw = ""
    @State private var forNew = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("卡片样式").font(Theme.handBold(17)).foregroundStyle(Theme.ink)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach(CardStyle.allCases) { s in
                    let isOn = s == CardStyle(variant: item.variant)
                    Button {
                        item.variant = s.rawValue
                        if forNew { defaultRaw = s.rawValue }
                        dismiss()
                    } label: {
                        VStack(spacing: 4) {
                            Group {
                                if let entry = item.entry { EntryCard(entry: entry, style: s) }
                            }
                            .scaleEffect(0.66)
                            .frame(width: 104, height: 92)
                            .background(Theme.paper, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12)
                                .stroke(isOn ? Theme.accent : Theme.paperLine, lineWidth: isOn ? 2.5 : 1))
                            Text(s.title).font(Theme.hand(12)).foregroundStyle(Theme.ink)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("卡片样式\(s.title)")
                    .accessibilityValue(isOn ? "当前" : "")
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            Button {
                forNew.toggle()
                // 勾上时把当前这张的样式也记成默认
                if forNew { defaultRaw = CardStyle(variant: item.variant).rawValue }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: forNew ? "checkmark.square.fill" : "square")
                        .foregroundStyle(forNew ? Theme.accent : Theme.inkSoft)
                    Text("新记的账也用这个样式").font(Theme.hand(14)).foregroundStyle(Theme.ink)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("新记的账也用这个样式")
            .accessibilityAddTraits(forNew ? .isSelected : [])
            Spacer(minLength: 0)
        }
        .padding(20)
        .background(Theme.desk.ignoresSafeArea())
        .presentationDetents([.height(340)])
        .onAppear { forNew = defaultRaw == CardStyle(variant: item.variant).rawValue && !defaultRaw.isEmpty }
    }
}
