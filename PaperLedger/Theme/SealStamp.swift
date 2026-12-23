import SwiftUI

/// 篆刻印章：阳刻（朱文，红字红框、字以外刻掉）和阴刻（白文，整块红底、字刻掉成白）。
/// 4 个字排成 2×2，按传统从右列读起（右上、右下、左上、左下）；2 个字竖排成长方章；1 个字阳刻圆章、阴刻方章。
/// 字体 PaperLedgerSeal 是思源宋体（Noto Serif SC，OFL）800 字重、只留印章用到的字的子集，见 Fonts/OFL-NotoSerifSC.txt
struct SealStampView: View {
    let text: String
    let colorHex: String
    /// true = 阴刻（白文）
    let intaglio: Bool

    var body: some View {
        let color = Color(hex: colorHex)
        let chars = text.map(String.init)
        let unit: CGFloat = 23
        Group {
            switch chars.count {
            case 4:
                face(color, shape: RoundedRectangle(cornerRadius: 3), size: CGSize(width: unit * 2 + 14, height: unit * 2 + 14)) {
                    HStack(spacing: 1) {
                        column([chars[2], chars[3]], unit)
                        column([chars[0], chars[1]], unit)
                    }
                }
            case 2:
                face(color, shape: RoundedRectangle(cornerRadius: 3), size: CGSize(width: unit + 14, height: unit * 2 + 14)) {
                    column(chars, unit)
                }
            default:
                if intaglio {
                    face(color, shape: RoundedRectangle(cornerRadius: 3), size: CGSize(width: 46, height: 46)) {
                        glyph(text, 30)
                    }
                } else {
                    face(color, shape: Circle(), size: CGSize(width: 50, height: 50)) {
                        glyph(text, 28)
                    }
                }
            }
        }
        // 石头印面压在纸上：边缘、笔画都有点崩
        .mask(Image(uiImage: GrainTexture.seal).resizable(resizingMode: .tile))
        .opacity(0.9)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(intaglio ? "阴刻" : "阳刻")印章\(text)")
    }

    private func column(_ cs: [String], _ unit: CGFloat) -> some View {
        VStack(spacing: 1) {
            ForEach(Array(cs.enumerated()), id: \.offset) { _, c in glyph(c, unit) }
        }
    }

    private func glyph(_ c: String, _ size: CGFloat) -> some View {
        Text(c)
            .font(.custom("PaperLedgerSeal-Regular", size: size))
            .frame(width: size, height: size)
    }

    /// 阳刻：字和边框是红的，其余透明；阴刻：整块红，字镂空
    @ViewBuilder
    private func face<S: InsettableShape, C: View>(_ color: Color, shape: S, size: CGSize,
                                                    @ViewBuilder content: () -> C) -> some View {
        if intaglio {
            shape.fill(color)
                .frame(width: size.width, height: size.height)
                .overlay(content().foregroundStyle(.black).blendMode(.destinationOut))
                .compositingGroup()
        } else {
            content()
                .foregroundStyle(color)
                .frame(width: size.width, height: size.height)
                .overlay(shape.strokeBorder(color, lineWidth: 3))
        }
    }
}
