import SwiftUI
import UIKit
import Vision
import CryptoKit

/// 一批待确认的账目（来自多张图片 / 一张账单截图里的多笔）
struct DraftBatch: Identifiable {
    let id = UUID()
    var drafts: [Draft]
}

/// 识别结果的统一出口：一笔 → 直接打开「记一笔」；多笔 → 进入批量确认
@Observable
final class ImportCenter {
    var single: Draft?
    var batch: DraftBatch?
    var message: String?
    var busy = false

    private static let clipboardKey = "lastClipboardChangeCount"
    private static let clipboardTextKey = "lastClipboardTextDigest"
    static let clipboardEnabledKey = "clipboardDetectEnabled"

    func present(_ drafts: [Draft], emptyMessage: String) {
        switch drafts.count {
        case 0: message = emptyMessage.isEmpty ? nil : emptyMessage
        case 1: single = drafts[0]
        default: batch = DraftBatch(drafts: drafts)
        }
    }

    // MARK: 剪贴板

    /// 自动读取失败时（用户拒绝了「允许粘贴」，或系统没能弹出确认），在顶部提示用系统粘贴按钮手动识别
    var clipboardHint = false
    /// 顶部短提示（3 秒自动消失），用于「读到了但没认出金额」这类不需要用户操作的反馈
    var toast: String?

    /// 回到前台时调用：剪贴板内容变过就读一次文字，交给提取器找金额。
    /// 不能用 detectedPatterns(.number) 预判：它只在「整段剪贴板就是一个数字」时才命中，
    /// 「微信支付 ¥25.80 …」这种真实文字会被它判成没有数字。
    /// 读取时 iOS 会弹「允许粘贴」；在 设置 → 纸上账本 → 从其他 App 粘贴 选「允许」后不再弹。
    ///
    /// 去重分两层：
    /// - changeCount 没变 → 根本不读（读一次就可能弹「允许粘贴」）。
    /// - changeCount 变了不代表内容变了：输入法的剪贴板功能、通用剪贴板同步会把同一段文字重新写入，
    ///   changeCount 每次 +1。所以读到文字后再比对内容指纹，同一段文字只弹一次「记一笔」。
    func checkClipboard(isBusyElsewhere: Bool, board: UIPasteboard = .general, defaults: UserDefaults = .standard) {
        let enabled = defaults.object(forKey: Self.clipboardEnabledKey) as? Bool ?? true
        let count = board.changeCount
        guard enabled, !isBusyElsewhere, board.hasStrings,
              count != defaults.integer(forKey: Self.clipboardKey) else { return }
        defaults.set(count, forKey: Self.clipboardKey)
        guard let text = board.string else {
            clipboardHint = true
            return
        }
        // 只存指纹，不把剪贴板原文留在本机
        let digest = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        guard digest != defaults.string(forKey: Self.clipboardTextKey) else { return }
        defaults.set(digest, forKey: Self.clipboardTextKey)
        handlePasted(text, silent: true)
    }

    /// silent：自动读取时。文字里一个数字都没有就不打扰；有数字却没认出金额，要告诉用户，否则看起来像「没反应」
    func handlePasted(_ text: String, silent: Bool) {
        clipboardHint = false
        let drafts = Extractor.drafts(fromText: text)
        if drafts.isEmpty {
            if !silent || text.contains(where: \.isNumber) {
                toast = "剪贴板里没认出金额，可以手动记一笔"
            }
            return
        }
        present(drafts, emptyMessage: "")
    }

    // MARK: 图片

    func recognize(images: [UIImage]) {
        guard !images.isEmpty else { return }
        busy = true
        Task.detached(priority: .userInitiated) {
            var drafts: [Draft] = []
            for image in images {
                let lines = OCR.lines(in: image)
                drafts += Extractor.drafts(fromLines: lines)
            }
            let result = drafts
            await MainActor.run {
                self.busy = false
                self.present(result, emptyMessage: "没有在图片里找到金额，换一张清楚点的试试")
            }
        }
    }
}

enum OCR {
    /// 识别图片文字，按行返回：同一行左右分开的文字块（如商户名和金额）会拼成一行
    static func lines(in image: UIImage) -> [String] {
        guard let cg = image.cgImage else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: cg, orientation: image.cgOrientation)
        do { try handler.perform([request]) } catch { return [] }

        let blocks = (request.results ?? []).compactMap { obs -> (CGRect, String)? in
            guard let text = obs.topCandidates(1).first?.string else { return nil }
            return (obs.boundingBox, text)
        }
        // Vision 坐标原点在左下；按 y 从上到下排，中心高度差小于半个字高的算同一行
        let sorted = blocks.sorted { $0.0.midY > $1.0.midY }
        var rows: [[(CGRect, String)]] = []
        for b in sorted {
            if let last = rows.last?.first, abs(last.0.midY - b.0.midY) < min(last.0.height, b.0.height) / 2 {
                rows[rows.count - 1].append(b)
            } else {
                rows.append([b])
            }
        }
        return rows.map { row in row.sorted { $0.0.minX < $1.0.minX }.map(\.1).joined(separator: "  ") }
    }
}

private extension UIImage {
    var cgOrientation: CGImagePropertyOrientation {
        switch imageOrientation {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }
}
