import SwiftUI

/// 自绘滑杆：米色胶囊轨道，从 origin（比如 0°）往当前值方向填主题色，纸色圆钮带主题色描边。
/// 拖动或点轨道任意位置都能调；读屏可上下滑按 accessibilityStep 调整
struct PaperSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    /// 填充的起点：旋转用 0，填充向左或向右延伸
    var origin: Double? = nil
    var accessibilityStep: Double = 1
    var accessibilityUnit = ""
    /// 松手（或读屏调整完一步）：值定下来了。拖动中每一帧都写 value，
    /// 改动代价大的（比如要重画一排预览）可以只在这里提交
    var onRelease: () -> Void = {}

    @State private var dragging = false
    private let thumb: CGFloat = 26
    private let track: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            let usable = geo.size.width - thumb
            let x = { (v: Double) -> CGFloat in
                thumb / 2 + CGFloat((v - range.lowerBound) / (range.upperBound - range.lowerBound)) * usable
            }
            let start = x(origin ?? range.lowerBound), now = x(value)

            ZStack(alignment: .leading) {
                Capsule().fill(Theme.desk).frame(height: track)
                Capsule().fill(Theme.accent)
                    .frame(width: abs(now - start), height: track)
                    .offset(x: min(start, now))
                if let origin {
                    Rectangle().fill(Theme.inkSoft.opacity(0.5))
                        .frame(width: 1.5, height: track + 8)
                        .offset(x: x(origin) - 0.75)
                }
                Circle()
                    .fill(Theme.paper)
                    .overlay(Circle().stroke(Theme.accent, lineWidth: 2.5))
                    .frame(width: thumb, height: thumb)
                    .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                    .scaleEffect(dragging ? 1.15 : 1)
                    .offset(x: now - thumb / 2)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        dragging = true
                        let t = Double(min(max((g.location.x - thumb / 2) / usable, 0), 1))
                        value = range.lowerBound + t * (range.upperBound - range.lowerBound)
                    }
                    .onEnded { _ in dragging = false; onRelease() }
            )
            .animation(.snappy(duration: 0.15), value: dragging)
        }
        .frame(height: 34)
        .accessibilityElement()
        .accessibilityValue("\(Int(value.rounded()))\(accessibilityUnit)")
        .accessibilityAdjustableAction { dir in
            switch dir {
            case .increment: value = min(value + accessibilityStep, range.upperBound)
            case .decrement: value = max(value - accessibilityStep, range.lowerBound)
            @unknown default: break
            }
            onRelease()
        }
    }
}
