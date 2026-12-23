import XCTest
import SwiftUI
import SwiftData
@testable import PaperLedger

/// 抠图贴纸的白边现画：贴纸放大缩小后，屏幕上的白边粗细不变；拍立得下边能写字
@MainActor
final class LiveBorderTests: XCTestCase {
    /// 100×100 的不透明红块当主体
    private func redSquare() -> CGImage {
        let ctx = CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        return ctx.makeImage()!
    }

    /// 页面上的样子（外面套 scaleEffect）渲染出来，从中心往右数：红色之后连续的白色像素有几个
    private func borderPixels(scale: CGFloat) -> Int {
        let art = redSquare()
        let view = LiveDiecut(art: UIImage(cgImage: art), silhouette: UIImage(cgImage: StickerBaker.silhouette(art)),
                              border: CutoutBorder.medium.points, scale: scale, size: 60)
            .scaleEffect(scale)
            .frame(width: 300, height: 300)
            .background(Color.black)
        let r = ImageRenderer(content: view)
        r.scale = 1
        let img = r.cgImage!
        let w = img.width, h = img.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        let y = h / 2
        func at(_ x: Int) -> (Int, Int, Int) {
            let i = (y * w + x) * 4
            return (Int(px[i]), Int(px[i + 1]), Int(px[i + 2]))
        }
        var x = w / 2
        while x < w, at(x).0 > 200, at(x).1 < 80 { x += 1 }      // 红色主体
        var white = 0
        while x < w, at(x).0 > 200, at(x).1 > 200, at(x).2 > 200 { white += 1; x += 1 }
        return white
    }

    func testBorderKeepsScreenWidthWhenScaled() {
        let base = borderPixels(scale: 1)
        XCTAssertEqual(base, Int(CutoutBorder.medium.points), accuracy: 1, "1 倍时白边 = 设定的点数")
        XCTAssertEqual(borderPixels(scale: 2.5), base, accuracy: 1, "放大后白边不变粗")
        XCTAssertEqual(borderPixels(scale: 0.5), base, accuracy: 1, "缩小后白边不变细")
    }

    func testPolaroidCaptionDrawsInBottomStrip() {
        let photo = redSquare()
        let plain = StickerBaker.polaroid(photo)
        let withText = StickerBaker.polaroid(photo, caption: "海边的第一天")
        XCTAssertEqual(plain.width, withText.width)
        XCTAssertNotEqual(StickerBaker.png(plain), StickerBaker.png(withText), "写了字图应不同")
        XCTAssertEqual(StickerBaker.png(StickerBaker.polaroid(photo, caption: "  ")), StickerBaker.png(plain), "空白不算字")
    }
}

/// 老拍立得（字是旧字体画进图里的）启动时按当前画法重画
@MainActor
final class PolaroidRebakeTests: XCTestCase {
    var holder: ModelContainer!

    func testOldCaptionedPolaroidIsRebaked() throws {
        holder = try ModelContainer(for: UserSticker.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = holder.mainContext
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 200)).image { c in
            UIColor.systemTeal.setFill(); c.fill(CGRect(x: 0, y: 0, width: 300, height: 200))
        }
        let old = UserSticker(png: Data([1, 2, 3]), style: .polaroid)
        old.source = photo.jpegData(compressionQuality: 0.9)
        old.caption = "海边"
        let blank = UserSticker(png: Data([4, 5, 6]), style: .polaroid) // 没写字
        ctx.insert(old); ctx.insert(blank)

        UserStickerArtBackfill.rebakePolaroids(in: ctx)

        XCTAssertNotEqual(old.png, Data([1, 2, 3]), "有字的老拍立得重画了")
        XCTAssertNotNil(UIImage(data: old.png))
        XCTAssertEqual(old.bakeVersion, StickerBaker.polaroidVersion)
        XCTAssertEqual(blank.png, Data([4, 5, 6]), "没字的不用重画")
        XCTAssertEqual(blank.bakeVersion, StickerBaker.polaroidVersion)
    }
}
