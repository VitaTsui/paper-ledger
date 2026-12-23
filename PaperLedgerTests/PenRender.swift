import XCTest
import SwiftUI
@testable import PaperLedger

/// 笔触 × 粗细 × 几种样式的效果图（人工检查用，同时确保渲染不崩）
final class PenRender: XCTestCase {
    @MainActor func testRenderPens() throws {
        let view = VStack(alignment: .leading, spacing: 14) {
            ForEach(PenKind.allCases) { pen in
                HStack(spacing: 18) {
                    Text(pen.title).font(Theme.handBold(16)).frame(width: 44)
                    ForEach([0.0, 0.5, 1.0], id: \.self) { w in
                        DecoratedText(text: "今天好开心", inkHex: "#3A3631", fontSize: 22, pen: pen, penWeight: w)
                    }
                    DecoratedText(text: "吃面", inkHex: "#3D6FA8", frame: .speech, fontSize: 18, pen: pen, penWeight: 0.6)
                    DecoratedText(text: "好吃", inkHex: "#C8553D", fontSize: 22, pen: pen, penWeight: 0.6)
                }
            }
        }
        .padding(16)
        .background(Theme.paper)
        let r = ImageRenderer(content: view)
        r.scale = 2
        let data = try XCTUnwrap(r.uiImage?.pngData())
        let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
        try data.write(to: URL(fileURLWithPath: dir).appendingPathComponent("pens.png"))
    }

    /// 火漆章预览：纸面上 4 列排开，再放大看一个
    @MainActor func testRenderWax() throws {
        let wax = DecorPresets.stamps.filter { $0.style == .wax }
        // 素材名写错不会报错、只会画成空白，这里逐个确认存在
        for s in wax { XCTAssertNotNil(UIImage(named: "wax-" + s.text), s.text) }
        let view = VStack(spacing: 18) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(80)), count: 4), spacing: 16) {
                ForEach(wax, id: \.self) { s in StampView(text: s.text, colorHex: s.hex, style: .wax) }
            }
            ForEach([StampStyle.yang, .yin], id: \.self) { st in
                HStack(alignment: .center, spacing: 14) {
                    ForEach(DecorPresets.stamps.filter { $0.style == st }, id: \.self) { s in
                        StampView(text: s.text, colorHex: s.hex, style: st)
                    }
                }
            }
            HStack(spacing: 20) {
                WaxSealView(content: "lion", colorHex: "#C59B3A", size: 160)
                WaxSealView(content: "fleur-de-lys", colorHex: "#7B1E2E", size: 160)
            }
        }
        .padding(20)
        .background(Theme.paper)
        let r = ImageRenderer(content: view)
        r.scale = 2
        let data = try XCTUnwrap(r.uiImage?.pngData())
        let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()
        try data.write(to: URL(fileURLWithPath: dir).appendingPathComponent("wax.png"))
    }
}
