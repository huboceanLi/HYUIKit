import UIKit

/// 对布局转场曲线的独立描述，时长单位为秒。
public enum ListViewAnimationCurve {
    /// 默认弹簧。
    case spring(duration: Double)
    /// 使用标准动画，可选指定时长。
    case standard(duration: Double?)
    /// 使用两个控制点指定三次贝塞尔曲线。
    case custom(duration: Double, Float, Float, Float, Float)
    /// A `CASpringAnimation` with explicit parameters, time-scaled so that it settles within `duration`.
    /// Mirrors `ContainedViewLayoutTransitionCurve.customSpring`, so list scrolling can share one spring with
    /// content that is animated through a `ContainedViewLayoutTransition`.
    case customSpring(
        duration: Double, mass: CGFloat, stiffness: CGFloat, damping: CGFloat,
        initialVelocity: CGFloat)
}
