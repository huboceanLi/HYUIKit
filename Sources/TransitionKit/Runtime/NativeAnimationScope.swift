import ObjectiveC
import UIKit

/// UIKit 在提交 UIView 动画时才创建具体的图层动画。只在这段同步调用内应用指定曲线。
struct NativeAnimationScope {
    private let curve: ComponentTransition.Animation.Curve
    private let duration: Double

    // 只在主线程读写。嵌套动画返回时恢复外层参数，不让参数泄漏到下一次提交。
    fileprivate static var current: NativeAnimationScope?

    static func perform(
        curve: ComponentTransition.Animation.Curve, duration: Double, changes: () -> Void
    ) {
        precondition(Thread.isMainThread)
        _ = installOnce
        let previous = current
        current = NativeAnimationScope(curve: curve, duration: duration)
        defer { current = previous }
        changes()
    }

    // 仅首次调用带弹簧或自定义曲线的 animateView 时安装。避免在 +load 中干预宿主。
    private static let installOnce: Void = {
        guard
            let original = class_getInstanceMethod(CALayer.self, #selector(CALayer.add(_:forKey:))),
            let replacement = class_getInstanceMethod(
                CALayer.self, #selector(CALayer.tkAddAnimation(_:forKey:)))
        else { return }
        method_exchangeImplementations(original, replacement)
    }()

    fileprivate func adjusted(_ source: CASpringAnimation) -> CABasicAnimation {
        let result: CABasicAnimation
        switch curve {
        case .bounce(let stiffness, let damping):
            guard duration > 0, let keyPath = source.keyPath else { return source }
            let spring = makeSpringBounceAnimation(keyPath, 0, damping)
            spring.stiffness = stiffness
            spring.speed = source.speed * Float(spring.duration / duration)
            result = spring
        case .custom(let x1, let y1, let x2, let y2):
            result = timedAnimation(
                source, timing: CAMediaTimingFunction(controlPoints: x1, y1, x2, y2))
        case .spring:
            // 保留系统原生弹簧和新系统材质动画使用的特殊时长。
            if abs(source.duration - 0.5) <= 0.0001 { return source }
            if #available(iOS 26.0, *), abs(source.duration - 0.3832) <= 0.0001 { return source }
            result = timedAnimation(
                source, timing: CAMediaTimingFunction(controlPoints: 0.38, 0.7, 0.125, 1))
        default:
            return source
        }

        result.fromValue = source.fromValue
        result.toValue = source.toValue
        result.byValue = source.byValue
        result.isAdditive = source.isAdditive
        result.isRemovedOnCompletion = source.isRemovedOnCompletion
        result.fillMode = source.fillMode
        result.beginTime = source.beginTime
        result.timeOffset = source.timeOffset
        result.repeatCount = source.repeatCount
        result.autoreverses = source.autoreverses
        return result
    }

    private func timedAnimation(_ source: CASpringAnimation, timing: CAMediaTimingFunction)
        -> CABasicAnimation
    {
        let animation = CABasicAnimation(keyPath: source.keyPath)
        animation.duration = source.duration
        animation.timingFunction = timing
        let factor = Float(UIView.animationDurationFactor())
        animation.speed = factor == 0 ? source.speed : source.speed / factor
        return animation
    }
}

extension CALayer {
    @objc fileprivate dynamic func tkAddAnimation(_ animation: CAAnimation, forKey key: NSString?) {
        // 交换后同名调用会进入安装前的实现。后台绘制和作用域外的动画原样转发。
        if Thread.isMainThread, let scope = NativeAnimationScope.current,
            let spring = animation as? CASpringAnimation
        {
            tkAddAnimation(scope.adjusted(spring), forKey: key)
        } else {
            tkAddAnimation(animation, forKey: key)
        }
    }
}
