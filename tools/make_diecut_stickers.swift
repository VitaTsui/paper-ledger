// 把 Fluent Emoji 3D 的 PNG 加工成「实物贴纸」：白色模切边 + 阴影 + 一道淡淡的反光。
// 用法：swift tools/make_diecut_stickers.swift <输入目录> <输出目录>
// 直接在 CGContext 上画再导出；不要经过 NSImage.lockFocus 再重画（命令行环境下会得到全黑图）
import AppKit
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
let inDir = URL(fileURLWithPath: args[1]), outDir = URL(fileURLWithPath: args[2])
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

let side = 300                 // 输出尺寸
let art: CGFloat = 236         // 插画本体
let border: CGFloat = 13       // 白边宽度
let cs = CGColorSpace(name: CGColorSpace.sRGB)!

func context() -> CGContext {
    CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

func diecut(_ image: CGImage) -> CGImage {
    let full = CGRect(x: 0, y: 0, width: side, height: side)
    // 插画放在中间、略偏上，给下方阴影留位置
    let artRect = CGRect(x: (CGFloat(side) - art) / 2, y: (CGFloat(side) - art) / 2 + 3, width: art, height: art)

    // 1) 插画的白色剪影
    let sil = context()
    sil.draw(image, in: artRect)
    sil.setBlendMode(.sourceIn)
    sil.setFillColor(CGColor(gray: 1, alpha: 1))
    sil.fill(full)
    let silImg = sil.makeImage()!

    // 2) 把剪影绕圈盖章，向外扩出白边
    let out = context()
    for r in [border, border * 0.66, border * 0.33] {
        for a in 0..<48 {
            let t = CGFloat(a) / 48 * 2 * .pi
            out.draw(silImg, in: full.offsetBy(dx: cos(t) * r, dy: sin(t) * r))
        }
    }
    out.draw(silImg, in: full)
    let outline = out.makeImage()!

    // 3) 合成：带阴影的白边 → 插画 → 斜向反光
    let ctx = context()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -5), blur: 9, color: CGColor(gray: 0, alpha: 0.28))
    ctx.draw(outline, in: full)
    ctx.restoreGState()
    ctx.draw(image, in: artRect)
    ctx.saveGState()
    ctx.clip(to: full, mask: outline)
    let gloss = CGGradient(colorsSpace: cs,
                           colors: [CGColor(gray: 1, alpha: 0), CGColor(gray: 1, alpha: 0.22), CGColor(gray: 1, alpha: 0)] as CFArray,
                           locations: [0.36, 0.5, 0.6])!
    ctx.drawLinearGradient(gloss, start: CGPoint(x: 0, y: CGFloat(side)), end: CGPoint(x: CGFloat(side), y: 0), options: [])
    ctx.restoreGState()
    return ctx.makeImage()!
}

let files = (try FileManager.default.contentsOfDirectory(at: inDir, includingPropertiesForKeys: nil)).filter { $0.pathExtension == "png" }
var done = 0
for f in files {
    guard let src = CGImageSourceCreateWithURL(f as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        print("skip", f.lastPathComponent); continue
    }
    let dest = CGImageDestinationCreateWithURL(outDir.appendingPathComponent(f.lastPathComponent) as CFURL,
                                               UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, diecut(img), nil)
    if CGImageDestinationFinalize(dest) { done += 1 }
}
print("done", done, "of", files.count)
