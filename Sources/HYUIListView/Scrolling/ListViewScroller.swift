import UIKit

public final class HYListViewScroller: UIScrollView, UIGestureRecognizerDelegate {
    var limitsPanToVertical = false

    override public init(frame: CGRect) {
        super.init(frame: frame)

        self.scrollsToTop = false
        self.contentInsetAdjustmentBehavior = .never
    }

    required public init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        if otherGestureRecognizer is HYListViewTapGestureRecognizer {
            return true
        }
        return false
    }

    override public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer)
        -> Bool
    {
        if limitsPanToVertical, let pan = gestureRecognizer as? UIPanGestureRecognizer {
            let velocity = pan.velocity(in: pan.view)
            let delta = velocity == .zero ? pan.translation(in: pan.view) : velocity
            if abs(delta.x) > abs(delta.y) { return false }
        }
        if gestureRecognizer is UIPanGestureRecognizer,
            let gestureRecognizers = gestureRecognizer.view?.gestureRecognizers
        {
            for otherGestureRecognizer in gestureRecognizers {
                if otherGestureRecognizer !== gestureRecognizer,
                    let panGestureRecognizer = otherGestureRecognizer as? UIPanGestureRecognizer,
                    panGestureRecognizer.minimumNumberOfTouches == 2
                {
                    return gestureRecognizer.numberOfTouches < 2
                }
            }

            if let view = gestureRecognizer.view?.hitTest(
                gestureRecognizer.location(in: gestureRecognizer.view), with: nil) as? UIControl
            {
                // 整行按钮可随拖动取消点击。滑块等连续控件仍独占跟踪中的触摸。
                return view is UIButton || !view.isTracking
            }

            return true
        } else {
            return true
        }
    }

    override public func touchesShouldCancel(in view: UIView) -> Bool {
        return true
    }

    var forceDecelerating = false
    public override var isDecelerating: Bool {
        return self.forceDecelerating || super.isDecelerating
    }
}
