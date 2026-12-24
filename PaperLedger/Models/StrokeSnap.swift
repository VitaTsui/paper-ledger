import CoreGraphics
import simd

/// 涂抹「贴边」：手涂的一笔总会超出物体、或者没盖全。按照片的颜色把这一笔收到物体上：
/// - 笔画中心线经过的颜色 = 想要改的（补上：物体；擦掉：要去掉的东西），笔画外面一圈 = 对照（补上：背景；擦掉：留下的部分）
/// - 笔画里每个像素看它的颜色更像哪边：在中心线上常见、在外圈少见的才改。
///   物体伸出笔画外面也没关系（外圈有它，但中心线上更多）；涂的时候让笔的中心走在物体上就行
/// - 补上时，被物体轮廓围住、颜色和背景一样的地方（比如白色玻璃瓶的瓶身）一起填上
enum StrokeSnap {
    /// 照片的 RGBA 像素（内存第 0 行是图的顶边，和遮罩一致）
    final class Photo {
        let width: Int, height: Int
        fileprivate var rgba: [UInt8]
        init(_ image: CGImage) {
            width = image.width; height = image.height
            rgba = [UInt8](repeating: 0, count: width * height * 4)
            rgba.withUnsafeMutableBytes { buf in
                let ctx = CGContext(data: buf.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
        }
        fileprivate func color(_ i: Int) -> SIMD3<Float> {
            SIMD3(Float(rgba[i * 4]), Float(rgba[i * 4 + 1]), Float(rgba[i * 4 + 2]))
        }
    }

    /// 把一笔按颜色收好后改进遮罩。mask 是和照片一样大的灰度像素（白 = 要），行宽 bpr；
    /// stroke、core、ring 是这一笔、它的中心线（细笔）、它加粗到 2.5 倍画出来的灰度像素（行宽 = 图宽），bbox 是 ring 的外框
    static func apply(erase: Bool, lineWidth lw: CGFloat, mask: UnsafeMutablePointer<UInt8>, bpr: Int,
                      stroke: [UInt8], core: [UInt8], ring: [UInt8], bbox: (x0: Int, y0: Int, x1: Int, y1: Int), photo: Photo) {
        let w = photo.width
        // 笔画里要改的候选（补上：还没要的；擦掉：现在要的）；其中中心线上的颜色是「想改的」样本，笔画外一圈同类的像素是对照
        var cand: [Int] = [], want = Histogram(), other = Histogram()
        for y in bbox.y0...bbox.y1 {
            for x in bbox.x0...bbox.x1 {
                let i = y * w + x
                let on = mask[y * bpr + x] >= 128
                guard erase ? on : !on else { continue }
                if stroke[i] >= 128 {
                    cand.append(i)
                    if core[i] >= 128 { want.add(photo.color(i)) }
                } else if ring[i] >= 128 {
                    other.add(photo.color(i))
                }
            }
        }
        guard !cand.isEmpty, want.total > 0 else { return }
        want.finish(); other.finish()
        var chosen = [Bool](repeating: false, count: w * photo.height)
        for i in cand {
            let c = photo.color(i)
            // 外圈没有对照（比如整笔都在主体里面）时整笔都算
            if other.total == 0 || want.density(c) > other.density(c) { chosen[i] = true }
        }
        if !erase && other.total > 0 {
            // 笔画外面一圈里像物体的像素也当墙：物体伸出笔画的那部分轮廓，和笔画里的一起把物体内部围起来
            let objectLike: (Int) -> Bool = { want.density(photo.color($0)) > other.density(photo.color($0)) }
            fillEnclosed(&chosen, cand: cand, lineWidth: lw, mask: mask, bpr: bpr, stroke: stroke, ring: ring,
                         objectLike: objectLike, bbox: bbox, width: w)
        }
        let v: UInt8 = erase ? 0 : 255
        for i in cand where chosen[i] { mask[(i / w) * bpr + i % w] = v }
    }

    /// 点选同色时，和点到的颜色相差多少以内算同色（RGB 0...255 的距离）
    static let fillTolerance: Float = 40

    /// 点选同色：从点的位置出发，上下左右一格一格走过和点到的颜色相近的像素，整块补上（擦掉时去掉）。
    /// 补上只走还没要的像素，擦掉只走现在要的像素。被别的颜色（比如字的白边）隔开的同色区域走不到，不受影响
    static func fillRegion(erase: Bool, at p: (x: Int, y: Int), mask: UnsafeMutablePointer<UInt8>, bpr: Int, photo: Photo) {
        let w = photo.width, h = photo.height
        guard p.x >= 0, p.y >= 0, p.x < w, p.y < h else { return }
        // 点到的颜色取周围 3×3 的平均，免得正好点在一个噪点上
        var seed = SIMD3<Float>.zero, n: Float = 0
        for y in max(0, p.y - 1)...min(h - 1, p.y + 1) {
            for x in max(0, p.x - 1)...min(w - 1, p.x + 1) { seed += photo.color(y * w + x); n += 1 }
        }
        seed /= n
        func walkable(_ x: Int, _ y: Int) -> Bool {
            let on = mask[y * bpr + x] >= 128
            return (erase ? on : !on) && simd_distance(photo.color(y * w + x), seed) < fillTolerance
        }
        guard walkable(p.x, p.y) else { return }
        var seen = [Bool](repeating: false, count: w * h)
        var queue = [p.y * w + p.x]
        seen[queue[0]] = true
        var head = 0
        while head < queue.count {
            let i = queue[head]; head += 1
            let x = i % w, y = i / w
            for (nx, ny) in [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)] where nx >= 0 && ny >= 0 && nx < w && ny < h {
                let j = ny * w + nx
                if !seen[j] && walkable(nx, ny) { seen[j] = true; queue.append(j) }
            }
        }
        let v: UInt8 = erase ? 0 : 255
        for i in queue { mask[(i / w) * bpr + i % w] = v }
    }

    /// 只留这块：从点的位置出发，上下左右走过遮罩里要的像素（灰度 ≥ 128），走到的就是这一块；其余全部去掉。
    /// 这一块外面一两个像素的软边（灰度 < 128 的半透明过渡）跟着留下，边不会变硬。点在不要的地方时不动
    static func keepPiece(at p: (x: Int, y: Int), mask: UnsafeMutablePointer<UInt8>, bpr: Int, width w: Int, height h: Int) {
        guard p.x >= 0, p.y >= 0, p.x < w, p.y < h, mask[p.y * bpr + p.x] >= 128 else { return }
        var piece = [Bool](repeating: false, count: w * h)
        var queue = [p.y * w + p.x]
        piece[queue[0]] = true
        var head = 0
        while head < queue.count {
            let i = queue[head]; head += 1
            let x = i % w, y = i / w
            for (nx, ny) in [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)] where nx >= 0 && ny >= 0 && nx < w && ny < h {
                let j = ny * w + nx
                if !piece[j] && mask[ny * bpr + nx] >= 128 { piece[j] = true; queue.append(j) }
            }
        }
        let near = dilate(piece, w, h, radius: 2)
        for y in 0..<h {
            for x in 0..<w where !near[y * w + x] { mask[y * bpr + x] = 0 }
        }
    }

    /// 颜色分布：RGB 各分 16 档，数完后和相邻的档一起平滑（颜色落在档边上不至于忽有忽无），再按总数归一
    struct Histogram {
        static let levels = 16
        private var bins = [Float](repeating: 0, count: levels * levels * levels)
        private(set) var total = 0
        private static func index(_ r: Int, _ g: Int, _ b: Int) -> Int { (r * levels + g) * levels + b }
        private static func level(_ v: Float) -> Int { min(Int(v) * levels / 256, levels - 1) }

        mutating func add(_ c: SIMD3<Float>) {
            bins[Self.index(Self.level(c.x), Self.level(c.y), Self.level(c.z))] += 1
            total += 1
        }

        mutating func finish() {
            guard total > 0 else { return }
            let n = Self.levels
            var out = [Float](repeating: 0, count: bins.count)
            for r in 0..<n { for g in 0..<n { for b in 0..<n {
                let v = bins[Self.index(r, g, b)]
                guard v > 0 else { continue }
                for dr in -1...1 { for dg in -1...1 { for db in -1...1 {
                    let rr = r + dr, gg = g + dg, bb = b + db
                    guard rr >= 0, gg >= 0, bb >= 0, rr < n, gg < n, bb < n else { continue }
                    // 自己那档权重 8，相邻的 1
                    out[Self.index(rr, gg, bb)] += v * (dr == 0 && dg == 0 && db == 0 ? 8 : 1)
                }}}
            }}}
            let sum = Float(total) * 34
            bins = out.map { $0 / sum }
        }

        func density(_ c: SIMD3<Float>) -> Float { bins[Self.index(Self.level(c.x), Self.level(c.y), Self.level(c.z))] }
    }

    /// 被围住的地方填上：笔画里没选上的像素，如果从外圈以外的背景走不过来（四周都是物体），就是物体内部和背景同色的部分。
    /// 墙 = 已经要的 + 笔画里选上的 + 外圈里像物体的；先加粗一点，堵住轮廓线上的小缺口
    private static func fillEnclosed(_ chosen: inout [Bool], cand: [Int], lineWidth lw: CGFloat, mask: UnsafeMutablePointer<UInt8>, bpr: Int,
                                     stroke: [UInt8], ring: [UInt8], objectLike: (Int) -> Bool,
                                     bbox: (x0: Int, y0: Int, x1: Int, y1: Int), width w: Int) {
        let bw = bbox.x1 - bbox.x0 + 1, bh = bbox.y1 - bbox.y0 + 1
        var solid = [Bool](repeating: false, count: bw * bh)
        for y in 0..<bh {
            for x in 0..<bw {
                let gx = x + bbox.x0, gy = y + bbox.y0
                let i = gy * w + gx
                solid[y * bw + x] = mask[gy * bpr + gx] >= 128 || chosen[i]
                    || (ring[i] >= 128 && stroke[i] < 128 && objectLike(i))
            }
        }
        let r = max(2, Int(lw * 0.14))
        let wall = dilate(solid, bw, bh, radius: r)
        // 从外圈以外、外框边上不是墙的地方出发，四方向走，走不到的就是被围住的
        var reach = [Bool](repeating: false, count: bw * bh)
        var queue: [Int] = []
        for y in 0..<bh {
            for x in 0..<bw {
                let j = y * bw + x
                let edge = x == 0 || y == 0 || x == bw - 1 || y == bh - 1
                if !wall[j] && (edge || ring[(y + bbox.y0) * w + x + bbox.x0] < 128) { reach[j] = true; queue.append(j) }
            }
        }
        var head = 0
        while head < queue.count {
            let j = queue[head]; head += 1
            let x = j % bw, y = j / bw
            for (nx, ny) in [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)] where nx >= 0 && ny >= 0 && nx < bw && ny < bh {
                let n = ny * bw + nx
                if !reach[n] && !wall[n] { reach[n] = true; queue.append(n) }
            }
        }
        // 墙加粗的那一圈本身不算被围住：走得到的地方再往外扩回同样的宽度
        let open = dilate(reach, bw, bh, radius: r)
        for i in cand where !chosen[i] {
            let j = (i / w - bbox.y0) * bw + i % w - bbox.x0
            if !open[j] { chosen[i] = true }
        }
    }

    /// 方形膨胀（先横后竖），radius 像素
    private static func dilate(_ a: [Bool], _ w: Int, _ h: Int, radius r: Int) -> [Bool] {
        var t = [Bool](repeating: false, count: w * h)
        for y in 0..<h {
            var last = Int.min / 2   // 最近一个 true 的 x
            for x in 0..<w { if a[y * w + x] { last = x }; if x - last <= r { t[y * w + x] = true } }
            last = Int.max / 2
            for x in stride(from: w - 1, through: 0, by: -1) { if a[y * w + x] { last = x }; if last - x <= r { t[y * w + x] = true } }
        }
        var out = [Bool](repeating: false, count: w * h)
        for x in 0..<w {
            var last = Int.min / 2
            for y in 0..<h { if t[y * w + x] { last = y }; if y - last <= r { out[y * w + x] = true } }
            last = Int.max / 2
            for y in stride(from: h - 1, through: 0, by: -1) { if t[y * w + x] { last = y }; if last - y <= r { out[y * w + x] = true } }
        }
        return out
    }
}
