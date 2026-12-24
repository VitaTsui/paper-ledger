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
    /// 抠图贴纸的涂抹修补（[BrushStroke] 的 JSON），坐标相对于 region 那块图；空 = 没修过
    var touchUps: Data?

    var strokes: [BrushStroke] {
        get { touchUps.flatMap { try? JSONDecoder().decode([BrushStroke].self, from: $0) } ?? [] }
        set { touchUps = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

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

/// 涂抹修补的一笔：系统找的主体缺了或多了，手指涂一下补上 / 擦掉。
/// 坐标是抠主体用的那张图（整张或框选的那块）上的比例，左上原点；粗细是占图宽的比例
struct BrushStroke: Codable, Equatable {
    var erase: Bool
    var width: Double
    var points: [CGPoint]
    /// 贴边：按照片颜色把这一笔收到物体上（见 StrokeSnap）；关掉就是涂到哪算哪
    var snap: Bool = false
    /// 点选同色：不是一笔，而是点了一下，把点到的那一整块同色、连在一起的区域补上 / 去掉（points 只有点的那个位置）
    var fill: Bool = false
    /// 整张：把整张照片都补上（擦掉时整张去掉），points 为空。魔术擦先整张选上，再点背景擦掉
    var all: Bool = false
    /// 只留这块：点了一下，只留下和点到的地方连在一起的那一块，其余的都去掉（points 只有点的那个位置）。
    /// 几个东西粘在一起时，先用擦除沿分界线画一道分开，再点想要的那块
    var keep: Bool = false

    init(erase: Bool, width: Double, points: [CGPoint], snap: Bool = false, fill: Bool = false, all: Bool = false, keep: Bool = false) {
        self.erase = erase
        self.width = width
        self.points = points
        self.snap = snap
        self.fill = fill
        self.all = all
        self.keep = keep
    }

    /// 整张选上
    static let wholePhoto = BrushStroke(erase: false, width: 0, points: [], all: true)

    /// 0.8.37 存的笔画没有 snap 字段，读出来按「涂到哪算哪」
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        erase = try c.decode(Bool.self, forKey: .erase)
        width = try c.decode(Double.self, forKey: .width)
        points = try c.decode([CGPoint].self, forKey: .points)
        snap = try c.decodeIfPresent(Bool.self, forKey: .snap) ?? false
        fill = try c.decodeIfPresent(Bool.self, forKey: .fill) ?? false
        all = try c.decodeIfPresent(Bool.self, forKey: .all) ?? false
        keep = try c.decodeIfPresent(Bool.self, forKey: .keep) ?? false
    }

    /// 手指画的线会抖：每个点取前后 radius 个点的平均，首尾两点不动（线不会缩短）
    static func smoothed(_ pts: [CGPoint], radius: Int = 4) -> [CGPoint] {
        guard pts.count > 2, radius > 0 else { return pts }
        var out = pts
        for i in 1..<(pts.count - 1) {
            let k = min(radius, i, pts.count - 1 - i)
            var x: CGFloat = 0, y: CGFloat = 0
            for j in (i - k)...(i + k) { x += pts[j].x; y += pts[j].y }
            let n = CGFloat(2 * k + 1)
            out[i] = CGPoint(x: x / n, y: y / n)
        }
        return out
    }
}

enum SubjectLifter {
    /// 一张图的主体分析结果：有哪些主体、某一点是哪个主体、某几个主体合起来的遮罩
    struct Analysis {
        let image: CGImage
        let instances: IndexSet
        fileprivate let labelAt: (CGPoint) -> Int?
        /// 选中主体的遮罩：和 image 一样大的灰度图，白 = 要，黑 = 不要
        fileprivate let maskFor: (IndexSet) throws -> CGImage
    }

    /// 这台设备能不能抠主体。能跑 iOS 18 的真机都支持（A12 起），只有模拟器不行。
    /// 打开做贴纸页时就要知道：等分析失败才去掉「主体」选项的话，选项条会在手指点下去的那一刻重排，点击丢掉
    static let isSupported: Bool = {
        #if targetEnvironment(simulator)
        return fakeSubjects
        #else
        return true
        #endif
    }()

    /// UI 测试用：模拟器上没有抠主体能力，用两个固定方块当主体，走通选主体、涂抹修补的流程
    static var fakeSubjects: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-fakeSubjects")
        #else
        return false
        #endif
    }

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
        if fakeSubjects { return fake(image) }
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image)
        do { try handler.perform([request]) } catch { throw LiftError.unsupported }
        guard let obs = request.results?.first, !obs.allInstances.isEmpty else { throw LiftError.noSubject }
        return Analysis(image: image, instances: obs.allInstances, labelAt: { label(obs.instanceMask, at: $0) }) { s in
            // 系统按原图大小给出软边遮罩（0...1 的浮点），转成 8 位灰度
            let buffer = try obs.generateScaledMaskForImage(forInstances: s, from: handler)
            let ci = CIImage(cvPixelBuffer: buffer)
            guard let cg = CIContext().createCGImage(ci, from: ci.extent, format: .L8, colorSpace: CGColorSpaceCreateDeviceGray())
            else { throw LiftError.noSubject }
            return cg
        }
    }

    /// 没找到主体时的空白分析：没有主体可点，只能用涂抹自己涂出来
    static func blank(_ photo: UIImage) -> Analysis {
        let image = normalized(photo, maxSide: 2048)
        return Analysis(image: image, instances: IndexSet(), labelAt: { _ in nil }) { _ in blankMask(image.width, image.height) }
    }

    /// 点在照片上的位置（0...1，左上原点）对应哪个主体；点在背景上返回 nil
    static func instance(at point: CGPoint, in a: Analysis) -> Int? { a.labelAt(point) }

    private static func label(_ mask: CVPixelBuffer, at point: CGPoint) -> Int? {
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        let w = CVPixelBufferGetWidth(mask), h = CVPixelBufferGetHeight(mask)
        let x = min(max(Int(point.x * CGFloat(w)), 0), w - 1)
        let y = min(max(Int(point.y * CGFloat(h)), 0), h - 1)
        guard let base = CVPixelBufferGetBaseAddress(mask) else { return nil }
        let label = Int(base.load(fromByteOffset: y * CVPixelBufferGetBytesPerRow(mask) + x, as: UInt8.self))
        return label == 0 ? nil : label
    }

    /// 测试用的假主体：左边、右边各一个方块（比例坐标）
    static let fakeBoxes = [CGRect(x: 0.08, y: 0.25, width: 0.36, height: 0.5), CGRect(x: 0.56, y: 0.25, width: 0.36, height: 0.5)]

    private static func fake(_ image: CGImage) -> Analysis {
        Analysis(image: image, instances: IndexSet(1...fakeBoxes.count), labelAt: { p in
            fakeBoxes.firstIndex { $0.contains(p) }.map { $0 + 1 }
        }) { s in
            let w = image.width, h = image.height
            let ctx = grayContext(w, h)
            ctx.setFillColor(gray: 1, alpha: 1)
            for i in s where (1...fakeBoxes.count).contains(i) {
                let r = fakeBoxes[i - 1]
                ctx.fill(CGRect(x: r.minX * CGFloat(w), y: (1 - r.maxY) * CGFloat(h), width: r.width * CGFloat(w), height: r.height * CGFloat(h)))
            }
            return ctx.makeImage()!
        }
    }

    // MARK: 遮罩：选中的主体 + 涂抹修补 → 抠出来的图

    /// 选中主体合起来的遮罩，再按顺序叠上涂抹的每一笔。一个主体都没选时从全黑开始（全靠涂）
    static func mask(_ a: Analysis, instances: IndexSet, strokes: [BrushStroke]) throws -> CGImage {
        let base = instances.isEmpty ? blankMask(a.image.width, a.image.height) : try a.maskFor(instances)
        return applying(strokes, to: base, photo: a.image)
    }

    /// 选中主体抠出来的图（透明背景）。cropped 为 false 时保持原图大小，用于在照片上高亮；什么都没留下时抛 noSubject
    static func cutout(_ a: Analysis, instances: IndexSet, strokes: [BrushStroke] = [], cropped: Bool) throws -> CGImage {
        guard let art = compose(a.image, mask: try mask(a, instances: instances, strokes: strokes), cropped: cropped)
        else { throw LiftError.noSubject }
        return art
    }

    static func blankMask(_ w: Int, _ h: Int) -> CGImage {
        let ctx = grayContext(w, h)
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()!
    }

    /// 在遮罩上按顺序画涂抹的笔画（painted），再把涂过的地方的边修整齐（finished）。photo 是和遮罩一样大的照片，「贴边」的笔画按它的颜色收边
    static func applying(_ strokes: [BrushStroke], to mask: CGImage, photo: CGImage) -> CGImage {
        finished(painted(strokes, onto: mask, photo: photo), strokes: strokes)
    }

    /// 只画笔画、不修边：补上画白，擦掉画黑；圆头圆角，一个点就是一个圆。
    /// 「贴边」的笔画只改颜色和物体对得上的那部分。一笔一笔叠的结果和一次画完一样，涂抹页每涂一笔只画新的那笔
    static func painted(_ strokes: [BrushStroke], onto mask: CGImage, photo: CGImage) -> CGImage {
        let strokes = strokes.filter { !$0.points.isEmpty || $0.all }
        guard !strokes.isEmpty else { return mask }
        let w = mask.width, h = mask.height
        let size = CGSize(width: w, height: h)
        let ctx = grayContext(w, h)
        ctx.draw(mask, in: CGRect(origin: .zero, size: size))
        let px = strokes.contains { $0.snap || $0.fill } && photo.width == w && photo.height == h ? StrokeSnap.Photo(photo) : nil
        for s in strokes {
            if s.all {
                ctx.setFillColor(gray: s.erase ? 0 : 1, alpha: 1)
                ctx.fill(CGRect(origin: .zero, size: size))
            } else if s.keep {
                guard let p = s.points.first, let data = ctx.data else { continue }
                StrokeSnap.keepPiece(at: (x: Int(p.x * size.width), y: Int(p.y * size.height)),
                                     mask: data.assumingMemoryBound(to: UInt8.self), bpr: ctx.bytesPerRow, width: w, height: h)
            } else if s.fill {
                guard let px, let p = s.points.first, let data = ctx.data else { continue }
                StrokeSnap.fillRegion(erase: s.erase, at: (x: Int(p.x * size.width), y: Int(p.y * size.height)),
                                      mask: data.assumingMemoryBound(to: UInt8.self), bpr: ctx.bytesPerRow, photo: px)
            } else if s.snap, let px {
                let lw = max(CGFloat(s.width) * size.width, 1)
                let stroke = raster(s, size, extra: 0), ring = raster(s, size, extra: lw * 1.5)
                let core = raster(s, size, extra: -lw * 0.7)   // 中心线：笔宽的 3 成
                let pad = lw * 1.25 + 2
                let xs = s.points.map { $0.x * size.width }, ys = s.points.map { $0.y * size.height }
                let bbox = (x0: max(0, Int(xs.min()! - pad)), y0: max(0, Int(ys.min()! - pad)),
                            x1: min(w - 1, Int(xs.max()! + pad)), y1: min(h - 1, Int(ys.max()! + pad)))
                guard bbox.x0 <= bbox.x1, bbox.y0 <= bbox.y1, let data = ctx.data else { continue }
                StrokeSnap.apply(erase: s.erase, lineWidth: lw, mask: data.assumingMemoryBound(to: UInt8.self), bpr: ctx.bytesPerRow,
                                 stroke: stroke, core: core, ring: ring, bbox: bbox, photo: px)
            } else {
                draw(s, in: ctx, size: size, gray: s.erase ? 0 : 1, extra: 0)
            }
        }
        return ctx.makeImage()!
    }

    /// 涂过的地方修边（见 regularized），没涂过的地方保持系统给的边。
    /// 涂到哪算哪的笔画：起伏小于大约半个笔宽的都抹平，力度按最细的那笔算，细笔才不会被抹没。
    /// 贴边的笔画边已经跟着照片走了，只去掉零星的单个像素、把锯齿边磨顺。点选同色的边就是照片里的边，不修
    static func finished(_ raw: CGImage, strokes: [BrushStroke]) -> CGImage {
        let strokes = strokes.filter { !$0.points.isEmpty && !$0.fill && !$0.keep }
        let size = CGSize(width: raw.width, height: raw.height)
        var out = raw
        for group in [strokes.filter { !$0.snap }, strokes.filter(\.snap)] where !group.isEmpty {
            let sigma = group[0].snap ? 1 : max(group.map { max(CGFloat($0.width) * size.width, 1) }.min()! * 0.35, 1)
            // 修边只动笔画附近（笔画外扩 2σ）
            let area = grayContext(raw.width, raw.height)
            area.setFillColor(gray: 0, alpha: 1)
            area.fill(CGRect(origin: .zero, size: size))
            for s in group { draw(s, in: area, size: size, gray: 1, extra: sigma * 4) }
            out = regularized(out, sigma: sigma, area: area.makeImage()!) ?? out
        }
        return out
    }

    /// 一笔单独画成灰度像素（行宽 = 图宽，第 0 行是顶边），extra 是额外加粗的像素
    private static func raster(_ s: BrushStroke, _ size: CGSize, extra: CGFloat) -> [UInt8] {
        let w = Int(size.width), h = Int(size.height)
        var buf = [UInt8](repeating: 0, count: w * h)
        buf.withUnsafeMutableBytes { b in
            let ctx = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            draw(s, in: ctx, size: size, gray: 1, extra: extra)
        }
        return buf
    }

    /// 一笔画进灰度上下文；笔画坐标是左上原点，extra 是额外加粗的像素
    private static func draw(_ s: BrushStroke, in ctx: CGContext, size: CGSize, gray: CGFloat, extra: CGFloat) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setStrokeColor(gray: gray, alpha: 1)
        ctx.setFillColor(gray: gray, alpha: 1)
        let lw = max(max(CGFloat(s.width) * size.width, 1) + extra, 1)
        let pts = s.points.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
        if pts.count == 1 {
            ctx.fillEllipse(in: CGRect(x: pts[0].x - lw / 2, y: pts[0].y - lw / 2, width: lw, height: lw))
        } else {
            ctx.setLineWidth(lw)
            ctx.addLines(between: pts)
            ctx.strokePath()
        }
    }

    private static let maskContext = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

    /// 手涂的边坑坑洼洼：几笔之间的缺口、笔画和主体边接不齐的台阶、圆头留下的一串弧。
    /// 先模糊再收紧成边：小起伏被抹平、凹口和笔画间的小洞被填上，边变成顺滑的曲线。
    /// 只在 area（笔画附近）里用修圆的结果，其余地方原样
    private static func regularized(_ mask: CGImage, sigma: CGFloat, area: CGImage) -> CGImage? {
        let m = CIImage(cgImage: mask)
        // 收紧成边：k 越大边越硬（24 时软边约 1 像素，不出锯齿）；按 45% 收，略偏向填上笔画之间的小洞
        let k: CGFloat = 24, cut: CGFloat = 0.45
        let smooth = m.clampedToExtent()
            .applyingGaussianBlur(sigma: sigma)
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: k, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: k, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: k, w: 0),
                "inputBiasVector": CIVector(x: 0.5 - k * cut, y: 0.5 - k * cut, z: 0.5 - k * cut, w: 0),
            ])
            .applyingFilter("CIColorClamp", parameters: [:])
            .cropped(to: m.extent)
        let near = CIImage(cgImage: area).clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: m.extent)
        let out = smooth.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: m, kCIInputMaskImageKey: near])
        return maskContext.createCGImage(out, from: m.extent, format: .L8, colorSpace: CGColorSpaceCreateDeviceGray())
    }

    /// 按遮罩把图抠出来（遮罩的灰度就是透明度）；cropped 时裁到留下部分的外框。遮罩全黑返回 nil
    static func compose(_ image: CGImage, mask: CGImage, cropped: Bool) -> CGImage? {
        guard let box = bounds(of: mask) else { return nil }
        let w = image.width, h = image.height
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let full = CGRect(x: 0, y: 0, width: w, height: h)
        ctx.clip(to: full, mask: mask)
        ctx.draw(image, in: full)
        guard let out = ctx.makeImage() else { return nil }
        return cropped ? out.cropping(to: box) : out
    }

    /// 遮罩上这一点（0...1，左上原点）是不是留在贴纸里
    static func kept(_ mask: CGImage, at p: CGPoint) -> Bool {
        let x = min(max(Int(p.x * CGFloat(mask.width)), 0), mask.width - 1)
        let y = min(max(Int(p.y * CGFloat(mask.height)), 0), mask.height - 1)
        guard let one = mask.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) else { return false }
        var v: UInt8 = 0
        let ctx = CGContext(data: &v, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return v >= 128
    }

    /// 遮罩里留下部分（灰度 > 8）的外框，像素坐标、左上原点；全黑返回 nil
    static func bounds(of mask: CGImage) -> CGRect? {
        let w = mask.width, h = mask.height
        let ctx = grayContext(w, h)
        ctx.draw(mask, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let data = ctx.data else { return nil }
        let bpr = ctx.bytesPerRow
        let px = data.assumingMemoryBound(to: UInt8.self)
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            let row = px + y * bpr
            var x = 0
            while x < w {
                if row[x] > 8 {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
                x += 1
            }
        }
        guard maxX >= 0 else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    private static func grayContext(_ w: Int, _ h: Int) -> CGContext {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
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
            let subjects = IndexSet(st.subjects), crop = st.crop, region = st.region, strokes = st.strokes
            let png: Data? = await Task.detached {
                guard let full = UIImage(data: data),
                      let a = try? SubjectLifter.analyze(SubjectLifter.region(full, region)),
                      let art = try? SubjectLifter.cutout(a, instances: subjects.intersection(a.instances),
                                                         strokes: strokes, cropped: true)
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
