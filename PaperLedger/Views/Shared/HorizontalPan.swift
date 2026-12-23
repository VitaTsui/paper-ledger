import SwiftUI
import UIKit

/// 只认横向的拖动手势。
/// SwiftUI 的 DragGesture 分不出方向：放在列表行上时，手指往上滑但稍微带点横向，它也会先认出来，把列表的滚动取消掉，
/// 表现为「上下滑一开始卡住、滑不动」。这里用 UIKit 的平移手势，起手那一刻看速度方向，竖向的直接放弃、交给列表滚动。
/// 位移按窗口坐标量：被拖的视图本身跟着手指移动，用自身坐标量会来回跳。
/// 位移从手势被认出的那一刻算起（和系统滚动视图一样）：认出前手指已走的那几点不算进去，被拖的视图从原地开始跟手，不会起手先跳一截
struct HorizontalPan: UIGestureRecognizerRepresentable {
    /// 关掉时完全不参与识别，触摸全部交给下面的视图（例如选中元素时拖动它）
    var isEnabled: Bool = true
    /// 和其他手势同时识别。默认不：放在列表行上时要和列表滚动互斥。
    /// 挂在一片含有子视图手势的区域上时要打开：子视图上的 SwiftUI 手势（点按、长按）在 UIKit 里是同一个识别器，
    /// 默认互斥的话，手指一落在子视图上，这个平移手势连「要不要开始」都不会被询问，永远识别不了
    var simultaneous: Bool = false
    var onChanged: (CGFloat) -> Void
    /// (位移, 速度)
    var onEnded: (CGFloat, CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let g = UIPanGestureRecognizer()
        g.delegate = context.coordinator
        g.isEnabled = isEnabled
        context.coordinator.simultaneous = simultaneous
        return g
    }

    func updateUIGestureRecognizer(_ g: UIPanGestureRecognizer, context: Context) {
        g.isEnabled = isEnabled
        context.coordinator.simultaneous = simultaneous
    }

    func handleUIGestureRecognizerAction(_ g: UIPanGestureRecognizer, context: Context) {
        let raw = g.translation(in: g.view?.window).x
        let x = raw - context.coordinator.origin
        switch g.state {
        case .began: context.coordinator.origin = raw
        case .changed: onChanged(x)
        case .ended: onEnded(x, g.velocity(in: g.view?.window).x)
        case .cancelled, .failed: onEnded(0, 0)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var simultaneous = false
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            simultaneous
        }
        /// 手势被认出时手指已经走过的横向距离
        var origin: CGFloat = 0
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let pan = g as? UIPanGestureRecognizer else { return true }
            let v = pan.velocity(in: pan.view)
            return abs(v.x) > abs(v.y) * 1.2
        }
    }
}
