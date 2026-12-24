import CoreGraphics
import simd

/// 去底色：系统找的主体是一整块轮廓，字缝、镂空的地方会把照片的底色一起带进来
/// （比如黑底上白边黑字的 logo，字和字之间的黑）。
/// 从主体外面的底色出发往主体里走，只走和底色同色的像素，走到的都去掉；
/// 被轮廓线围住的同色部分（字里面的黑）走不到，留着
enum MaskHollow {
    /// 和底色差多少以内算同色（RGB 0...255 的距离）
    static let tolerance: Float = 40

    /// 底色：主体外面的像素里占两成以上的颜色（遮罩边上漏出来的白边、灰边不算）。
    /// share 是主体外面和最多的那种底色同色的比例
    static func background(mask: CGImage, photo: StrokeSnap.Photo) -> (colors: [SIMD3<Float>], share: Float) {
        let m = gray(mask)
        let n = photo.width * photo.height
        let step = max(1, n / 20000)
        var xs: [SIMD3<Float>] = []
        for i in stride(from: 0, to: n, by: step) where m[i] < 128 { xs.append(photo.color(i)) }
        guard !xs.isEmpty else { return ([], 0) }
        let centers = kmeans(xs, k: 4)
        var count = [Int](repeating: 0, count: centers.count)
        for x in xs { count[nearestIndex(x, centers)] += 1 }
        let colors = centers.indices.filter { Float(count[$0]) >= 0.2 * Float(xs.count) }.map { centers[$0] }
        guard let top = centers.indices.max(by: { count[$0] < count[$1] }) else { return ([], 0) }
        let same = xs.reduce(0) { $0 + (simd_distance($1, centers[top]) < tolerance ? 1 : 0) }
        return (colors, Float(same) / Float(xs.count))
    }

    /// 底色是一整片纯色（logo、截图、纯色背景的图）：这种图默认去底色。照片的背景有明暗、纹理，不默认
    static func suggested(mask: CGImage, photo: StrokeSnap.Photo) -> Bool {
        background(mask: mask, photo: photo).share >= 0.8
    }

    /// 去掉主体里和外面底色连着的同色部分；没有能认出来的底色时原样返回
    static func apply(to mask: CGImage, photo: StrokeSnap.Photo) -> CGImage {
        let w = photo.width, h = photo.height
        guard mask.width == w, mask.height == h else { return mask }
        let bg = background(mask: mask, photo: photo).colors
        guard !bg.isEmpty else { return mask }
        var m = gray(mask)
        func bgLike(_ i: Int) -> Bool {
            let c = photo.color(i)
            return bg.contains { simd_distance(c, $0) < tolerance }
        }
        // 起点：主体边上、和底色同色、挨着主体外面（或图边）的像素
        var reached = [Bool](repeating: false, count: w * h)
        var queue: [Int] = []
        for y in 0..<h {
            for x in 0..<w {
                let i = y * w + x
                guard m[i] >= 128 else { continue }
                let edge = x == 0 || y == 0 || x == w - 1 || y == h - 1
                    || m[i - 1] < 128 || m[i + 1] < 128 || m[i - w] < 128 || m[i + w] < 128
                if edge && bgLike(i) { reached[i] = true; queue.append(i) }
            }
        }
        var head = 0
        while head < queue.count {
            let i = queue[head]; head += 1
            let x = i % w, y = i / w
            for (nx, ny) in [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)] where nx >= 0 && ny >= 0 && nx < w && ny < h {
                let j = ny * w + nx
                if !reached[j] && m[j] >= 128 && bgLike(j) { reached[j] = true; queue.append(j) }
            }
        }
        guard !queue.isEmpty else { return mask }
        for i in queue { m[i] = 0 }
        return m.withUnsafeMutableBytes { b in
            CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!.makeImage()!
        }
    }

    /// 遮罩转成灰度像素（行宽 = 图宽，第 0 行是顶边）
    private static func gray(_ mask: CGImage) -> [UInt8] {
        let w = mask.width, h = mask.height
        var buf = [UInt8](repeating: 0, count: w * h)
        buf.withUnsafeMutableBytes { b in
            CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
                .draw(mask, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return buf
    }

    private static func nearestIndex(_ x: SIMD3<Float>, _ cs: [SIMD3<Float>]) -> Int {
        var best = 0, bd = Float.infinity
        for (j, c) in cs.enumerated() { let d = simd_distance_squared(x, c); if d < bd { bd = d; best = j } }
        return best
    }

    /// 颜色聚成 k 类（初值均匀取样，结果固定）
    private static func kmeans(_ xs: [SIMD3<Float>], k: Int) -> [SIMD3<Float>] {
        let k = min(k, xs.count)
        var c = (0..<k).map { xs[$0 * xs.count / k] }
        for _ in 0..<10 {
            var sum = [SIMD3<Float>](repeating: .zero, count: k), n = [Int](repeating: 0, count: k)
            for x in xs { let b = nearestIndex(x, c); sum[b] += x; n[b] += 1 }
            for j in 0..<k where n[j] > 0 { c[j] = sum[j] / Float(n[j]) }
        }
        return c
    }
}
