import SwiftUI
import UIKit
import SwiftData

/// 分类图标：Phosphor Icons 双色风格（MIT，见 Licenses/Phosphor-Icons-MIT.txt）。
/// LedgerCategory.icon 存的是图标名（如 "coffee"），资源名为 "ph-<名字>"
enum CategoryIcons {
    static let fallback = "tag"

    // 可选图标的分组见 CategoryIconGroups.swift

    /// 旧版本存的是 emoji，启动时换成对应图标名
    static let legacyEmoji: [String: String] = [
        "🍜": "bowl-food", "🍱": "fork-knife", "🧋": "coffee", "☕️": "coffee", "☕": "coffee", "🍺": "beer-stein",
        "🍰": "cake", "🚇": "train", "🚕": "taxi", "✈️": "airplane-tilt", "⛽️": "gas-pump", "⛽": "gas-pump",
        "🛍️": "shopping-bag", "🛍": "shopping-bag", "👗": "dress", "💄": "sparkle", "🧻": "toilet-paper",
        "🏠": "house", "💡": "lightbulb", "📱": "device-mobile", "💻": "laptop", "🎮": "game-controller",
        "🎬": "film-slate", "🎤": "microphone-stage", "📚": "book-open", "✏️": "pencil-simple", "💊": "pill",
        "🏥": "first-aid", "🏋️": "barbell", "🎁": "gift", "🧧": "envelope-simple", "🐱": "cat", "🐶": "dog",
        "👶": "baby", "🌷": "flower-tulip", "💰": "money", "📈": "chart-line-up", "💼": "briefcase",
        "✨": "sparkle", "💳": "credit-card", "🏦": "bank", "🚗": "car", "🅿️": "letter-circle-p", "🅿": "letter-circle-p", "📦": "package", "📌": "tag",
    ]

    static func migrateLegacy(in context: ModelContext) {
        let all = (try? context.fetch(FetchDescriptor<LedgerCategory>())) ?? []
        for c in all where UIImage(named: "ph-" + c.icon) == nil {
            c.icon = legacyEmoji[c.icon] ?? fallback
        }
    }

    static func assetName(_ icon: String) -> String {
        UIImage(named: "ph-" + icon) == nil ? "ph-" + fallback : "ph-" + icon
    }
}

extension Theme {
    /// 分类色是浅色，画线条时压深一点保证对比度
    static func deep(_ hex: String) -> Color {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        let mix = { (c: UInt64, ink: Double) in Double(c) / 255 * 0.6 + ink * 0.4 }
        return Color(red: mix((v >> 16) & 0xFF, 0x3A / 255.0),
                     green: mix((v >> 8) & 0xFF, 0x36 / 255.0),
                     blue: mix(v & 0xFF, 0x31 / 255.0))
    }

    static let uncategorizedHex = "#B8B0A2"
}

/// 圆底 + 分类色图标
struct CategoryIcon: View {
    let icon: String
    let colorHex: String
    var size: CGFloat = 36
    var selected = false

    init(_ category: LedgerCategory?, size: CGFloat = 36, selected: Bool = false) {
        self.icon = category?.icon ?? CategoryIcons.fallback
        self.colorHex = category?.colorHex ?? Theme.uncategorizedHex
        self.size = size
        self.selected = selected
    }

    init(icon: String, colorHex: String, size: CGFloat = 36, selected: Bool = false) {
        self.icon = icon
        self.colorHex = colorHex
        self.size = size
        self.selected = selected
    }

    var body: some View {
        PhosphorImage(icon, size: size * 0.58)
            .foregroundStyle(Theme.deep(colorHex))
            .frame(width: size, height: size)
            .background(Color(hex: colorHex).opacity(selected ? 0.5 : 0.22), in: Circle())
            .overlay(Circle().stroke(Theme.deep(colorHex), lineWidth: selected ? 2 : 0))
    }
}

/// 单独的 Phosphor 图标（预算页插图、提示等）
struct PhosphorImage: View {
    let icon: String
    let size: CGFloat

    init(_ icon: String, size: CGFloat) {
        self.icon = icon
        self.size = size
    }

    var body: some View {
        Image(CategoryIcons.assetName(icon))
            .resizable()
            .renderingMode(.template)
            .scaledToFit()
            .frame(width: size, height: size)
    }
}
