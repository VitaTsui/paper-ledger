// 生成 App 图标：swift tools/make_app_icon.swift PaperLedger/Assets.xcassets/AppIcon.appiconset/icon.png
// 直接画在「无透明通道」的 CGContext 上，再从这个上下文导出 PNG。
// 不要先画到带 alpha 的位图、再把它重画进另一张无 alpha 位图：命令行环境下那次重画画不进去，
// 新位图保持初始的全黑，之前两版图标全黑就是这个原因。
import AppKit
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let cg = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                   space: CGColorSpace(name: CGColorSpace.sRGB)!,
                   bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
let ctx = NSGraphicsContext(cgContext: cg, flipped: false)
NSGraphicsContext.current = ctx

func color(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: a)
}
func rotated(_ x: CGFloat, _ y: CGFloat, _ deg: CGFloat, _ body: () -> Void) {
    cg.saveGState(); cg.translateBy(x: x, y: y); cg.rotate(by: deg * .pi / 180); body(); cg.restoreGState()
}
func shadowed(_ blur: CGFloat, _ dy: CGFloat, _ a: CGFloat, _ body: () -> Void) {
    cg.saveGState(); cg.setShadow(offset: CGSize(width: 0, height: dy), blur: blur, color: color(0x000000, a).cgColor); body(); cg.restoreGState()
}

// 桌面底色
color(0xE9DFC9).setFill()
NSRect(x: 0, y: 0, width: size, height: size).fill()

// 手账本
rotated(512, 500, 4) {
    let page = NSBezierPath(roundedRect: NSRect(x: -320, y: -370, width: 640, height: 740), xRadius: 44, yRadius: 44)
    shadowed(36, -14, 0.22) { color(0xFBF6EA).setFill(); page.fill() }
    // 点阵
    color(0x3A3631, 0.16).setFill()
    for x in stride(from: -200, through: 280, by: 52) {
        for y in stride(from: -320, through: 330, by: 52) {
            NSBezierPath(ovalIn: NSRect(x: x - 6, y: y - 6, width: 12, height: 12)).fill()
        }
    }
    // 书脊
    let spine = NSBezierPath(roundedRect: NSRect(x: -320, y: -370, width: 92, height: 740), xRadius: 44, yRadius: 44)
    color(0xD9785F).setFill(); spine.fill()
    NSRect(x: -272, y: -370, width: 44, height: 740).fill()
    // 书签带
    let ribbon = NSBezierPath()
    ribbon.move(to: NSPoint(x: 170, y: 370)); ribbon.line(to: NSPoint(x: 170, y: 200))
    ribbon.line(to: NSPoint(x: 200, y: 228)); ribbon.line(to: NSPoint(x: 230, y: 200)); ribbon.line(to: NSPoint(x: 230, y: 370))
    ribbon.close(); color(0x4F8A5B).setFill(); ribbon.fill()
}

// 账目卡片 + 胶带
rotated(560, 470, -7) {
    shadowed(14, -8, 0.18) {
        color(0xFFFFFF).setFill()
        NSBezierPath(roundedRect: NSRect(x: -230, y: -170, width: 460, height: 340), xRadius: 18, yRadius: 18).fill()
    }
    color(0xE5989B, 0.28).setFill()
    NSBezierPath(roundedRect: NSRect(x: -230, y: -170, width: 460, height: 340), xRadius: 18, yRadius: 18).fill()
    // 手写横线
    color(0x3A3631, 0.25).setStroke()
    for y in [CGFloat(90), 40] {
        let l = NSBezierPath(); l.lineWidth = 10; l.lineCapStyle = .round
        l.move(to: NSPoint(x: -170, y: y)); l.curve(to: NSPoint(x: y > 50 ? 60 : 0, y: y + 4),
            controlPoint1: NSPoint(x: -100, y: y + 8), controlPoint2: NSPoint(x: -20, y: y - 6))
        l.stroke()
    }
    let para = NSMutableParagraphStyle(); para.alignment = .right
    let font = NSFont(name: "Noteworthy-Bold", size: 180) ?? NSFont.boldSystemFont(ofSize: 180)
    ("¥" as NSString).draw(in: NSRect(x: -200, y: -150, width: 390, height: 260),
                           withAttributes: [.font: font, .foregroundColor: color(0xC8553D), .paragraphStyle: para])
    // 胶带
    rotated(0, 170, 5) {
        color(0xF2C46D, 0.85).setFill()
        NSRect(x: -95, y: -30, width: 190, height: 60).fill()
        cg.clip(to: CGRect(x: -95, y: -30, width: 190, height: 60))
        color(0xFFFFFF, 0.45).setFill()
        for x in stride(from: -95, to: 95, by: 26) {
            let s = NSBezierPath()
            s.move(to: NSPoint(x: x, y: -30)); s.line(to: NSPoint(x: x + 12, y: -30))
            s.line(to: NSPoint(x: x + 40, y: 30)); s.line(to: NSPoint(x: x + 28, y: 30)); s.close(); s.fill()
        }
    }
}

// 小爱心贴纸
rotated(270, 230, 12) {
    let heart = NSBezierPath()
    heart.move(to: NSPoint(x: 0, y: -55))
    heart.curve(to: NSPoint(x: 0, y: 30), controlPoint1: NSPoint(x: -110, y: 20), controlPoint2: NSPoint(x: -40, y: 90))
    heart.curve(to: NSPoint(x: 0, y: -55), controlPoint1: NSPoint(x: 40, y: 90), controlPoint2: NSPoint(x: 110, y: 20))
    shadowed(6, -4, 0.15) { color(0xE07A5F).setFill(); heart.fill() }
}

ctx.flushGraphics()
NSGraphicsContext.current = nil
// iOS 图标不能带透明通道：上下文本身是 noneSkipLast，导出的 PNG 就没有 alpha
let url = URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL
let dest = CGImageDestinationCreateWithURL(url, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, cg.makeImage()!, nil)
guard CGImageDestinationFinalize(dest) else { fatalError("写出 PNG 失败") }
print("wrote", CommandLine.arguments[1])
