import Foundation
import HYAsyncDisplayKit
import UIKit

extension CGRect {
    /// 当前矩形的中心点，仅供 `HYListViewProtocol` 布局动画内部使用。
    var hyListViewCenter: CGPoint {
        return CGPoint(x: self.midX, y: self.midY)
    }
}

/// 直接比较图层存储的位置和边界。反推 frame 的浮点误差可能让相同布局反复启动动画。
func hyListViewLayerIsAlreadyAtFrame(_ layer: CALayer, _ frame: CGRect) -> Bool {
    guard CATransform3DIsIdentity(layer.transform) else {
        return layer.frame.equalTo(frame)
    }
    let anchorPoint = layer.anchorPoint
    let expectedPosition = CGPoint(
        x: frame.minX + frame.width * anchorPoint.x,
        y: frame.minY + frame.height * anchorPoint.y
    )
    // The setter keeps the existing bounds origin and replaces only the size.
    let expectedBounds = CGRect(origin: layer.bounds.origin, size: frame.size)
    return layer.position == expectedPosition && layer.bounds == expectedBounds
}

public enum HYContainedViewLayoutTransitionCurve: Equatable, Hashable {
    case linear
    case easeInOut
    case easeIn
    case spring
    case customSpring(
        mass: CGFloat = 5.0, stiffness: CGFloat = 900.0, damping: CGFloat, initialVelocity: CGFloat)
    case custom(Float, Float, Float, Float)

    public static var slide: HYContainedViewLayoutTransitionCurve {
        return .custom(0.33, 0.52, 0.25, 0.99)
    }
}

extension HYContainedViewLayoutTransitionCurve {
    public func solve(at offset: CGFloat) -> CGFloat {
        switch self {
        case .linear:
            return offset
        case .easeInOut:
            return hyListViewAnimationCurveEaseInOut(offset)
        case .easeIn:
            return hyListViewAnimationCurveEaseIn(offset)
        case .spring:
            return hyListViewAnimationCurveSystem(offset)
        case .customSpring(let mass, let stiffness, let damping, let initialVelocity):
            return hyListViewCustomSpringCurveValue(
                mass: mass, stiffness: stiffness, damping: damping,
                initialVelocity: initialVelocity, at: offset)
        case .custom(let c1x, let c1y, let c2x, let c2y):
            return hyListViewBezierPoint(
                CGFloat(c1x), CGFloat(c1y), CGFloat(c2x), CGFloat(c2y), offset)
        }
    }
}

/// Caches one solver `CASpringAnimation` per distinct parameter set: `solve(at:)` is sampled per frame by
/// display-link driven animations, and building a spring animation each time would be wasteful.
private final class HYListViewCustomSpringCurveSolverCache {
    private struct Key: Hashable {
        let mass: CGFloat
        let stiffness: CGFloat
        let damping: CGFloat
        let initialVelocity: CGFloat
    }

    private let lock = NSLock()
    private var animations: [Key: CASpringAnimation] = [:]

    func animation(mass: CGFloat, stiffness: CGFloat, damping: CGFloat, initialVelocity: CGFloat)
        -> CASpringAnimation
    {
        let key = Key(
            mass: mass, stiffness: stiffness, damping: damping, initialVelocity: initialVelocity)
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        if let animation = self.animations[key] {
            return animation
        }
        let animation = CASpringAnimation(keyPath: "position")
        animation.mass = mass
        animation.stiffness = stiffness
        animation.damping = damping
        animation.initialVelocity = initialVelocity
        // `hyListViewSpringAnimationValue` takes a fraction of the animation's duration; `CALayer.hyListViewMakeAnimation` runs
        // custom springs with `duration = settlingDuration` (then time-scales them), so sampling the same
        // normalized time here reproduces the on-screen curve.
        animation.duration = animation.settlingDuration
        if self.animations.count >= 32 {
            self.animations.removeAll()
        }
        self.animations[key] = animation
        return animation
    }
}

private let hyListViewCustomSpringCurveSolverCache = HYListViewCustomSpringCurveSolverCache()

/// Value of a `.customSpring` curve at normalized time `t` (0.0 ... 1.0 maps onto the spring's settling duration).
func hyListViewCustomSpringCurveValue(
    mass: CGFloat, stiffness: CGFloat, damping: CGFloat, initialVelocity: CGFloat, at t: CGFloat
) -> CGFloat {
    if t <= 0.0 {
        return 0.0
    }
    if t >= 1.0 {
        return 1.0
    }
    let animation = hyListViewCustomSpringCurveSolverCache.animation(
        mass: mass, stiffness: stiffness, damping: damping, initialVelocity: initialVelocity)
    return hyListViewSpringAnimationValue(animation: animation, progress: t)
}

extension HYContainedViewLayoutTransitionCurve {
    public var timingFunction: String {
        switch self {
        case .linear:
            return CAMediaTimingFunctionName.linear.rawValue
        case .easeInOut:
            return CAMediaTimingFunctionName.easeInEaseOut.rawValue
        case .easeIn:
            return CAMediaTimingFunctionName.easeIn.rawValue
        case .spring:
            return hyCAMediaTimingFunctionSpring
        case .customSpring(let mass, let stiffness, let damping, let initialVelocity):
            return
                "\(hyCAMediaTimingFunctionCustomSpringPrefix)_\(mass)_\(stiffness)_\(damping)_\(initialVelocity)"
        case .custom:
            return CAMediaTimingFunctionName.easeInEaseOut.rawValue
        }
    }

    public var mediaTimingFunction: CAMediaTimingFunction? {
        switch self {
        case .linear:
            return nil
        case .easeInOut:
            return nil
        case .easeIn:
            return nil
        case .spring:
            return nil
        case .customSpring:
            return nil
        case .custom(let p1, let p2, let p3, let p4):
            return CAMediaTimingFunction(controlPoints: p1, p2, p3, p4)
        }
    }

}

public enum HYContainedViewLayoutTransition {
    case immediate
    case animated(duration: Double, curve: HYContainedViewLayoutTransitionCurve)

    public var isAnimated: Bool {
        if case .immediate = self {
            return false
        } else {
            return true
        }
    }
}

extension CGRect {
    var ensuredValid: CGRect {
        if !ASIsCGRectValidForLayout(CGRect(origin: CGPoint(), size: self.size)) {
            return CGRect()
        }
        if !ASIsCGPositionValidForLayout(self.origin) {
            return CGRect()
        }
        return self
    }
}

extension HYContainedViewLayoutTransition {
    public func animation() -> CABasicAnimation? {
        switch self {
        case .immediate:
            return nil
        case .animated(let duration, let curve):
            let animation = CALayer().hyListViewMakeAnimation(
                from: 0.0 as NSNumber, to: 1.0 as NSNumber, keyPath: "position",
                timingFunction: curve.timingFunction, duration: duration, delay: 0.0,
                mediaTimingFunction: curve.mediaTimingFunction, removeOnCompletion: false,
                additive: false, completion: { _ in })
            return animation as? CABasicAnimation
        }
    }

    public func updateFrame(
        node: ASDisplayNode, frame: CGRect, force: Bool = false,
        beginWithCurrentState: Bool = false, delay: Double = 0.0,
        completion: ((Bool) -> Void)? = nil
    ) {
        if frame.origin.x.isNaN {
            return
        }
        if frame.origin.y.isNaN {
            return
        }
        if frame.size.width.isNaN {
            return
        }
        if frame.size.width < 0.0 {
            return
        }
        if frame.size.height.isNaN {
            return
        }
        if frame.size.height < 0.0 {
            return
        }
        if !ASIsCGRectValidForLayout(CGRect(origin: CGPoint(), size: frame.size)) {
            return
        }
        if !ASIsCGPositionValidForLayout(frame.origin) {
            return
        }

        if hyListViewLayerIsAlreadyAtFrame(node.layer, frame) && !force {
            completion?(true)
        } else {
            switch self {
            case .immediate:
                node.layer.removeAnimation(forKey: "position")
                node.layer.removeAnimation(forKey: "bounds")
                node.frame = frame
                if let completion = completion {
                    completion(true)
                }
            case .animated(let duration, let curve):
                let previousFrame: CGRect
                if beginWithCurrentState,
                    node.layer.animation(forKey: "position") != nil
                        || node.layer.animation(forKey: "bounds") != nil,
                    let presentation = node.layer.presentation()
                {
                    previousFrame = presentation.frame
                } else {
                    previousFrame = node.frame
                }
                node.frame = frame
                node.layer.hyListViewAnimateFrame(
                    from: previousFrame, to: frame, duration: duration, delay: delay,
                    timingFunction: curve.timingFunction,
                    mediaTimingFunction: curve.mediaTimingFunction, force: force,
                    completion: { result in
                        if let completion = completion {
                            completion(result)
                        }
                    })
            }
        }
    }

    public func updateBounds(
        node: ASDisplayNode, bounds: CGRect, force: Bool = false,
        beginWithCurrentState: Bool = false, completion: ((Bool) -> Void)? = nil
    ) {
        if node.bounds.equalTo(bounds) && !force {
            completion?(true)
        } else {
            switch self {
            case .immediate:
                node.layer.removeAnimation(forKey: "bounds")
                node.bounds = bounds
                if let completion = completion {
                    completion(true)
                }
            case .animated(let duration, let curve):
                let previousBounds: CGRect
                if beginWithCurrentState, node.layer.animation(forKey: "bounds") != nil,
                    let presentation = node.layer.presentation()
                {
                    previousBounds = presentation.bounds
                } else {
                    previousBounds = node.bounds
                }
                node.bounds = bounds
                node.layer.hyListViewAnimateBounds(
                    from: previousBounds, to: bounds, duration: duration,
                    timingFunction: curve.timingFunction,
                    mediaTimingFunction: curve.mediaTimingFunction, force: force,
                    completion: { result in
                        if let completion = completion {
                            completion(result)
                        }
                    })
            }
        }
    }

    public func updateBounds(
        layer: CALayer, bounds: CGRect, beginWithCurrentState: Bool = false, force: Bool = false,
        completion: ((Bool) -> Void)? = nil
    ) {
        if layer.bounds.equalTo(bounds) && !force {
            completion?(true)
        } else {
            switch self {
            case .immediate:
                layer.removeAnimation(forKey: "bounds")
                layer.bounds = bounds
                if let completion = completion {
                    completion(true)
                }
            case .animated(let duration, let curve):
                let previousBounds: CGRect
                if beginWithCurrentState, layer.animation(forKey: "bounds") != nil,
                    let presentation = layer.presentation()
                {
                    previousBounds = presentation.bounds
                } else {
                    previousBounds = layer.bounds
                }
                layer.bounds = bounds
                layer.hyListViewAnimateBounds(
                    from: previousBounds, to: bounds, duration: duration,
                    timingFunction: curve.timingFunction,
                    mediaTimingFunction: curve.mediaTimingFunction, force: force,
                    completion: { result in
                        if let completion = completion {
                            completion(result)
                        }
                    })
            }
        }
    }

    public func updatePosition(
        node: ASDisplayNode, position: CGPoint, beginWithCurrentState: Bool = false,
        completion: ((Bool) -> Void)? = nil
    ) {
        if node.position.equalTo(position) {
            completion?(true)
        } else {
            switch self {
            case .immediate:
                node.layer.removeAnimation(forKey: "position")
                node.position = position
                if let completion = completion {
                    completion(true)
                }
            case .animated(let duration, let curve):
                let previousPosition: CGPoint
                if beginWithCurrentState, node.layer.animation(forKey: "position") != nil,
                    let presentation = node.layer.presentation()
                {
                    previousPosition = presentation.position
                } else {
                    previousPosition = node.position
                }
                node.position = position
                node.layer.hyListViewAnimatePosition(
                    from: previousPosition, to: position, duration: duration,
                    timingFunction: curve.timingFunction,
                    mediaTimingFunction: curve.mediaTimingFunction,
                    completion: { result in
                        if let completion = completion {
                            completion(result)
                        }
                    })
            }
        }
    }

    public func updatePosition(
        layer: CALayer, position: CGPoint, force: Bool = false, beginFromCurrentState: Bool = false,
        completion: ((Bool) -> Void)? = nil
    ) {
        if layer.position.equalTo(position) && !force {
            completion?(true)
        } else {
            switch self {
            case .immediate:
                layer.removeAnimation(forKey: "position")
                layer.position = position
                if let completion = completion {
                    completion(true)
                }
            case .animated(let duration, let curve):
                let previousPosition: CGPoint
                if beginFromCurrentState, let animationKeys = layer.animationKeys(),
                    animationKeys.contains(where: { key in
                        guard let animation = layer.animation(forKey: key) as? CAPropertyAnimation
                        else {
                            return false
                        }
                        if animation.keyPath == "position" {
                            return true
                        } else {
                            return false
                        }
                    })
                {
                    previousPosition = layer.presentation()?.position ?? layer.position
                } else {
                    previousPosition = layer.position
                }

                layer.position = position
                layer.hyListViewAnimatePosition(
                    from: previousPosition, to: position, duration: duration,
                    timingFunction: curve.timingFunction,
                    mediaTimingFunction: curve.mediaTimingFunction,
                    completion: { result in
                        if let completion = completion {
                            completion(result)
                        }
                    })
            }
        }
    }

    public func hyListViewAnimatePosition(
        layer: CALayer, from fromValue: CGPoint, to toValue: CGPoint,
        removeOnCompletion: Bool = true, additive: Bool = false, completion: ((Bool) -> Void)? = nil
    ) {
        switch self {
        case .immediate:
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            layer.hyListViewAnimatePosition(
                from: fromValue, to: toValue, duration: duration,
                timingFunction: curve.timingFunction,
                mediaTimingFunction: curve.mediaTimingFunction,
                removeOnCompletion: removeOnCompletion, additive: additive,
                completion: { result in
                    if let completion = completion {
                        completion(result)
                    }
                })
        }
    }

    public func hyListViewAnimatePosition(
        node: ASDisplayNode, from position: CGPoint, completion: ((Bool) -> Void)? = nil
    ) {
        switch self {
        case .immediate:
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            node.layer.hyListViewAnimatePosition(
                from: position, to: node.position, duration: duration,
                timingFunction: curve.timingFunction,
                mediaTimingFunction: curve.mediaTimingFunction,
                completion: { result in
                    if let completion = completion {
                        completion(result)
                    }
                })
        }
    }

    public func hyListViewAnimatePosition(
        node: ASDisplayNode, to position: CGPoint, removeOnCompletion: Bool = true,
        additive: Bool = false, completion: ((Bool) -> Void)? = nil
    ) {
        if !additive && node.position.equalTo(position) {
            completion?(true)
        } else {
            switch self {
            case .immediate:
                if let completion = completion {
                    completion(true)
                }
            case .animated(let duration, let curve):
                node.layer.hyListViewAnimatePosition(
                    from: additive ? CGPoint() : node.position, to: position, duration: duration,
                    timingFunction: curve.timingFunction,
                    mediaTimingFunction: curve.mediaTimingFunction,
                    removeOnCompletion: removeOnCompletion, additive: additive,
                    completion: { result in
                        if let completion = completion {
                            completion(result)
                        }
                    })
            }
        }
    }

    public func animatePositionWithKeyframes(
        node: ASDisplayNode, keyframes: [CGPoint], removeOnCompletion: Bool = true,
        additive: Bool = false, completion: ((Bool) -> Void)? = nil
    ) {
        self.animatePositionWithKeyframes(
            layer: node.layer, keyframes: keyframes, removeOnCompletion: removeOnCompletion,
            additive: additive, completion: completion)
    }

    public func animatePositionWithKeyframes(
        layer: CALayer, keyframes: [CGPoint], removeOnCompletion: Bool = true,
        additive: Bool = false, completion: ((Bool) -> Void)? = nil
    ) {
        switch self {
        case .immediate:
            completion?(true)
        case .animated(let duration, let curve):
            layer.hyListViewAnimateKeyframes(
                values: keyframes.map(NSValue.init(cgPoint:)), duration: duration,
                keyPath: "position", timingFunction: curve.timingFunction,
                mediaTimingFunction: curve.mediaTimingFunction,
                removeOnCompletion: removeOnCompletion,
                completion: { value in
                    completion?(value)
                })
        }
    }

    public func hyListViewAnimateFrame(
        node: ASDisplayNode, from frame: CGRect, to toFrame: CGRect? = nil,
        removeOnCompletion: Bool = true, additive: Bool = false, completion: ((Bool) -> Void)? = nil
    ) {
        switch self {
        case .immediate:
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            node.layer.hyListViewAnimateFrame(
                from: frame, to: toFrame ?? node.layer.frame, duration: duration,
                timingFunction: curve.timingFunction,
                mediaTimingFunction: curve.mediaTimingFunction,
                removeOnCompletion: removeOnCompletion, additive: additive,
                completion: { result in
                    if let completion = completion {
                        completion(result)
                    }
                })
        }
    }

    public func hyListViewAnimateFrame(
        layer: CALayer, from frame: CGRect, to toFrame: CGRect? = nil, delay: Double = 0.0,
        removeOnCompletion: Bool = true, additive: Bool = false, completion: ((Bool) -> Void)? = nil
    ) {
        switch self {
        case .immediate:
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            layer.hyListViewAnimateFrame(
                from: frame, to: toFrame ?? layer.frame, duration: duration, delay: delay,
                timingFunction: curve.timingFunction,
                mediaTimingFunction: curve.mediaTimingFunction,
                removeOnCompletion: removeOnCompletion, additive: additive,
                completion: { result in
                    if let completion = completion {
                        completion(result)
                    }
                })
        }
    }

    public func hyListViewAnimateBounds(
        layer: CALayer, from bounds: CGRect, removeOnCompletion: Bool = true,
        completion: ((Bool) -> Void)? = nil
    ) {
        switch self {
        case .immediate:
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            layer.hyListViewAnimateBounds(
                from: bounds, to: layer.bounds, duration: duration,
                timingFunction: curve.timingFunction,
                mediaTimingFunction: curve.mediaTimingFunction,
                removeOnCompletion: removeOnCompletion,
                completion: { result in
                    if let completion = completion {
                        completion(result)
                    }
                })
        }
    }

    /// 垂直偏移结束或中断时通知调用方，未播放动画时同步完成。
    public func animateOffsetAdditive(
        node: ASDisplayNode, offset: CGFloat, completion: ((Bool) -> Void)? = nil
    ) {
        switch self {
        case .immediate:
            completion?(true)
        case .animated(let duration, let curve):
            node.layer.hyListViewAnimateBoundsOriginYAdditive(
                from: offset, to: 0.0, duration: duration,
                timingFunction: curve.timingFunction,
                mediaTimingFunction: curve.mediaTimingFunction, completion: completion)
        }
    }

    public func animateOffsetAdditive(node: ASDisplayNode, offset: CGPoint) {
        switch self {
        case .immediate:
            break
        case .animated(let duration, let curve):
            node.layer.hyListViewAnimateBoundsOriginAdditive(
                from: offset, to: CGPoint(), duration: duration,
                timingFunction: curve.timingFunction, mediaTimingFunction: curve.mediaTimingFunction
            )
        }
    }

    public func animateOffsetAdditive(
        layer: CALayer, offset: CGFloat, completion: (() -> Void)? = nil
    ) {
        switch self {
        case .immediate:
            completion?()
        case .animated(let duration, let curve):
            layer.hyListViewAnimateBoundsOriginYAdditive(
                from: offset, to: 0.0, duration: duration, timingFunction: curve.timingFunction,
                mediaTimingFunction: curve.mediaTimingFunction,
                completion: { _ in
                    completion?()
                })
        }
    }

    public func animatePositionAdditive(
        node: ASDisplayNode, offset: CGFloat, removeOnCompletion: Bool = true,
        completion: @escaping (Bool) -> Void
    ) {
        switch self {
        case .immediate:
            completion(true)
        case .animated(let duration, let curve):
            node.layer.hyListViewAnimatePosition(
                from: CGPoint(x: 0.0, y: offset), to: CGPoint(), duration: duration,
                timingFunction: curve.timingFunction,
                mediaTimingFunction: curve.mediaTimingFunction,
                removeOnCompletion: removeOnCompletion, additive: true, completion: completion)
        }
    }

    public func animatePositionAdditive(
        layer: CALayer, offset: CGFloat, delay: Double = 0.0, removeOnCompletion: Bool = true,
        completion: @escaping (Bool) -> Void
    ) {
        switch self {
        case .immediate:
            completion(true)
        case .animated(let duration, let curve):
            layer.hyListViewAnimatePosition(
                from: CGPoint(x: 0.0, y: offset), to: CGPoint(), duration: duration, delay: delay,
                timingFunction: curve.timingFunction,
                mediaTimingFunction: curve.mediaTimingFunction,
                removeOnCompletion: removeOnCompletion, additive: true, completion: completion)
        }
    }

    public func animatePositionAdditive(
        node: ASDisplayNode, offset: CGPoint, delay: Double = 0.0, removeOnCompletion: Bool = true,
        completion: (() -> Void)? = nil
    ) {
        switch self {
        case .immediate:
            completion?()
        case .animated(let duration, let curve):
            node.layer.hyListViewAnimatePosition(
                from: offset, to: CGPoint(), duration: duration, delay: delay,
                timingFunction: curve.timingFunction,
                mediaTimingFunction: curve.mediaTimingFunction,
                removeOnCompletion: removeOnCompletion, additive: true,
                completion: { _ in
                    completion?()
                })
        }
    }

    public func animatePositionAdditive(
        layer: CALayer, offset: CGPoint, to toOffset: CGPoint = CGPoint(),
        removeOnCompletion: Bool = true, completion: ((Bool) -> Void)? = nil
    ) {
        switch self {
        case .immediate:
            completion?(true)
        case .animated(let duration, let curve):
            layer.hyListViewAnimatePosition(
                from: offset, to: toOffset, duration: duration,
                timingFunction: curve.timingFunction,
                mediaTimingFunction: curve.mediaTimingFunction,
                removeOnCompletion: removeOnCompletion, additive: true,
                completion: { result in
                    completion?(result)
                })
        }
    }

    public func updateFrame(
        view: UIView, frame: CGRect, force: Bool = false, beginWithCurrentState: Bool = false,
        delay: Double = 0.0, completion: ((Bool) -> Void)? = nil
    ) {
        if frame.origin.x.isNaN {
            return
        }
        if frame.origin.y.isNaN {
            return
        }
        if frame.size.width.isNaN {
            return
        }
        if frame.size.width < 0.0 {
            return
        }
        if frame.size.height.isNaN {
            return
        }
        if frame.size.height < 0.0 {
            return
        }
        if !ASIsCGRectValidForLayout(CGRect(origin: CGPoint(), size: frame.size)) {
            return
        }
        if !ASIsCGPositionValidForLayout(frame.origin) {
            return
        }

        if hyListViewLayerIsAlreadyAtFrame(view.layer, frame) && !force {
            completion?(true)
        } else {
            switch self {
            case .immediate:
                //view.layer.removeAnimation(forKey: "position")
                //view.layer.removeAnimation(forKey: "bounds")
                view.frame = frame
                if let completion = completion {
                    completion(true)
                }
            case .animated(let duration, let curve):
                let previousFrame: CGRect
                if beginWithCurrentState,
                    view.layer.animation(forKey: "position") != nil
                        || view.layer.animation(forKey: "bounds") != nil,
                    let presentation = view.layer.presentation()
                {
                    previousFrame = presentation.frame
                } else {
                    previousFrame = view.frame
                }
                view.frame = frame
                view.layer.hyListViewAnimateFrame(
                    from: previousFrame, to: frame, duration: duration, delay: delay,
                    timingFunction: curve.timingFunction,
                    mediaTimingFunction: curve.mediaTimingFunction, force: force,
                    completion: { result in
                        if let completion = completion {
                            completion(result)
                        }
                    })
            }
        }
    }

    public func updateFrame(
        layer: CALayer, frame: CGRect, beginWithCurrentState: Bool = false, delay: Double = 0.0,
        completion: ((Bool) -> Void)? = nil
    ) {
        if hyListViewLayerIsAlreadyAtFrame(layer, frame) {
            completion?(true)
        } else {
            switch self {
            case .immediate:
                layer.removeAnimation(forKey: "position")
                layer.removeAnimation(forKey: "bounds")
                if let view = layer.delegate as? UIView {
                    view.frame = frame
                } else {
                    layer.frame = frame
                }
                if let completion = completion {
                    completion(true)
                }
            case .animated(let duration, let curve):
                let previousFrame: CGRect
                if beginWithCurrentState,
                    layer.animation(forKey: "position") != nil
                        || layer.animation(forKey: "bounds") != nil,
                    let presentation = layer.presentation()
                {
                    previousFrame = presentation.frame
                } else {
                    previousFrame = layer.frame
                }
                layer.frame = frame
                layer.hyListViewAnimateFrame(
                    from: previousFrame, to: frame, duration: duration, delay: delay,
                    timingFunction: curve.timingFunction,
                    mediaTimingFunction: curve.mediaTimingFunction,
                    completion: { result in
                        if let completion = completion {
                            completion(result)
                        }
                    })
            }
        }
    }

    public func updateAlpha(
        node: ASDisplayNode, alpha: CGFloat, beginWithCurrentState: Bool = false,
        force: Bool = false, delay: Double = 0.0, completion: ((Bool) -> Void)? = nil
    ) {
        if node.layer.opacity == Float(alpha) && !force {
            if let completion = completion {
                completion(true)
            }
            return
        }

        switch self {
        case .immediate:
            node.alpha = alpha
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            let previousAlpha: Float
            if beginWithCurrentState, let presentation = node.layer.presentation() {
                previousAlpha = presentation.opacity
            } else {
                previousAlpha = node.layer.opacity
            }
            if alpha == 0.0 {
                node.layer.opacity = Float(alpha)
            } else {
                node.alpha = alpha
            }
            node.layer.hyListViewAnimateAlpha(
                from: CGFloat(previousAlpha), to: alpha, duration: duration, delay: delay,
                timingFunction: curve.timingFunction,
                mediaTimingFunction: curve.mediaTimingFunction,
                completion: { result in
                    if let completion = completion {
                        completion(result)
                    }
                })
        }
    }

    public func updateAlpha(
        layer: CALayer, alpha: CGFloat, beginWithCurrentState: Bool = false,
        completion: ((Bool) -> Void)? = nil
    ) {
        if layer.opacity.isEqual(to: Float(alpha)) {
            if let completion = completion {
                completion(true)
            }
            return
        }

        switch self {
        case .immediate:
            layer.opacity = Float(alpha)
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            let previousAlpha: Float
            if beginWithCurrentState, let presentation = layer.presentation() {
                previousAlpha = presentation.opacity
            } else {
                previousAlpha = layer.opacity
            }
            layer.opacity = Float(alpha)
            layer.hyListViewAnimateAlpha(
                from: CGFloat(previousAlpha), to: alpha, duration: duration,
                timingFunction: curve.timingFunction,
                mediaTimingFunction: curve.mediaTimingFunction,
                completion: { result in
                    if let completion = completion {
                        completion(result)
                    }
                })
        }
    }

    public func updateBackgroundColor(
        node: ASDisplayNode, color: UIColor, completion: ((Bool) -> Void)? = nil
    ) {
        if let nodeColor = node.backgroundColor, nodeColor.isEqual(color) {
            if let completion = completion {
                completion(true)
            }
            return
        }

        switch self {
        case .immediate:
            node.backgroundColor = color
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            if let nodeColor = node.backgroundColor {
                node.backgroundColor = color
                node.layer.hyListViewAnimate(
                    from: nodeColor.cgColor, to: color.cgColor, keyPath: "backgroundColor",
                    timingFunction: curve.timingFunction, duration: duration,
                    mediaTimingFunction: curve.mediaTimingFunction,
                    completion: { result in
                        if let completion = completion {
                            completion(result)
                        }
                    })
            } else {
                node.backgroundColor = color
                if let completion = completion {
                    completion(true)
                }
            }
        }
    }

    public func updateBackgroundColor(
        layer: CALayer, color: UIColor, completion: ((Bool) -> Void)? = nil
    ) {
        if let nodeColor = layer.backgroundColor, nodeColor == color.cgColor {
            if let completion = completion {
                completion(true)
            }
            return
        }

        switch self {
        case .immediate:
            layer.backgroundColor = color.cgColor
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            if let nodeColor = layer.backgroundColor {
                layer.backgroundColor = color.cgColor
                layer.hyListViewAnimate(
                    from: nodeColor, to: color.cgColor, keyPath: "backgroundColor",
                    timingFunction: curve.timingFunction, duration: duration,
                    mediaTimingFunction: curve.mediaTimingFunction,
                    completion: { result in
                        if let completion = completion {
                            completion(result)
                        }
                    })
            } else {
                layer.backgroundColor = color.cgColor
                if let completion = completion {
                    completion(true)
                }
            }
        }
    }

    public func updateCornerRadius(
        node: ASDisplayNode, cornerRadius: CGFloat, completion: ((Bool) -> Void)? = nil
    ) {
        if node.cornerRadius.isEqual(to: cornerRadius) {
            if let completion = completion {
                completion(true)
            }
            return
        }

        switch self {
        case .immediate:
            node.layer.removeAnimation(forKey: "cornerRadius")
            node.cornerRadius = cornerRadius
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            let previousCornerRadius = node.cornerRadius
            node.cornerRadius = cornerRadius
            node.layer.hyListViewAnimate(
                from: NSNumber(value: Float(previousCornerRadius)),
                to: NSNumber(value: Float(cornerRadius)), keyPath: "cornerRadius",
                timingFunction: curve.timingFunction, duration: duration,
                mediaTimingFunction: curve.mediaTimingFunction,
                completion: { result in
                    if let completion = completion {
                        completion(result)
                    }
                })
        }
    }

    public func updateCornerRadius(
        layer: CALayer, cornerRadius: CGFloat, completion: ((Bool) -> Void)? = nil
    ) {
        if layer.cornerRadius.isEqual(to: cornerRadius) {
            if let completion = completion {
                completion(true)
            }
            return
        }

        switch self {
        case .immediate:
            layer.removeAnimation(forKey: "cornerRadius")
            layer.cornerRadius = cornerRadius
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            let previousCornerRadius = layer.cornerRadius
            layer.cornerRadius = cornerRadius
            layer.hyListViewAnimate(
                from: NSNumber(value: Float(previousCornerRadius)),
                to: NSNumber(value: Float(cornerRadius)), keyPath: "cornerRadius",
                timingFunction: curve.timingFunction, duration: duration,
                mediaTimingFunction: curve.mediaTimingFunction,
                completion: { result in
                    if let completion = completion {
                        completion(result)
                    }
                })
        }
    }

    public func updateContentsRect(
        layer: CALayer, contentsRect: CGRect, completion: ((Bool) -> Void)? = nil
    ) {
        if layer.contentsRect == contentsRect {
            if let completion = completion {
                completion(true)
            }
            return
        }

        switch self {
        case .immediate:
            layer.contentsRect = contentsRect
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            let previousContentsRect = layer.contentsRect
            layer.contentsRect = contentsRect
            layer.hyListViewAnimate(
                from: NSValue(cgRect: previousContentsRect), to: NSValue(cgRect: contentsRect),
                keyPath: "contentsRect", timingFunction: curve.timingFunction, duration: duration,
                mediaTimingFunction: curve.mediaTimingFunction,
                completion: { result in
                    if let completion = completion {
                        completion(result)
                    }
                })
        }
    }

    public func animateTransformScale(
        node: ASDisplayNode, from fromScale: CGFloat, additive: Bool = false,
        completion: ((Bool) -> Void)? = nil
    ) {
        let t = node.layer.transform
        let currentScale = sqrt((t.m11 * t.m11) + (t.m12 * t.m12) + (t.m13 * t.m13))
        if currentScale.isEqual(to: fromScale) {
            if let completion = completion {
                completion(true)
            }
            return
        }

        switch self {
        case .immediate:
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            let calculatedFrom: CGFloat
            let calculatedTo: CGFloat
            if additive {
                calculatedFrom = fromScale - currentScale
                calculatedTo = 0.0
            } else {
                calculatedFrom = fromScale
                calculatedTo = currentScale
            }
            node.layer.hyListViewAnimateScale(
                from: calculatedFrom, to: calculatedTo, duration: duration,
                timingFunction: curve.timingFunction,
                mediaTimingFunction: curve.mediaTimingFunction, additive: additive,
                completion: { result in
                    if let completion = completion {
                        completion(result)
                    }
                })
        }
    }

    public func animateTransformScale(
        node: ASDisplayNode, from fromScale: CGPoint, delay: Double = 0.0,
        completion: ((Bool) -> Void)? = nil
    ) {
        switch self {
        case .immediate:
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            let calculatedFrom: CGPoint
            let calculatedTo: CGPoint

            calculatedFrom = fromScale
            calculatedTo = CGPoint(x: 1.0, y: 1.0)

            node.layer.hyListViewAnimateScaleX(
                from: calculatedFrom.x, to: calculatedTo.x, duration: duration, delay: delay,
                timingFunction: curve.timingFunction,
                mediaTimingFunction: curve.mediaTimingFunction,
                completion: { result in
                    if let completion = completion {
                        completion(result)
                    }
                })
            node.layer.hyListViewAnimateScaleY(
                from: calculatedFrom.y, to: calculatedTo.y, duration: duration, delay: delay,
                timingFunction: curve.timingFunction, mediaTimingFunction: curve.mediaTimingFunction
            )
        }
    }

    public func animateTransformScale(
        layer: CALayer, from fromScale: CGPoint, completion: ((Bool) -> Void)? = nil
    ) {
        switch self {
        case .immediate:
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            let calculatedFrom: CGPoint
            let calculatedTo: CGPoint

            calculatedFrom = fromScale
            calculatedTo = CGPoint(x: 1.0, y: 1.0)

            layer.hyListViewAnimateScaleX(
                from: calculatedFrom.x, to: calculatedTo.x, duration: duration,
                timingFunction: curve.timingFunction,
                mediaTimingFunction: curve.mediaTimingFunction,
                completion: { result in
                    if let completion = completion {
                        completion(result)
                    }
                })
            layer.hyListViewAnimateScaleY(
                from: calculatedFrom.y, to: calculatedTo.y, duration: duration,
                timingFunction: curve.timingFunction, mediaTimingFunction: curve.mediaTimingFunction
            )
        }
    }

    public func animateTransformScale(
        layer: CALayer, from fromScale: CGPoint, to toScale: CGPoint,
        completion: ((Bool) -> Void)? = nil
    ) {
        switch self {
        case .immediate:
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            let calculatedFrom: CGPoint
            let calculatedTo: CGPoint

            calculatedFrom = fromScale
            calculatedTo = toScale

            layer.hyListViewAnimateScaleX(
                from: calculatedFrom.x, to: calculatedTo.x, duration: duration,
                timingFunction: curve.timingFunction,
                mediaTimingFunction: curve.mediaTimingFunction,
                completion: { result in
                    if let completion = completion {
                        completion(result)
                    }
                })
            layer.hyListViewAnimateScaleY(
                from: calculatedFrom.y, to: calculatedTo.y, duration: duration,
                timingFunction: curve.timingFunction, mediaTimingFunction: curve.mediaTimingFunction
            )
        }
    }

    public func animateTransformScale(
        view: UIView, from fromScale: CGFloat, completion: ((Bool) -> Void)? = nil
    ) {
        let t = view.layer.transform
        let currentScale = sqrt((t.m11 * t.m11) + (t.m12 * t.m12) + (t.m13 * t.m13))
        if currentScale.isEqual(to: fromScale) {
            if let completion = completion {
                completion(true)
            }
            return
        }

        switch self {
        case .immediate:
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            view.layer.hyListViewAnimateScale(
                from: fromScale, to: currentScale, duration: duration,
                timingFunction: curve.timingFunction,
                mediaTimingFunction: curve.mediaTimingFunction,
                completion: { result in
                    if let completion = completion {
                        completion(result)
                    }
                })
        }
    }

    public func updateTransform(
        node: ASDisplayNode, transform: CGAffineTransform, beginWithCurrentState: Bool = false,
        delay: Double = 0.0, completion: ((Bool) -> Void)? = nil
    ) {
        self.updateTransform(
            layer: node.layer, transform: transform, beginWithCurrentState: beginWithCurrentState,
            delay: delay, completion: completion)
    }

    public func updateTransform(
        node: ASDisplayNode, transform: CATransform3D, beginWithCurrentState: Bool = false,
        delay: Double = 0.0, completion: ((Bool) -> Void)? = nil
    ) {
        self.updateTransform(
            layer: node.layer, transform: transform, beginWithCurrentState: beginWithCurrentState,
            delay: delay, completion: completion)
    }

    public func updateTransform(
        layer: CALayer, transform: CATransform3D, beginWithCurrentState: Bool = false,
        delay: Double = 0.0, completion: ((Bool) -> Void)? = nil
    ) {
        if CATransform3DEqualToTransform(layer.transform, transform) {
            if let completion = completion {
                completion(true)
            }
            return
        }

        switch self {
        case .immediate:
            layer.transform = transform
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            let previousTransform: CATransform3D
            if beginWithCurrentState, let presentation = layer.presentation() {
                previousTransform = presentation.transform
            } else {
                previousTransform = layer.transform
            }
            layer.transform = transform
            layer.hyListViewAnimate(
                from: NSValue(caTransform3D: previousTransform),
                to: NSValue(caTransform3D: transform), keyPath: "transform",
                timingFunction: curve.timingFunction, duration: duration, delay: delay,
                mediaTimingFunction: curve.mediaTimingFunction,
                completion: { value in
                    completion?(value)
                })
        }
    }

    public func updateTransform(
        layer: CALayer, transform: CGAffineTransform, beginWithCurrentState: Bool = false,
        delay: Double = 0.0, completion: ((Bool) -> Void)? = nil
    ) {
        let transform = CATransform3DMakeAffineTransform(transform)
        self.updateTransform(
            layer: layer, transform: transform, beginWithCurrentState: beginWithCurrentState,
            delay: delay, completion: completion)
    }

    public func updateTransformScale(
        node: ASDisplayNode, scale: CGFloat, beginWithCurrentState: Bool = false,
        delay: Double = 0.0, completion: ((Bool) -> Void)? = nil
    ) {
        let t = node.layer.transform
        let currentScale = sqrt((t.m11 * t.m11) + (t.m12 * t.m12) + (t.m13 * t.m13))
        if currentScale.isEqual(to: scale) {
            if let completion = completion {
                completion(true)
            }
            return
        }

        switch self {
        case .immediate:
            node.layer.transform = CATransform3DMakeScale(scale, scale, 1.0)
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            let previousScale: CGFloat
            if beginWithCurrentState, let presentation = node.layer.presentation() {
                let t = presentation.transform
                previousScale = sqrt((t.m11 * t.m11) + (t.m12 * t.m12) + (t.m13 * t.m13))
            } else {
                previousScale = currentScale
            }
            node.layer.transform = CATransform3DMakeScale(scale, scale, 1.0)
            node.layer.hyListViewAnimateScale(
                from: previousScale, to: scale, duration: duration, delay: delay,
                timingFunction: curve.timingFunction,
                mediaTimingFunction: curve.mediaTimingFunction,
                completion: { result in
                    if let completion = completion {
                        completion(result)
                    }
                })
        }
    }

    public func updateTransformScale(
        layer: CALayer, scale: CGFloat, completion: ((Bool) -> Void)? = nil
    ) {
        let t = layer.transform
        let currentScale = sqrt((t.m11 * t.m11) + (t.m12 * t.m12) + (t.m13 * t.m13))
        if currentScale.isEqual(to: scale) {
            if let completion = completion {
                completion(true)
            }
            return
        }

        switch self {
        case .immediate:
            layer.transform = CATransform3DMakeScale(scale, scale, 1.0)
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            layer.transform = CATransform3DMakeScale(scale, scale, 1.0)
            layer.hyListViewAnimateScale(
                from: currentScale, to: scale, duration: duration,
                timingFunction: curve.timingFunction,
                mediaTimingFunction: curve.mediaTimingFunction,
                completion: { result in
                    if let completion = completion {
                        completion(result)
                    }
                })
        }
    }

    public func updateSublayerTransformScale(
        node: ASDisplayNode, scale: CGFloat, delay: Double = 0.0,
        beginWithCurrentState: Bool = false, completion: ((Bool) -> Void)? = nil
    ) {
        if !node.isNodeLoaded {
            node.subnodeTransform = CATransform3DMakeScale(scale, scale, 1.0)
            completion?(true)
            return
        }
        self.updateSublayerTransformScale(
            layer: node.layer, scale: CGPoint(x: scale, y: scale),
            beginWithCurrentState: beginWithCurrentState, completion: completion)
    }

    public func updateSublayerTransformScaleAdditive(
        node: ASDisplayNode, scale: CGFloat, completion: ((Bool) -> Void)? = nil
    ) {
        if !node.isNodeLoaded {
            node.subnodeTransform = CATransform3DMakeScale(scale, scale, 1.0)
            completion?(true)
            return
        }
        self.updateSublayerTransformScaleAdditive(
            layer: node.layer, scale: scale, completion: completion)
    }

    public func updateSublayerTransformScaleAdditive(
        layer: CALayer, scale: CGFloat, completion: ((Bool) -> Void)? = nil
    ) {
        let t = layer.sublayerTransform
        let currentScale = sqrt((t.m11 * t.m11) + (t.m12 * t.m12) + (t.m13 * t.m13))
        if currentScale.isEqual(to: scale) {
            if let completion = completion {
                completion(true)
            }
            return
        }

        switch self {
        case .immediate:
            layer.removeAnimation(forKey: "sublayerTransform")
            layer.sublayerTransform = CATransform3DMakeScale(scale, scale, 1.0)
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            let t = layer.sublayerTransform
            let currentScale = sqrt((t.m11 * t.m11) + (t.m12 * t.m12) + (t.m13 * t.m13))
            layer.sublayerTransform = CATransform3DMakeScale(scale, scale, 1.0)
            layer.hyListViewAnimate(
                from: -(scale - currentScale) as NSNumber, to: 0.0 as NSNumber,
                keyPath: "sublayerTransform.scale", timingFunction: curve.timingFunction,
                duration: duration, delay: 0.0, mediaTimingFunction: curve.mediaTimingFunction,
                removeOnCompletion: true, additive: true,
                completion: {
                    result in
                    if let completion = completion {
                        completion(result)
                    }
                })
        }
    }

    public func updateSublayerTransformScaleAndOffset(
        layer: CALayer, scale: CGFloat, offset: CGPoint, beginWithCurrentState: Bool = false,
        completion: ((Bool) -> Void)? = nil
    ) {
        let t = layer.sublayerTransform
        let currentScale = sqrt((t.m11 * t.m11) + (t.m12 * t.m12) + (t.m13 * t.m13))
        let currentOffset = CGPoint(x: t.m41 / currentScale, y: t.m42 / currentScale)
        if abs(currentScale - scale) <= CGFloat.ulpOfOne
            && abs(currentOffset.x - offset.x) <= CGFloat.ulpOfOne
            && abs(currentOffset.y - offset.y) <= CGFloat.ulpOfOne
        {
            if let completion = completion {
                completion(true)
            }
            return
        }

        let transform = CATransform3DTranslate(
            CATransform3DMakeScale(scale, scale, 1.0), offset.x, offset.y, 0.0)

        switch self {
        case .immediate:
            layer.removeAnimation(forKey: "sublayerTransform")
            layer.sublayerTransform = transform
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            let initialTransform: CATransform3D
            if beginWithCurrentState {
                initialTransform = layer.presentation()?.sublayerTransform ?? t
            } else {
                initialTransform = t
            }

            layer.sublayerTransform = transform
            layer.hyListViewAnimate(
                from: NSValue(caTransform3D: initialTransform),
                to: NSValue(caTransform3D: layer.sublayerTransform), keyPath: "sublayerTransform",
                timingFunction: curve.timingFunction, duration: duration, delay: 0.0,
                mediaTimingFunction: curve.mediaTimingFunction, removeOnCompletion: true,
                additive: false,
                completion: {
                    result in
                    if let completion = completion {
                        completion(result)
                    }
                })
        }
    }

    public func updateSublayerTransformScaleAndOffset(
        node: ASDisplayNode, scale: CGFloat, offset: CGPoint, beginWithCurrentState: Bool = false,
        completion: ((Bool) -> Void)? = nil
    ) {
        if !node.isNodeLoaded {
            node.subnodeTransform = CATransform3DMakeScale(scale, scale, 1.0)
            completion?(true)
            return
        }
        return updateSublayerTransformScaleAndOffset(
            layer: node.layer, scale: scale, offset: offset,
            beginWithCurrentState: beginWithCurrentState, completion: completion)
    }

    public func updateSublayerTransformScale(
        node: ASDisplayNode, scale: CGPoint, beginWithCurrentState: Bool = false,
        completion: ((Bool) -> Void)? = nil
    ) {
        if !node.isNodeLoaded {
            node.subnodeTransform = CATransform3DMakeScale(scale.x, scale.y, 1.0)
            completion?(true)
            return
        }
        self.updateSublayerTransformScale(
            layer: node.layer, scale: scale, beginWithCurrentState: beginWithCurrentState,
            completion: completion)
    }

    public func updateSublayerTransformScale(
        layer: CALayer, scale: CGPoint, beginWithCurrentState: Bool = false,
        completion: ((Bool) -> Void)? = nil
    ) {
        let t = layer.sublayerTransform
        let currentScaleX = sqrt((t.m11 * t.m11) + (t.m12 * t.m12) + (t.m13 * t.m13))
        var currentScaleY = sqrt((t.m21 * t.m21) + (t.m22 * t.m22) + (t.m23 * t.m23))
        if t.m22 < 0.0 {
            currentScaleY = -currentScaleY
        }
        if CGPoint(x: currentScaleX, y: currentScaleY) == scale {
            if let completion = completion {
                completion(true)
            }
            return
        }

        switch self {
        case .immediate:
            layer.removeAnimation(forKey: "sublayerTransform")
            layer.sublayerTransform = CATransform3DMakeScale(scale.x, scale.y, 1.0)
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            let initialTransform: CATransform3D
            if beginWithCurrentState {
                initialTransform = layer.presentation()?.sublayerTransform ?? t
            } else {
                initialTransform = t
            }

            layer.sublayerTransform = CATransform3DMakeScale(scale.x, scale.y, 1.0)
            layer.hyListViewAnimate(
                from: NSValue(caTransform3D: initialTransform),
                to: NSValue(caTransform3D: layer.sublayerTransform), keyPath: "sublayerTransform",
                timingFunction: curve.timingFunction, duration: duration, delay: 0.0,
                mediaTimingFunction: curve.mediaTimingFunction, removeOnCompletion: true,
                additive: false,
                completion: {
                    result in
                    if let completion = completion {
                        completion(result)
                    }
                })
        }
    }

    public func updateTransformScale(
        node: ASDisplayNode, scale: CGPoint, completion: ((Bool) -> Void)? = nil
    ) {
        if !node.isNodeLoaded {
            node.subnodeTransform = CATransform3DMakeScale(scale.x, scale.y, 1.0)
            completion?(true)
            return
        }

        self.updateTransformScale(layer: node.layer, scale: scale, completion: completion)
    }

    public func updateTransformScale(
        layer: CALayer, scale: CGPoint, completion: ((Bool) -> Void)? = nil
    ) {
        let t = layer.transform
        let currentScaleX = sqrt((t.m11 * t.m11) + (t.m12 * t.m12) + (t.m13 * t.m13))
        var currentScaleY = sqrt((t.m21 * t.m21) + (t.m22 * t.m22) + (t.m23 * t.m23))
        if t.m22 < 0.0 {
            currentScaleY = -currentScaleY
        }
        if CGPoint(x: currentScaleX, y: currentScaleY) == scale {
            if let completion = completion {
                completion(true)
            }
            return
        }

        switch self {
        case .immediate:
            layer.removeAnimation(forKey: "transform")
            layer.transform = CATransform3DMakeScale(scale.x, scale.y, 1.0)
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            layer.transform = CATransform3DMakeScale(scale.x, scale.y, 1.0)
            layer.hyListViewAnimate(
                from: NSValue(caTransform3D: t), to: NSValue(caTransform3D: layer.transform),
                keyPath: "transform", timingFunction: curve.timingFunction, duration: duration,
                delay: 0.0, mediaTimingFunction: curve.mediaTimingFunction,
                removeOnCompletion: true, additive: false,
                completion: {
                    result in
                    if let completion = completion {
                        completion(result)
                    }
                })
        }
    }

    public func updatePath(
        layer: CAShapeLayer, path: CGPath, delay: Double = 0.0, completion: ((Bool) -> Void)? = nil
    ) {
        if layer.path == path {
            completion?(true)
            return
        }

        switch self {
        case .immediate:
            layer.removeAnimation(forKey: "path")
            layer.path = path
            if let completion = completion {
                completion(true)
            }
        case .animated(let duration, let curve):
            let fromPath = layer.path
            layer.path = path
            layer.hyListViewAnimate(
                from: fromPath, to: path, keyPath: "path", timingFunction: curve.timingFunction,
                duration: duration, delay: delay, mediaTimingFunction: curve.mediaTimingFunction,
                removeOnCompletion: true, additive: false,
                completion: {
                    result in
                    if let completion = completion {
                        completion(result)
                    }
                })
        }
    }

}

/// 控制节点过渡的起止时机和中间进度，供行内元素与列表同步动画。
public protocol HYControlledTransitionAnimator: AnyObject {
    var duration: Double { get }

    func startAnimation()
    func setAnimationProgress(_ progress: CGFloat)
    func finishAnimation()

    func updateAlpha(layer: CALayer, alpha: CGFloat, completion: ((Bool) -> Void)?)
    func updateScale(layer: CALayer, scale: CGFloat, completion: ((Bool) -> Void)?)
    func hyListViewAnimateScale(
        layer: CALayer, from fromValue: CGFloat, to toValue: CGFloat, completion: ((Bool) -> Void)?)
    func updatePosition(layer: CALayer, position: CGPoint, completion: ((Bool) -> Void)?)
    func hyListViewAnimatePosition(
        layer: CALayer, from fromValue: CGPoint, to toValue: CGPoint, completion: ((Bool) -> Void)?)
    func updateBounds(layer: CALayer, bounds: CGRect, completion: ((Bool) -> Void)?)
    func updateFrame(layer: CALayer, frame: CGRect, completion: ((Bool) -> Void)?)
    func updateCornerRadius(layer: CALayer, cornerRadius: CGFloat, completion: ((Bool) -> Void)?)
    func updateContentsRect(layer: CALayer, contentsRect: CGRect, completion: ((Bool) -> Void)?)
    func updateTransform(layer: CALayer, transform: CATransform3D, completion: ((Bool) -> Void)?)
    func updateBackgroundColor(layer: CALayer, color: UIColor, completion: ((Bool) -> Void)?)
    func updateShapeLayerPath(layer: CAShapeLayer, path: CGPath, completion: ((Bool) -> Void)?)
}

protocol HYAnyValueProviding {
    var anyValue: HYControlledTransitionProperty.HYAnyValue { get }
}

extension CGFloat: HYAnyValueProviding {
    func interpolate(with other: CGFloat, fraction: CGFloat) -> CGFloat {
        let invT = 1.0 - fraction
        let result = other * fraction + self * invT
        return result
    }

    var anyValue: HYControlledTransitionProperty.HYAnyValue {
        return HYControlledTransitionProperty.HYAnyValue(
            value: self,
            nsValue: self as NSNumber,
            stringValue: { "\(self)" },
            isEqual: { other in
                if let otherValue = other.value as? CGFloat {
                    return self == otherValue
                } else {
                    return false
                }
            },
            interpolate: { other, fraction in
                guard let otherValue = other.value as? CGFloat else {
                    preconditionFailure()
                }
                return self.interpolate(with: otherValue, fraction: fraction).anyValue
            }
        )
    }
}

extension Float: HYAnyValueProviding {
    func interpolate(with other: Float, fraction: CGFloat) -> Float {
        let invT = 1.0 - Float(fraction)
        let result = other * Float(fraction) + self * invT
        return result
    }

    var anyValue: HYControlledTransitionProperty.HYAnyValue {
        return HYControlledTransitionProperty.HYAnyValue(
            value: self,
            nsValue: self as NSNumber,
            stringValue: { "\(self)" },
            isEqual: { other in
                if let otherValue = other.value as? Float {
                    return self == otherValue
                } else {
                    return false
                }
            },
            interpolate: { other, fraction in
                guard let otherValue = other.value as? Float else {
                    preconditionFailure()
                }
                return self.interpolate(with: otherValue, fraction: fraction).anyValue
            }
        )
    }
}

extension CGPoint: HYAnyValueProviding {
    func interpolate(with other: CGPoint, fraction: CGFloat) -> CGPoint {
        return CGPoint(
            x: self.x.interpolate(with: other.x, fraction: fraction),
            y: self.y.interpolate(with: other.y, fraction: fraction))
    }

    var anyValue: HYControlledTransitionProperty.HYAnyValue {
        return HYControlledTransitionProperty.HYAnyValue(
            value: self,
            nsValue: NSValue(cgPoint: self),
            stringValue: { "\(self)" },
            isEqual: { other in
                if let otherValue = other.value as? CGPoint {
                    return self == otherValue
                } else {
                    return false
                }
            },
            interpolate: { other, fraction in
                guard let otherValue = other.value as? CGPoint else {
                    preconditionFailure()
                }
                return self.interpolate(with: otherValue, fraction: fraction).anyValue
            }
        )
    }
}

extension CGSize: HYAnyValueProviding {
    func interpolate(with other: CGSize, fraction: CGFloat) -> CGSize {
        return CGSize(
            width: self.width.interpolate(with: other.width, fraction: fraction),
            height: self.height.interpolate(with: other.height, fraction: fraction))
    }

    var anyValue: HYControlledTransitionProperty.HYAnyValue {
        return HYControlledTransitionProperty.HYAnyValue(
            value: self,
            nsValue: NSValue(cgSize: self),
            stringValue: { "\(self)" },
            isEqual: { other in
                if let otherValue = other.value as? CGSize {
                    return self == otherValue
                } else {
                    return false
                }
            },
            interpolate: { other, fraction in
                guard let otherValue = other.value as? CGSize else {
                    preconditionFailure()
                }
                return self.interpolate(with: otherValue, fraction: fraction).anyValue
            }
        )
    }
}

extension CGRect: HYAnyValueProviding {
    func interpolate(with other: CGRect, fraction: CGFloat) -> CGRect {
        return CGRect(
            origin: self.origin.interpolate(with: other.origin, fraction: fraction),
            size: self.size.interpolate(with: other.size, fraction: fraction))
    }

    var anyValue: HYControlledTransitionProperty.HYAnyValue {
        return HYControlledTransitionProperty.HYAnyValue(
            value: self,
            nsValue: NSValue(cgRect: self),
            stringValue: { "\(self)" },
            isEqual: { other in
                if let otherValue = other.value as? CGRect {
                    return self == otherValue
                } else {
                    return false
                }
            },
            interpolate: { other, fraction in
                guard let otherValue = other.value as? CGRect else {
                    preconditionFailure()
                }
                return self.interpolate(with: otherValue, fraction: fraction).anyValue
            }
        )
    }
}

extension CATransform3D: HYAnyValueProviding {
    func interpolate(with other: CATransform3D, fraction: CGFloat) -> CATransform3D {
        return CATransform3D(
            m11: self.m11.interpolate(with: other.m11, fraction: fraction),
            m12: self.m12.interpolate(with: other.m12, fraction: fraction),
            m13: self.m13.interpolate(with: other.m13, fraction: fraction),
            m14: self.m14.interpolate(with: other.m14, fraction: fraction),
            m21: self.m21.interpolate(with: other.m21, fraction: fraction),
            m22: self.m22.interpolate(with: other.m22, fraction: fraction),
            m23: self.m23.interpolate(with: other.m23, fraction: fraction),
            m24: self.m24.interpolate(with: other.m24, fraction: fraction),
            m31: self.m31.interpolate(with: other.m31, fraction: fraction),
            m32: self.m32.interpolate(with: other.m32, fraction: fraction),
            m33: self.m33.interpolate(with: other.m33, fraction: fraction),
            m34: self.m34.interpolate(with: other.m34, fraction: fraction),
            m41: self.m41.interpolate(with: other.m41, fraction: fraction),
            m42: self.m42.interpolate(with: other.m42, fraction: fraction),
            m43: self.m43.interpolate(with: other.m43, fraction: fraction),
            m44: self.m44.interpolate(with: other.m44, fraction: fraction)
        )
    }

    var anyValue: HYControlledTransitionProperty.HYAnyValue {
        return HYControlledTransitionProperty.HYAnyValue(
            value: self,
            nsValue: NSValue(caTransform3D: self),
            stringValue: { "\(self)" },
            isEqual: { other in
                if let otherValue = other.value as? CATransform3D {
                    return CATransform3DEqualToTransform(self, otherValue)
                } else {
                    return false
                }
            },
            interpolate: { other, fraction in
                guard let otherValue = other.value as? CATransform3D else {
                    preconditionFailure()
                }
                return self.interpolate(with: otherValue, fraction: fraction).anyValue
            }
        )
    }
}

extension CGColor: HYAnyValueProviding {
    func interpolate(with other: CGColor, fraction: CGFloat) -> CGColor {
        var r0: CGFloat = 0
        var g0: CGFloat = 0
        var b0: CGFloat = 0
        var a0: CGFloat = 0
        var r1: CGFloat = 0
        var g1: CGFloat = 0
        var b1: CGFloat = 0
        var a1: CGFloat = 0
        guard UIColor(cgColor: self).getRed(&r0, green: &g0, blue: &b0, alpha: &a0),
            UIColor(cgColor: other).getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        else { return fraction >= 1 ? other : self }
        let progress = min(1, max(0, fraction))
        func mix(_ start: CGFloat, _ end: CGFloat) -> CGFloat {
            start + (end - start) * progress
        }
        return UIColor(
            red: mix(r0, r1), green: mix(g0, g1), blue: mix(b0, b1), alpha: mix(a0, a1)
        ).cgColor
    }

    var anyValue: HYControlledTransitionProperty.HYAnyValue {
        return HYControlledTransitionProperty.HYAnyValue(
            value: self,
            nsValue: self,
            stringValue: { "\(self)" },
            isEqual: { other in
                if CFGetTypeID(other.value as CFTypeRef) == CGColor.typeID {
                    return self == (other.value as! CGColor)
                } else {
                    return false
                }
            },
            interpolate: { other, fraction in
                guard CFGetTypeID(other.value as CFTypeRef) == CGColor.typeID else {
                    preconditionFailure()
                }
                return self.interpolate(with: other.value as! CGColor, fraction: fraction).anyValue
            }
        )
    }
}

extension CGPath: HYAnyValueProviding {
    func interpolate(with other: CGPath, fraction: CGFloat) -> CGPath {
        if fraction <= 0.0 {
            return self
        } else if fraction >= 1.0 {
            return other
        }

        enum PathElement {
            case move(to: CGPoint)
            case addLine(to: CGPoint)
            case addQuad(control: CGPoint, to: CGPoint)
            case addCurve(control1: CGPoint, control2: CGPoint, to: CGPoint)
            case close
        }

        func elements(for path: CGPath) -> [PathElement] {
            var elements: [PathElement] = []
            path.applyWithBlock { elementPointer in
                let element = elementPointer.pointee
                let points = element.points
                switch element.type {
                case .moveToPoint:
                    elements.append(.move(to: points[0]))
                case .addLineToPoint:
                    elements.append(.addLine(to: points[0]))
                case .addQuadCurveToPoint:
                    elements.append(.addQuad(control: points[0], to: points[1]))
                case .addCurveToPoint:
                    elements.append(
                        .addCurve(control1: points[0], control2: points[1], to: points[2]))
                case .closeSubpath:
                    elements.append(.close)
                @unknown default:
                    break
                }
            }
            return elements
        }

        let lhsElements = elements(for: self)
        let rhsElements = elements(for: other)

        guard lhsElements.count == rhsElements.count else {
            return fraction < 0.5 ? self : other
        }

        func interpolatedPoint(_ lhs: CGPoint, _ rhs: CGPoint) -> CGPoint {
            return lhs.interpolate(with: rhs, fraction: fraction)
        }

        let mutablePath = CGMutablePath()
        for (lhs, rhs) in zip(lhsElements, rhsElements) {
            switch (lhs, rhs) {
            case (.move(to: let lhsPoint), .move(to: let rhsPoint)):
                mutablePath.move(to: interpolatedPoint(lhsPoint, rhsPoint))
            case (.addLine(to: let lhsPoint), .addLine(to: let rhsPoint)):
                mutablePath.addLine(to: interpolatedPoint(lhsPoint, rhsPoint))
            case (
                .addQuad(control: let lhsControl, to: let lhsPoint),
                .addQuad(control: let rhsControl, to: let rhsPoint)
            ):
                mutablePath.addQuadCurve(
                    to: interpolatedPoint(lhsPoint, rhsPoint),
                    control: interpolatedPoint(lhsControl, rhsControl))
            case (
                .addCurve(control1: let lhsControl1, control2: let lhsControl2, to: let lhsPoint),
                .addCurve(control1: let rhsControl1, control2: let rhsControl2, to: let rhsPoint)
            ):
                mutablePath.addCurve(
                    to: interpolatedPoint(lhsPoint, rhsPoint),
                    control1: interpolatedPoint(lhsControl1, rhsControl1),
                    control2: interpolatedPoint(lhsControl2, rhsControl2)
                )
            case (.close, .close):
                mutablePath.closeSubpath()
            default:
                return fraction <= 0.0 ? self : other
            }
        }

        return mutablePath.copy() ?? mutablePath
    }

    var anyValue: HYControlledTransitionProperty.HYAnyValue {
        return HYControlledTransitionProperty.HYAnyValue(
            value: self,
            nsValue: self,
            stringValue: { "\(self)" },
            isEqual: { other in
                if CFGetTypeID(other.value as CFTypeRef) == CGPath.typeID {
                    return self == (other.value as! CGPath)
                } else {
                    return false
                }
            },
            interpolate: { other, fraction in
                guard CFGetTypeID(other.value as CFTypeRef) == CGPath.typeID else {
                    preconditionFailure()
                }
                return self.interpolate(with: other.value as! CGPath, fraction: fraction).anyValue
            }
        )
    }
}

final class HYControlledTransitionProperty {
    final class HYAnyValue: Equatable, CustomStringConvertible {
        let value: Any
        let nsValue: Any
        let stringValue: () -> String
        let isEqual: (HYAnyValue) -> Bool
        let interpolate: (HYAnyValue, CGFloat) -> HYAnyValue

        init(
            value: Any,
            nsValue: Any,
            stringValue: @escaping () -> String,
            isEqual: @escaping (HYAnyValue) -> Bool,
            interpolate: @escaping (HYAnyValue, CGFloat) -> HYAnyValue
        ) {
            self.value = value
            self.nsValue = nsValue
            self.stringValue = stringValue
            self.isEqual = isEqual
            self.interpolate = interpolate
        }

        var description: String {
            return self.stringValue()
        }

        static func == (lhs: HYAnyValue, rhs: HYAnyValue) -> Bool {
            if lhs.isEqual(rhs) {
                return true
            } else {
                return false
            }
        }
    }

    let layer: CALayer
    let path: String
    var fromValue: HYAnyValue
    let toValue: HYAnyValue
    private let completion: ((Bool) -> Void)?

    private lazy var animationKey: String = {
        return "MyCustomAnimation_\(Unmanaged.passUnretained(self).toOpaque())"
    }()

    init<T>(layer: CALayer, path: String, fromValue: T, toValue: T, completion: ((Bool) -> Void)?)
    where T: HYAnyValueProviding {
        self.layer = layer
        self.path = path
        self.fromValue = fromValue.anyValue
        self.toValue = toValue.anyValue
        self.completion = completion

        self.update(at: 0.0)
    }

    deinit {
        self.layer.removeAnimation(forKey: self.animationKey)
    }

    func update(at fraction: CGFloat) {
        let value = self.fromValue.interpolate(toValue, fraction)

        let animation = CABasicAnimation(keyPath: self.path)
        animation.speed = 0.0
        animation.beginTime = CACurrentMediaTime() + 1000.0
        animation.timeOffset = 0.01
        animation.duration = 1.0
        animation.fillMode = .both
        animation.fromValue = value.nsValue
        animation.toValue = value.nsValue
        animation.timingFunction = CAMediaTimingFunction(name: .linear)
        animation.isRemovedOnCompletion = false
        self.layer.add(animation, forKey: self.animationKey)
    }

    func complete(atEnd: Bool) {
        self.completion?(atEnd)
    }
}

public final class HYControlledTransition {
    public final class NativeAnimator: HYControlledTransitionAnimator {
        public let duration: Double
        private let curve: HYContainedViewLayoutTransitionCurve

        private var animations: [HYControlledTransitionProperty] = []

        init(
            duration: Double,
            curve: HYContainedViewLayoutTransitionCurve
        ) {
            self.duration = duration
            self.curve = curve
        }

        func merge(with other: NativeAnimator, forceRestart: Bool) {
            var removeAnimationIndices: [Int] = []
            for i in 0..<self.animations.count {
                let animation = self.animations[i]

                var removeOtherAnimationIndices: [Int] = []
                for j in 0..<other.animations.count {
                    let otherAnimation = other.animations[j]

                    if animation.layer === otherAnimation.layer
                        && animation.path == otherAnimation.path
                    {
                        if animation.toValue == otherAnimation.toValue && !forceRestart {
                            removeAnimationIndices.append(i)
                        } else {
                            removeOtherAnimationIndices.append(j)
                        }
                    }
                }

                for j in removeOtherAnimationIndices.reversed() {
                    let otherAnimation = other.animations.remove(at: j)
                    otherAnimation.complete(atEnd: false)
                }
            }

            for i in Set(removeAnimationIndices).sorted().reversed() {
                self.animations.remove(at: i).complete(atEnd: false)
            }
        }

        public func startAnimation() {
        }

        public func setAnimationProgress(_ progress: CGFloat) {
            let mappedFraction: CGFloat
            switch self.curve {
            case .spring:
                mappedFraction = springAnimationSolver(progress)
            case .customSpring:
                mappedFraction = self.curve.solve(at: progress)
            case .custom(let c1x, let c1y, let c2x, let c2y):
                mappedFraction = hyListViewBezierPoint(
                    CGFloat(c1x), CGFloat(c1y), CGFloat(c2x), CGFloat(c2y), progress)
            default:
                mappedFraction = progress
            }

            for animation in self.animations {
                animation.update(at: mappedFraction)
            }
        }

        public func finishAnimation() {
            for animation in self.animations {
                animation.update(at: 1.0)
                animation.complete(atEnd: true)
            }
            self.animations.removeAll()
        }

        private func add(animation: HYControlledTransitionProperty) {
            for i in 0..<self.animations.count {
                let otherAnimation = self.animations[i]
                if otherAnimation.layer === animation.layer && otherAnimation.path == animation.path
                {
                    let currentAnimation = self.animations[i]
                    currentAnimation.complete(atEnd: false)
                    self.animations.remove(at: i)
                    break
                }
            }
            self.animations.append(animation)
        }

        public func updateAlpha(layer: CALayer, alpha: CGFloat, completion: ((Bool) -> Void)?) {
            if layer.opacity == Float(alpha) {
                return
            }
            let fromValue = layer.presentation()?.opacity ?? layer.opacity
            layer.opacity = Float(alpha)
            self.add(
                animation: HYControlledTransitionProperty(
                    layer: layer,
                    path: "opacity",
                    fromValue: fromValue,
                    toValue: Float(alpha),
                    completion: completion
                ))
        }

        public func updateScale(layer: CALayer, scale: CGFloat, completion: ((Bool) -> Void)?) {
            let t = layer.presentation()?.transform ?? layer.transform
            let currentScale = sqrt((t.m11 * t.m11) + (t.m12 * t.m12) + (t.m13 * t.m13))

            if currentScale == scale {
                return
            }
            layer.transform = CATransform3DMakeScale(scale, scale, 1.0)
            self.add(
                animation: HYControlledTransitionProperty(
                    layer: layer,
                    path: "transform.scale",
                    fromValue: currentScale,
                    toValue: scale,
                    completion: completion
                ))
        }

        public func hyListViewAnimateScale(
            layer: CALayer, from fromValue: CGFloat, to toValue: CGFloat,
            completion: ((Bool) -> Void)?
        ) {
            self.add(
                animation: HYControlledTransitionProperty(
                    layer: layer,
                    path: "transform.scale",
                    fromValue: fromValue,
                    toValue: toValue,
                    completion: completion
                ))
        }

        public func hyListViewAnimatePosition(
            layer: CALayer, from fromValue: CGPoint, to toValue: CGPoint,
            completion: ((Bool) -> Void)?
        ) {
            self.add(
                animation: HYControlledTransitionProperty(
                    layer: layer,
                    path: "position",
                    fromValue: fromValue,
                    toValue: toValue,
                    completion: completion
                ))
        }

        public func updatePosition(layer: CALayer, position: CGPoint, completion: ((Bool) -> Void)?)
        {
            if layer.position == position {
                return
            }
            let fromValue = layer.presentation()?.position ?? layer.position
            layer.position = position
            self.add(
                animation: HYControlledTransitionProperty(
                    layer: layer,
                    path: "position",
                    fromValue: fromValue,
                    toValue: position,
                    completion: completion
                ))
        }

        public func updateBounds(layer: CALayer, bounds: CGRect, completion: ((Bool) -> Void)?) {
            if layer.bounds == bounds {
                return
            }
            let fromValue: CGRect
            if let animationKeys = layer.animationKeys(),
                animationKeys.contains(where: { key in
                    guard let animation = layer.animation(forKey: key) as? CAPropertyAnimation
                    else {
                        return false
                    }
                    if animation.keyPath == "bounds" {
                        return true
                    } else {
                        return false
                    }
                })
            {
                fromValue = layer.presentation()?.bounds ?? layer.bounds
            } else {
                fromValue = layer.bounds
            }
            layer.bounds = bounds
            self.add(
                animation: HYControlledTransitionProperty(
                    layer: layer,
                    path: "bounds",
                    fromValue: fromValue,
                    toValue: bounds,
                    completion: completion
                ))
        }

        public func updateFrame(layer: CALayer, frame: CGRect, completion: ((Bool) -> Void)?) {
            self.updatePosition(
                layer: layer, position: frame.hyListViewCenter, completion: completion)
            self.updateBounds(
                layer: layer, bounds: CGRect(origin: CGPoint(), size: frame.size), completion: nil)
        }

        public func updateTransform(
            layer: CALayer, transform: CATransform3D, completion: ((Bool) -> Void)?
        ) {
            if CATransform3DEqualToTransform(layer.transform, transform) {
                return
            }
            let fromValue: CATransform3D
            if let animationKeys = layer.animationKeys(),
                animationKeys.contains(where: { key in
                    guard let animation = layer.animation(forKey: key) as? CAPropertyAnimation
                    else {
                        return false
                    }
                    if animation.keyPath == "transform" {
                        return true
                    } else {
                        return false
                    }
                })
            {
                fromValue = layer.presentation()?.transform ?? layer.transform
            } else {
                fromValue = layer.transform
            }
            layer.transform = transform
            self.add(
                animation: HYControlledTransitionProperty(
                    layer: layer,
                    path: "transform",
                    fromValue: fromValue,
                    toValue: transform,
                    completion: completion
                ))
        }

        public func updateBackgroundColor(
            layer: CALayer, color: UIColor, completion: ((Bool) -> Void)?
        ) {
            if let currentColor = layer.backgroundColor, currentColor == color.cgColor {
                if let completion = completion {
                    completion(true)
                }
                return
            }

            let fromValue: CGColor?
            if let animationKeys = layer.animationKeys(),
                animationKeys.contains(where: { key in
                    guard let animation = layer.animation(forKey: key) as? CAPropertyAnimation
                    else {
                        return false
                    }
                    if animation.keyPath == "backgroundColor" {
                        return true
                    } else {
                        return false
                    }
                })
            {
                fromValue = layer.presentation()?.backgroundColor ?? layer.backgroundColor
            } else {
                fromValue = layer.backgroundColor
            }

            var mappedFromValue: UIColor
            if let fromValue {
                mappedFromValue = UIColor(cgColor: fromValue)
            } else {
                mappedFromValue = .clear
            }

            layer.backgroundColor = color.cgColor
            self.add(
                animation: HYControlledTransitionProperty(
                    layer: layer,
                    path: "backgroundColor",
                    fromValue: mappedFromValue.cgColor,
                    toValue: color.cgColor,
                    completion: completion
                ))
        }

        public func updateShapeLayerPath(
            layer: CAShapeLayer, path: CGPath, completion: ((Bool) -> Void)?
        ) {
            if let currentPath = layer.path, currentPath == path {
                if let completion = completion {
                    completion(true)
                }
                return
            }

            let fromValue: CGPath?
            if let animationKeys = layer.animationKeys(),
                animationKeys.contains(where: { key in
                    guard let animation = layer.animation(forKey: key) as? CAPropertyAnimation
                    else {
                        return false
                    }
                    if animation.keyPath == "path" {
                        return true
                    } else {
                        return false
                    }
                })
            {
                fromValue = layer.presentation()?.path ?? layer.path
            } else {
                fromValue = layer.path
            }

            var mappedFromValue: CGPath
            if let fromValue {
                mappedFromValue = fromValue
            } else {
                mappedFromValue = CGMutablePath()
            }

            layer.path = path
            self.add(
                animation: HYControlledTransitionProperty(
                    layer: layer,
                    path: "path",
                    fromValue: mappedFromValue,
                    toValue: path,
                    completion: completion
                ))
        }

        public func updateCornerRadius(
            layer: CALayer, cornerRadius: CGFloat, completion: ((Bool) -> Void)?
        ) {
            if layer.cornerRadius == cornerRadius {
                return
            }
            let fromValue = layer.presentation()?.cornerRadius ?? layer.cornerRadius
            layer.cornerRadius = cornerRadius
            self.add(
                animation: HYControlledTransitionProperty(
                    layer: layer,
                    path: "cornerRadius",
                    fromValue: fromValue,
                    toValue: cornerRadius,
                    completion: completion
                ))
        }

        public func updateContentsRect(
            layer: CALayer, contentsRect: CGRect, completion: ((Bool) -> Void)?
        ) {
            if layer.contentsRect == contentsRect {
                return
            }
            let fromValue = layer.presentation()?.contentsRect ?? layer.contentsRect
            layer.contentsRect = contentsRect
            self.add(
                animation: HYControlledTransitionProperty(
                    layer: layer,
                    path: "contentsRect",
                    fromValue: fromValue,
                    toValue: contentsRect,
                    completion: completion
                ))
        }
    }

    public final class LegacyAnimator: HYControlledTransitionAnimator {
        public let duration: Double
        public let transition: HYContainedViewLayoutTransition

        init(
            duration: Double,
            curve: HYContainedViewLayoutTransitionCurve
        ) {
            self.duration = duration

            if duration.isZero {
                self.transition = .immediate
            } else {
                self.transition = .animated(duration: duration, curve: curve)
            }
        }

        public func startAnimation() {
        }

        public func setAnimationProgress(_ progress: CGFloat) {
        }

        public func finishAnimation() {
        }

        public func updateAlpha(layer: CALayer, alpha: CGFloat, completion: ((Bool) -> Void)?) {
            self.transition.updateAlpha(layer: layer, alpha: alpha, completion: completion)
        }

        public func updateScale(layer: CALayer, scale: CGFloat, completion: ((Bool) -> Void)?) {
            self.transition.updateTransformScale(layer: layer, scale: scale, completion: completion)
        }

        public func hyListViewAnimateScale(
            layer: CALayer, from fromValue: CGFloat, to toValue: CGFloat,
            completion: ((Bool) -> Void)?
        ) {
            self.transition.animateTransformScale(
                layer: layer, from: CGPoint(x: fromValue, y: fromValue),
                to: CGPoint(x: toValue, y: toValue), completion: completion)
        }

        public func updatePosition(layer: CALayer, position: CGPoint, completion: ((Bool) -> Void)?)
        {
            self.transition.updatePosition(
                layer: layer, position: position, beginFromCurrentState: true,
                completion: completion)
        }

        public func updateTransform(
            layer: CALayer, transform: CATransform3D, completion: ((Bool) -> Void)?
        ) {
            self.transition.updateTransform(
                layer: layer, transform: CATransform3DGetAffineTransform(transform),
                completion: completion)
        }

        public func updateBackgroundColor(
            layer: CALayer, color: UIColor, completion: ((Bool) -> Void)?
        ) {
            self.transition.updateBackgroundColor(
                layer: layer, color: color, completion: completion)
        }

        public func updateShapeLayerPath(
            layer: CAShapeLayer, path: CGPath, completion: ((Bool) -> Void)?
        ) {
            self.transition.updatePath(layer: layer, path: path, completion: completion)
        }

        public func hyListViewAnimatePosition(
            layer: CALayer, from fromValue: CGPoint, to toValue: CGPoint,
            completion: ((Bool) -> Void)?
        ) {
            self.transition.hyListViewAnimatePosition(
                layer: layer, from: fromValue, to: toValue, completion: completion)
        }

        public func updateBounds(layer: CALayer, bounds: CGRect, completion: ((Bool) -> Void)?) {
            self.transition.updateBounds(
                layer: layer, bounds: bounds, beginWithCurrentState: true, completion: completion)
        }

        public func updateFrame(layer: CALayer, frame: CGRect, completion: ((Bool) -> Void)?) {
            self.transition.updateFrame(
                layer: layer, frame: frame, beginWithCurrentState: true, completion: completion)
        }

        public func updateCornerRadius(
            layer: CALayer, cornerRadius: CGFloat, completion: ((Bool) -> Void)?
        ) {
            self.transition.updateCornerRadius(
                layer: layer, cornerRadius: cornerRadius, completion: completion)
        }

        public func updateContentsRect(
            layer: CALayer, contentsRect: CGRect, completion: ((Bool) -> Void)?
        ) {
            self.transition.updateContentsRect(
                layer: layer, contentsRect: contentsRect, completion: completion)
        }
    }

    public let animator: HYControlledTransitionAnimator
    public let legacyAnimator: LegacyAnimator

    public init(
        duration: Double,
        curve: HYContainedViewLayoutTransitionCurve,
        interactive: Bool
    ) {
        self.legacyAnimator = LegacyAnimator(
            duration: duration,
            curve: curve
        )
        if interactive {
            self.animator = NativeAnimator(
                duration: duration,
                curve: curve
            )
        } else {
            self.animator = self.legacyAnimator
        }
    }

    public func merge(with other: HYControlledTransition, forceRestart: Bool) {
        if let animator = self.animator as? NativeAnimator,
            let otherAnimator = other.animator as? NativeAnimator
        {
            animator.merge(with: otherAnimator, forceRestart: forceRestart)
        }
    }
}
