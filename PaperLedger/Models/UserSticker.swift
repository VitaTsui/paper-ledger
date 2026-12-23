import Foundation
import SwiftUI
import SwiftData
import UIKit
import Vision
import CoreImage

/// 用户自己做的图片贴纸：照片里抠出的主体（已加白边和阴影），或整张照片做成的拍立得。
/// 存进「我的贴纸」，可以重复贴；页面上的 PageItem(kind: .image) 用 uid 引用它
@Model
final class UserSticker {
    var uid: UUID = UUID()
    @Attribute(.externalStorage) var png: Data = Data()
    var styleRaw: String = UserStickerStyle.cutout.rawValue
    var createdAt: Date = Date.now
    /// 原照片（转正、最长边 2048 的 JPEG），用来事后重新选主体、改白边、换成拍立得。
    /// 这个字段加上之前做的贴纸没有原图，不能再编辑
    @Attribute(.externalStorage) var source: Data?
    /// 抠图时选中的主体编号、白边宽度（CutoutBorder.rawValue），编辑时恢复成当时的选择
    var subjects: [Int] = []
    var borderRaw: String = ""
    /// 裁剪框 [x, y, w, h]（0...1，相对于抠出的主体图 / 整张照片）；空 = 不裁剪。原图、拍立得也用
    var crop: [Double] = []
    /// 抠图贴纸：裁好、不带白边的主体（透明 PNG）。白边在显示时按屏幕上的固定粗细现画，
    /// 贴纸放大缩小时白边不跟着变粗变细（烤进图里的话会跟着缩放）
    @Attribute(.externalStorage) var art: Data?
    /// 拍立得底部的字和对齐方式（CaptionAlign.rawValue）
    var caption: String = ""
    var captionAlign: String = CaptionAlign.center.rawValue
    /// 拍立得成品图（字是画进图里的）是哪一版画法画的；画法改了（比如换字体）启动时按这个重画老的
    var bakeVersion: Int = 0
    /// 抠主体前框选的范围 [x, y, w, h]（0...1，相对于原照片）；空 = 整张。
    /// 主体编号 subjects 是在这块范围里找的，编辑时要先按它裁好再找，编号才对得上
    var region: [Double] = []
    /// 原图 / 拍立得的圆角（StickerCorner.rawValue）；空 = 无
    var cornerRaw: String = ""

    var style: UserStickerStyle { UserStickerStyle(rawValue: styleRaw) ?? .cutout }

    init(png: Data, style: UserStickerStyle) {
        self.png = png
        self.styleRaw = style.rawValue
    }
}

/// 抠图贴纸的白边宽度（占主体最长边的比例）
enum CutoutBorder: String, CaseIterable, Identifiable {
    case none, thin, medium, thick
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return "无"
        case .thin: return "细"
        case .medium: return "中"
        case .thick: return "粗"
        }
    }
    /// 贴在页面上时白边的粗细（屏幕上的点数，不随贴纸缩放变化）
    var points: CGFloat {
        switch self {
        case .none: return 0
        case .thin: return 3
        case .medium: return 5
        case .thick: return 8
        }
    }
    var ratio: CGFloat {
        switch self {
        case .none: return 0
        case .thin: return 0.025
        case .medium: return 0.045
        case .thick: return 0.075
        }
    }
}

/// 原图贴纸 / 拍立得的圆角（占短边的比例）
enum StickerCorner: String, CaseIterable, Identifiable {
    case none, small, medium, large
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return "无"
        case .small: return "小"
        case .medium: return "中"
        case .large: return "大"
        }
    }
    var ratio: CGFloat {
        switch self {
        case .none: return 0
        case .small: return 0.05
        case .medium: return 0.1
        case .large: return 0.18
        }
    }
}

enum UserStickerStyle: String {
    case cutout  // 抠出的主体 + 白色模切边
    case photo   // 整张照片 + 白色模切边（和主体同一种白边）
    case polaroid // 整张照片 + 拍立得相框
}

/// 拍立得 / 明信片下边文字的对齐
enum CaptionAlign: String, CaseIterable {
    case leading, center, trailing
    var title: String {
        switch self {
        case .leading: return "左对齐"
        case .center: return "居中"
        case .trailing: return "右对齐"
        }
    }
    var symbol: String {
        switch self {
        case .leading: return "text.alignleft"
        case .center: return "text.aligncenter"
        case .trailing: return "text.alignright"
        }
    }
    var textAlignment: TextAlignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}

// MARK: - 抠主体（iOS 17 起，和相册「长按提取主体」是同一能力；模拟器上不可用）

enum SubjectLifter {
    struct Analysis {
        let image: CGImage
        let observation: VNInstanceMaskObservation
        let handler: VNImageRequestHandler
        var instances: IndexSet { observation.allInstances }
    }

    /// 这台设备能不能抠主体。能跑 iOS 18 的真机都支持（A12 起），只有模拟器不行。
    /// 打开做贴纸页时就要知道：等分析失败才去掉「主体」选项的话，选项条会在手指点下去的那一刻重排，点击丢掉
    static let isSupported: Bool = {
        #if targetEnvironment(simulator)
        return false
        #else
        return true
        #endif
    }()

    enum LiftError: LocalizedError {
        case unsupported, noSubject
        var errorDescription: String? {
            switch self {
            case .unsupported: return "这台设备不支持抠主体（模拟器不支持，真机 iOS 17 起可用）"
            case .noSubject: return "没在这张照片里找到明显的主体"
            }
        }
    }

    /// 先把照片转正、缩到最长边 2048，再做主体分割
    static func analyze(_ photo: UIImage) throws -> Analysis {
        let image = normalized(photo, maxSide: 2048)
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image)
        do { try handler.perform([request]) } catch { throw LiftError.unsupported }
        guard let obs = request.results?.first, !obs.allInstances.isEmpty else { throw LiftError.noSubject }
        return Analysis(image: image, observation: obs, handler: handler)
    }

    /// 点在照片上的位置（0...1，左上原点）对应哪个主体；点在背景上返回 nil
    static func instance(at point: CGPoint, in a: Analysis) -> Int? {
        let mask = a.observation.instanceMask
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        let w = CVPixelBufferGetWidth(mask), h = CVPixelBufferGetHeight(mask)
        let x = min(max(Int(point.x * CGFloat(w)), 0), w - 1)
        let y = min(max(Int(point.y * CGFloat(h)), 0), h - 1)
        guard let base = CVPixelBufferGetBaseAddress(mask) else { return nil }
        let label = Int(base.load(fromByteOffset: y * CVPixelBufferGetBytesPerRow(mask) + x, as: UInt8.self))
        return label == 0 ? nil : label
    }

    /// 选中主体抠出来的图（透明背景）。cropped 为 false 时保持原图大小，用于在照片上高亮
    static func cutout(_ a: Analysis, instances: IndexSet, cropped: Bool) throws -> CGImage {
        let buffer = try a.observation.generateMaskedImage(ofInstances: instances, from: a.handler,
                                                          croppedToInstancesExtent: cropped)
        let ci = CIImage(cvPixelBuffer: buffer)
        guard let cg = CIContext().createCGImage(ci, from: ci.extent) else { throw LiftError.noSubject }
        return cg
    }

    /// 抠主体用的照片：框选了范围就只取那一块（主体编号按这块图算）
    static func region(_ photo: UIImage, _ r: [Double]) -> UIImage {
        guard r.count == 4 else { return photo }
        let rect = CGRect(x: r[0], y: r[1], width: r[2], height: r[3])
        guard !CropMath.isFull(rect) else { return photo }
        return UIImage(cgImage: StickerBaker.crop(normalized(photo, maxSide: 2048), rect))
    }

    static func normalized(_ photo: UIImage, maxSide: CGFloat) -> CGImage {
        let scale = min(1, maxSide / max(photo.size.width, photo.size.height))
        let size = CGSize(width: (photo.size.width * scale).rounded(), height: (photo.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            photo.draw(in: CGRect(origin: .zero, size: size))
        }.cgImage!
    }
}

// MARK: - 做成实物贴纸（和内置贴纸同一种白边 + 阴影）

enum StickerBaker {
    private static let cs = CGColorSpace(name: CGColorSpace.sRGB)!

    private static func context(_ w: Int, _ h: Int) -> CGContext {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }

    /// 抠出的主体 → 白色模切边 + 阴影。输出最长边约 600px
    static func diecut(_ art: CGImage, border style: CutoutBorder = .medium) -> CGImage {
        let maxArt: CGFloat = 520
        let s = min(1, maxArt / CGFloat(max(art.width, art.height)))
        let aw = CGFloat(art.width) * s, ah = CGFloat(art.height) * s
        let border = style == .none ? 0 : max(6, max(aw, ah) * style.ratio)
        let margin = border + 18
        let w = Int(aw + margin * 2), h = Int(ah + margin * 2)
        let full = CGRect(x: 0, y: 0, width: w, height: h)
        let artRect = CGRect(x: margin, y: margin + 3, width: aw, height: ah)

        let sil = context(w, h)
        sil.draw(art, in: artRect)
        sil.setBlendMode(.sourceIn)
        sil.setFillColor(CGColor(gray: 1, alpha: 1))
        sil.fill(full)
        let silImg = sil.makeImage()!

        let out = context(w, h)
        for r in [border, border * 0.66, border * 0.33] {
            for i in 0..<48 {
                let t = CGFloat(i) / 48 * 2 * .pi
                out.draw(silImg, in: full.offsetBy(dx: cos(t) * r, dy: sin(t) * r))
            }
        }
        out.draw(silImg, in: full)
        let outline = out.makeImage()!

        let ctx = context(w, h)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -5), blur: 9, color: CGColor(gray: 0, alpha: 0.28))
        ctx.draw(outline, in: full)
        ctx.restoreGState()
        ctx.draw(art, in: artRect)
        return ctx.makeImage()!
    }

    /// 主体的白色剪影（同尺寸，保留透明度），现画白边用
    static func silhouette(_ art: CGImage) -> CGImage {
        let ctx = context(art.width, art.height)
        let full = CGRect(x: 0, y: 0, width: art.width, height: art.height)
        ctx.draw(art, in: full)
        ctx.setBlendMode(.sourceIn)
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(full)
        return ctx.makeImage()!
    }

    /// 拍立得画法的版本：改了相框或字体就加一，老的拍立得会在启动时重画（UserStickerArtBackfill.rebakePolaroids）。
    /// 1 = 字用 Theme.uiHand（数字字母 Noteworthy、汉字文楷）
    static let polaroidVersion = 1

    /// 整张照片 → 拍立得（白相框，下边留宽，可以在下边写字）+ 阴影。输出最长边约 600px
    static func polaroid(_ photo: CGImage, caption: String = "", align: CaptionAlign = .center,
                         corner: StickerCorner = .none) -> CGImage {
        let maxPhoto: CGFloat = 480
        let s = min(1, maxPhoto / CGFloat(max(photo.width, photo.height)))
        let pw = CGFloat(photo.width) * s, ph = CGFloat(photo.height) * s
        let side = max(pw, ph) * 0.05, bottom = max(pw, ph) * 0.18, margin: CGFloat = 18
        let w = Int(pw + side * 2 + margin * 2), h = Int(ph + side + bottom + margin * 2)
        let frame = CGRect(x: margin, y: margin + 3, width: pw + side * 2, height: ph + side + bottom)
        let ctx = context(w, h)
        // 圆角：相框按短边的比例；里面的照片小一圈的圆角，和相框的弧度看着一致
        let fr = corner.ratio * min(frame.width, frame.height)
        let photoRect = CGRect(x: frame.minX + side, y: frame.minY + bottom, width: pw, height: ph)
        let pr = max(0, min(fr - side, min(pw, ph) / 2))
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -5), blur: 9, color: CGColor(gray: 0, alpha: 0.28))
        ctx.setFillColor(CGColor(red: 1, green: 0.995, blue: 0.98, alpha: 1))
        ctx.addPath(CGPath(roundedRect: frame, cornerWidth: fr, cornerHeight: fr, transform: nil))
        ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        if pr > 0 {
            ctx.addPath(CGPath(roundedRect: photoRect, cornerWidth: pr, cornerHeight: pr, transform: nil))
            ctx.clip()
        }
        ctx.draw(photo, in: photoRect)
        ctx.restoreGState()
        let text = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            // 下边白条（CG 坐标原点在左下）→ 翻成 UIKit 坐标写字；太长就缩小字号，一行放下。
            // 字体和 App 里其他手写字一样（数字字母 Noteworthy、汉字文楷）
            let strip = CGRect(x: frame.minX + side, y: CGFloat(h) - frame.minY - bottom, width: pw, height: bottom)
            var size = bottom * 0.42
            func attrs(_ s: CGFloat) -> [NSAttributedString.Key: Any] {
                [.font: Theme.uiHand(s),
                 .foregroundColor: UIColor(red: 0x3A / 255.0, green: 0x36 / 255.0, blue: 0x31 / 255.0, alpha: 1)]
            }
            while size > 8, (text as NSString).size(withAttributes: attrs(size)).width > strip.width { size -= 1 }
            let str = NSAttributedString(string: text, attributes: attrs(size))
            let ts = str.size()
            ctx.saveGState()
            ctx.translateBy(x: 0, y: CGFloat(h))
            ctx.scaleBy(x: 1, y: -1)
            UIGraphicsPushContext(ctx)
            let tw = min(ts.width, strip.width)
            let x: CGFloat = switch align {
            case .leading: strip.minX
            case .center: strip.midX - tw / 2
            case .trailing: strip.maxX - tw
            }
            str.draw(with: CGRect(x: x, y: strip.midY - ts.height / 2,
                                  width: strip.width, height: ts.height + 2),
                     options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
            UIGraphicsPopContext()
            ctx.restoreGState()
        }
        return ctx.makeImage()!
    }

    /// 整张照片切圆角（角外透明）。原图贴纸的白边按透明度描，所以白边也跟着变圆
    static func rounded(_ art: CGImage, _ corner: StickerCorner) -> CGImage {
        guard corner != .none else { return art }
        let w = art.width, h = art.height
        let r = corner.ratio * CGFloat(min(w, h))
        let ctx = context(w, h)
        ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil))
        ctx.clip()
        ctx.draw(art, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage() ?? art
    }

    /// 按裁剪框（0...1，左上原点）裁掉主体图的一部分；整张时原样返回
    static func crop(_ art: CGImage, _ r: CGRect) -> CGImage {
        guard !CropMath.isFull(r) else { return art }
        return art.cropping(to: CropMath.pixelRect(r, width: art.width, height: art.height)) ?? art
    }

    static func png(_ image: CGImage) -> Data {
        UIImage(cgImage: image).pngData() ?? Data()
    }
}

// MARK: - 老贴纸补上不带白边的主体

enum UserStickerArtBackfill {
    /// 之前做的抠图贴纸只存了带白边的成品图，放大缩小时白边跟着变。
    /// 有原照片和选中主体记录的，重新抠一次补上 art（真机才能抠；模拟器上会失败，下次启动再试）
    /// 拍立得下边的字是画进成品图里的：0.8.13 改字体之前做的那些还是老字体，升级后不会自己变。
    /// 有原照片的按当前画法重画一遍
    @MainActor
    static func rebakePolaroids(in context: ModelContext) {
        let polaroid = UserStickerStyle.polaroid.rawValue, v = StickerBaker.polaroidVersion
        let todo = ((try? context.fetch(FetchDescriptor<UserSticker>(predicate: #Predicate {
            $0.styleRaw == polaroid && $0.bakeVersion < v
        }))) ?? [])
        for st in todo {
            // 没写字的老拍立得画出来和现在一样，只记版本
            if !st.caption.isEmpty, let data = st.source, let photo = UIImage(data: data) {
                let c = st.crop.count == 4 ? CGRect(x: st.crop[0], y: st.crop[1], width: st.crop[2], height: st.crop[3]) : CropMath.full
                let img = StickerBaker.polaroid(StickerBaker.crop(SubjectLifter.normalized(photo, maxSide: 1200), c), caption: st.caption,
                                                align: CaptionAlign(rawValue: st.captionAlign) ?? .center,
                                                corner: StickerCorner(rawValue: st.cornerRaw) ?? .none)
                st.png = StickerBaker.png(img)
                UserStickerCache.invalidate(st.uid)
            }
            st.bakeVersion = v
        }
    }

    @MainActor
    static func run(in context: ModelContext) async {
        rebakePolaroids(in: context)
        let cutout = UserStickerStyle.cutout.rawValue
        let todo = ((try? context.fetch(FetchDescriptor<UserSticker>(predicate: #Predicate { $0.styleRaw == cutout }))) ?? [])
            .filter { $0.art == nil && $0.source != nil && !$0.subjects.isEmpty }
        for st in todo {
            guard let data = st.source else { continue }
            let subjects = IndexSet(st.subjects), crop = st.crop, region = st.region
            let png: Data? = await Task.detached {
                guard let full = UIImage(data: data),
                      let a = try? SubjectLifter.analyze(SubjectLifter.region(full, region)),
                      let art = try? SubjectLifter.cutout(a, instances: subjects.intersection(a.instances), cropped: true)
                else { return nil }
                let r = crop.count == 4 ? CGRect(x: crop[0], y: crop[1], width: crop[2], height: crop[3]) : CropMath.full
                return StickerBaker.png(StickerBaker.crop(art, r))
            }.value
            if let png {
                st.art = png
                UserStickerCache.invalidate(st.uid)
            }
        }
    }
}
