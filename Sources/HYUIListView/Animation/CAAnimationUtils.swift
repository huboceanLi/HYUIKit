import HYUIKitRuntimeUtils
import UIKit

@objc private class HYCALayerAnimationDelegate: NSObject, CAAnimationDelegate {
    private let keyPath: String?
    var completion: ((Bool) -> Void)?

    init(animation: CAAnimation, completion: ((Bool) -> Void)?) {
        if let animation = animation as? CABasicAnimation {
            self.keyPath = animation.keyPath
        } else {
            self.keyPath = nil
        }
        self.completion = completion

        super.init()
    }

    @objc func animationDidStop(_ anim: CAAnimation, finished flag: Bool) {
        if let anim = anim as? CABasicAnimation {
            if anim.keyPath != self.keyPath {
                return
            }
        }
        if let completion = self.completion {
            completion(flag)
            self.completion = nil
        }
    }
}

let hyCAMediaTimingFunctionSpring = "CAAnimationUtilsSpringCurve"
let hyCAMediaTimingFunctionCustomSpringPrefix = "CAAnimationUtilsSpringCustomCurve"

extension CAAnimation {
    var completion: ((Bool) -> Void)? {
        get {
            if let delegate = self.delegate as? HYCALayerAnimationDelegate {
                return delegate.completion
            } else {
                return nil
            }
        }
        set(value) {
            if let delegate = self.delegate as? HYCALayerAnimationDelegate {
                delegate.completion = value
            } else {
                self.delegate = HYCALayerAnimationDelegate(animation: self, completion: value)
            }
        }
    }
}

private func adjustFrameRate(animation: CAAnimation) {
    guard (animation as? CABasicAnimation)?.keyPath != "opacity" else { return }
    let maximum = Float(UIScreen.main.maximumFramesPerSecond)
    guard maximum > 60 else { return }
    animation.preferredFrameRateRange = CAFrameRateRange(
        minimum: 30, maximum: maximum, preferred: maximum)
}

extension CALayer {
    func hyListViewMakeAnimation(
        from: Any?, to: Any, keyPath: String, timingFunction: String, duration: Double,
        delay: Double = 0.0, mediaTimingFunction: CAMediaTimingFunction? = nil,
        removeOnCompletion: Bool = true, additive: Bool = false, completion: ((Bool) -> Void)? = nil
    ) -> CAAnimation {
        if timingFunction.hasPrefix(hyCAMediaTimingFunctionCustomSpringPrefix) {
            let components = timingFunction.components(separatedBy: "_")
            let mass: Float
            let stiffness: Float
            let damping: Float
            let initialVelocity: Float
            if components.count >= 5 {
                mass = Float(components[1]) ?? 5.0
                stiffness = Float(components[2]) ?? 900.0
                damping = Float(components[3]) ?? 100.0
                initialVelocity = Float(components[4]) ?? 0.0
            } else {
                mass = 5.0
                stiffness = 900.0
                damping = components.count > 1 ? (Float(components[1]) ?? 100.0) : 100.0
                initialVelocity = components.count > 2 ? (Float(components[2]) ?? 0.0) : 0.0
            }

            let animation = CASpringAnimation(keyPath: keyPath)
            animation.fromValue = from
            animation.toValue = to
            animation.isRemovedOnCompletion = removeOnCompletion
            animation.fillMode = .forwards
            if let completion = completion {
                animation.delegate = HYCALayerAnimationDelegate(
                    animation: animation, completion: completion)
            }
            animation.mass = CGFloat(mass)
            animation.stiffness = CGFloat(stiffness)
            animation.damping = CGFloat(damping)
            animation.initialVelocity = CGFloat(initialVelocity)
            animation.duration = animation.settlingDuration
            animation.timingFunction = CAMediaTimingFunction.init(name: .linear)
            let k = Float(animationDurationFactorImpl())
            var speed: Float = 1.0
            if k != 0 && k != 1 {
                speed = Float(1.0) / k
            }
            animation.speed = speed * Float(animation.duration / duration)
            animation.isAdditive = additive
            if !delay.isZero {
                animation.beginTime =
                    self.convertTime(CACurrentMediaTime(), from: nil) + delay
                    * animationDurationFactorImpl()
                animation.fillMode = .both
            }
            adjustFrameRate(animation: animation)

            return animation
        } else if timingFunction == hyCAMediaTimingFunctionSpring {
            if #available(iOS 26.0, *), abs(duration - 0.3832) <= 0.0001 {
                let animation = make26SpringAnimationImpl(keyPath, duration)
                animation.fromValue = from
                animation.toValue = to
                animation.isRemovedOnCompletion = removeOnCompletion
                animation.fillMode = .forwards
                if let completion {
                    animation.delegate = HYCALayerAnimationDelegate(
                        animation: animation, completion: completion)
                }

                let k = Float(animationDurationFactorImpl())
                var speed: Float = 1.0
                if k != 0 && k != 1 {
                    speed = Float(1.0) / k
                }

                animation.speed = speed * Float(animation.duration / duration)
                animation.isAdditive = additive

                if !delay.isZero {
                    animation.beginTime =
                        self.convertTime(CACurrentMediaTime(), from: nil) + delay
                        * animationDurationFactorImpl()
                    animation.fillMode = .both
                }

                adjustFrameRate(animation: animation)

                return animation
            } else if duration == 0.5 {
                let animation = hyListViewMakeSpringAnimation(keyPath, duration: duration)
                animation.fromValue = from
                animation.toValue = to
                animation.isRemovedOnCompletion = removeOnCompletion
                animation.fillMode = .forwards
                if let completion = completion {
                    animation.delegate = HYCALayerAnimationDelegate(
                        animation: animation, completion: completion)
                }

                let k = Float(animationDurationFactorImpl())
                var speed: Float = 1.0
                if k != 0 && k != 1 {
                    speed = Float(1.0) / k
                }

                animation.speed = speed * Float(animation.duration / duration)
                animation.isAdditive = additive

                if !delay.isZero {
                    animation.beginTime =
                        self.convertTime(CACurrentMediaTime(), from: nil) + delay
                        * animationDurationFactorImpl()
                    animation.fillMode = .both
                }

                adjustFrameRate(animation: animation)

                return animation
            } else {
                let k = Float(animationDurationFactorImpl())
                var speed: Float = 1.0
                if k != 0 && k != 1 {
                    speed = Float(1.0) / k
                }

                let animation = CABasicAnimation(keyPath: keyPath)
                animation.fromValue = from
                animation.toValue = to
                animation.duration = duration

                animation.timingFunction = CAMediaTimingFunction(
                    controlPoints: 0.380, 0.700, 0.125, 1.000)

                animation.isRemovedOnCompletion = removeOnCompletion
                animation.fillMode = .forwards
                animation.speed = speed
                animation.isAdditive = additive
                if let completion = completion {
                    animation.delegate = HYCALayerAnimationDelegate(
                        animation: animation, completion: completion)
                }

                if !delay.isZero {
                    animation.beginTime =
                        self.convertTime(CACurrentMediaTime(), from: nil) + delay
                        * animationDurationFactorImpl()
                    animation.fillMode = .both
                }

                adjustFrameRate(animation: animation)

                return animation
            }
        } else {
            let k = Float(animationDurationFactorImpl())
            var speed: Float = 1.0
            if k != 0 && k != 1 {
                speed = Float(1.0) / k
            }

            let animation = CABasicAnimation(keyPath: keyPath)
            animation.fromValue = from
            animation.toValue = to
            animation.duration = duration
            if let mediaTimingFunction = mediaTimingFunction {
                animation.timingFunction = mediaTimingFunction
            } else {
                switch timingFunction {
                case CAMediaTimingFunctionName.linear.rawValue,
                    CAMediaTimingFunctionName.easeIn.rawValue,
                    CAMediaTimingFunctionName.easeOut.rawValue,
                    CAMediaTimingFunctionName.easeInEaseOut.rawValue,
                    CAMediaTimingFunctionName.default.rawValue:
                    animation.timingFunction = CAMediaTimingFunction(
                        name: CAMediaTimingFunctionName(rawValue: timingFunction))
                default:
                    animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                }

            }
            animation.isRemovedOnCompletion = removeOnCompletion
            animation.fillMode = .forwards
            animation.speed = speed
            animation.isAdditive = additive
            if let completion = completion {
                animation.delegate = HYCALayerAnimationDelegate(
                    animation: animation, completion: completion)
            }

            if !delay.isZero {
                animation.beginTime =
                    self.convertTime(CACurrentMediaTime(), from: nil) + delay
                    * animationDurationFactorImpl()
                animation.fillMode = .both
            }

            adjustFrameRate(animation: animation)

            return animation
        }
    }

    func hyListViewAnimate(
        from: Any?, to: Any, keyPath: String, timingFunction: String, duration: Double,
        delay: Double = 0.0, mediaTimingFunction: CAMediaTimingFunction? = nil,
        removeOnCompletion: Bool = true, additive: Bool = false,
        completion: ((Bool) -> Void)? = nil, key: String? = nil
    ) {
        let animation = self.hyListViewMakeAnimation(
            from: from, to: to, keyPath: keyPath, timingFunction: timingFunction,
            duration: duration, delay: delay, mediaTimingFunction: mediaTimingFunction,
            removeOnCompletion: removeOnCompletion, additive: additive, completion: completion)
        self.add(animation, forKey: key ?? (additive ? nil : keyPath))
    }

    func hyListViewAnimateKeyframes(
        values: [AnyObject], keyTimes: [NSNumber]? = nil, duration: Double, keyPath: String,
        timingFunction: String = CAMediaTimingFunctionName.linear.rawValue,
        mediaTimingFunction: CAMediaTimingFunction? = nil, removeOnCompletion: Bool = true,
        additive: Bool = false, completion: ((Bool) -> Void)? = nil
    ) {
        let k = Float(animationDurationFactorImpl())
        var speed: Float = 1.0
        if k != 0 && k != 1 {
            speed = Float(1.0) / k
        }

        let animation = CAKeyframeAnimation(keyPath: keyPath)
        animation.values = values
        var effectiveKeyTimes: [NSNumber] = []
        if let keyTimes {
            effectiveKeyTimes = keyTimes
        } else {
            for i in 0..<values.count {
                if i == 0 {
                    effectiveKeyTimes.append(0.0)
                } else if i == values.count - 1 {
                    effectiveKeyTimes.append(1.0)
                } else {
                    effectiveKeyTimes.append((Double(i) / Double(values.count - 1)) as NSNumber)
                }
            }
        }
        animation.keyTimes = effectiveKeyTimes
        animation.speed = speed
        animation.duration = duration
        animation.isAdditive = additive
        animation.calculationMode = .linear
        if let mediaTimingFunction = mediaTimingFunction {
            animation.timingFunction = mediaTimingFunction
        } else {
            animation.timingFunction = CAMediaTimingFunction(
                name: CAMediaTimingFunctionName(rawValue: timingFunction))
        }
        animation.isRemovedOnCompletion = removeOnCompletion
        if let completion = completion {
            animation.delegate = HYCALayerAnimationDelegate(
                animation: animation, completion: completion)
        }

        adjustFrameRate(animation: animation)

        self.add(animation, forKey: keyPath)
    }

    func hyListViewSpringAnimation(
        from: AnyObject, to: AnyObject, keyPath: String, duration: Double, delay: Double = 0.0,
        initialVelocity: CGFloat = 0.0, damping: CGFloat = 88.0, removeOnCompletion: Bool = true,
        additive: Bool = false
    ) -> CABasicAnimation {
        let animation = hyListViewMakeSpringBounceAnimation(
            keyPath, initialVelocity: initialVelocity, damping: damping)
        animation.fromValue = from
        animation.toValue = to
        animation.isRemovedOnCompletion = removeOnCompletion
        animation.fillMode = .forwards

        let k = Float(animationDurationFactorImpl())
        var speed: Float = 1.0
        if k != 0 && k != 1 {
            speed = Float(1.0) / k
        }

        if !delay.isZero {
            animation.beginTime =
                self.convertTime(CACurrentMediaTime(), from: nil) + delay
                * animationDurationFactorImpl()
            animation.fillMode = .both
        }

        animation.speed = speed * Float(animation.duration / duration)
        animation.isAdditive = additive

        adjustFrameRate(animation: animation)

        return animation
    }

    func hyListViewAnimateAlpha(
        from: CGFloat, to: CGFloat, duration: Double, delay: Double = 0.0,
        timingFunction: String = CAMediaTimingFunctionName.easeInEaseOut.rawValue,
        mediaTimingFunction: CAMediaTimingFunction? = nil, removeOnCompletion: Bool = true,
        completion: ((Bool) -> Void)? = nil
    ) {
        self.hyListViewAnimate(
            from: NSNumber(value: Float(from)), to: NSNumber(value: Float(to)), keyPath: "opacity",
            timingFunction: timingFunction, duration: duration, delay: delay,
            mediaTimingFunction: mediaTimingFunction, removeOnCompletion: removeOnCompletion,
            completion: completion)
    }

    func hyListViewAnimateScale(
        from: CGFloat, to: CGFloat, duration: Double, delay: Double = 0.0,
        timingFunction: String = CAMediaTimingFunctionName.easeInEaseOut.rawValue,
        mediaTimingFunction: CAMediaTimingFunction? = nil, removeOnCompletion: Bool = true,
        additive: Bool = false, completion: ((Bool) -> Void)? = nil
    ) {
        self.hyListViewAnimate(
            from: NSNumber(value: Float(from)), to: NSNumber(value: Float(to)),
            keyPath: "transform.scale", timingFunction: timingFunction, duration: duration,
            delay: delay, mediaTimingFunction: mediaTimingFunction,
            removeOnCompletion: removeOnCompletion, additive: additive, completion: completion)
    }

    func hyListViewAnimateScaleX(
        from: CGFloat, to: CGFloat, duration: Double, delay: Double = 0.0,
        timingFunction: String = CAMediaTimingFunctionName.easeInEaseOut.rawValue,
        mediaTimingFunction: CAMediaTimingFunction? = nil, removeOnCompletion: Bool = true,
        completion: ((Bool) -> Void)? = nil
    ) {
        self.hyListViewAnimate(
            from: NSNumber(value: Float(from)), to: NSNumber(value: Float(to)),
            keyPath: "transform.scale.x", timingFunction: timingFunction, duration: duration,
            delay: delay, mediaTimingFunction: mediaTimingFunction,
            removeOnCompletion: removeOnCompletion, completion: completion)
    }

    func hyListViewAnimateScaleY(
        from: CGFloat, to: CGFloat, duration: Double, delay: Double = 0.0,
        timingFunction: String = CAMediaTimingFunctionName.easeInEaseOut.rawValue,
        mediaTimingFunction: CAMediaTimingFunction? = nil, removeOnCompletion: Bool = true,
        completion: ((Bool) -> Void)? = nil
    ) {
        self.hyListViewAnimate(
            from: NSNumber(value: Float(from)), to: NSNumber(value: Float(to)),
            keyPath: "transform.scale.y", timingFunction: timingFunction, duration: duration,
            delay: delay, mediaTimingFunction: mediaTimingFunction,
            removeOnCompletion: removeOnCompletion, completion: completion)
    }

    func hyListViewAnimatePosition(
        from: CGPoint, to: CGPoint, duration: Double, delay: Double = 0.0,
        timingFunction: String = CAMediaTimingFunctionName.easeInEaseOut.rawValue,
        mediaTimingFunction: CAMediaTimingFunction? = nil, removeOnCompletion: Bool = true,
        additive: Bool = false, force: Bool = false, completion: ((Bool) -> Void)? = nil
    ) {
        if from == to && !force {
            if let completion = completion {
                completion(true)
            }
            return
        }
        self.hyListViewAnimate(
            from: NSValue(cgPoint: from), to: NSValue(cgPoint: to), keyPath: "position",
            timingFunction: timingFunction, duration: duration, delay: delay,
            mediaTimingFunction: mediaTimingFunction, removeOnCompletion: removeOnCompletion,
            additive: additive, completion: completion)
    }

    func hyListViewAnimateBounds(
        from: CGRect, to: CGRect, duration: Double, delay: Double = 0.0, timingFunction: String,
        mediaTimingFunction: CAMediaTimingFunction? = nil, removeOnCompletion: Bool = true,
        additive: Bool = false, force: Bool = false, completion: ((Bool) -> Void)? = nil
    ) {
        if from == to && !force {
            if let completion = completion {
                completion(true)
            }
            return
        }
        self.hyListViewAnimate(
            from: NSValue(cgRect: from), to: NSValue(cgRect: to), keyPath: "bounds",
            timingFunction: timingFunction, duration: duration, delay: delay,
            mediaTimingFunction: mediaTimingFunction, removeOnCompletion: removeOnCompletion,
            additive: additive, completion: completion)
    }

    func hyListViewAnimateBoundsOriginYAdditive(
        from: CGFloat, to: CGFloat, duration: Double,
        timingFunction: String = CAMediaTimingFunctionName.easeInEaseOut.rawValue,
        mediaTimingFunction: CAMediaTimingFunction? = nil, removeOnCompletion: Bool = true,
        completion: ((Bool) -> Void)? = nil
    ) {
        self.hyListViewAnimate(
            from: from as NSNumber, to: to as NSNumber, keyPath: "bounds.origin.y",
            timingFunction: timingFunction, duration: duration,
            mediaTimingFunction: mediaTimingFunction, removeOnCompletion: removeOnCompletion,
            additive: true, completion: completion)
    }

    func hyListViewAnimateBoundsOriginYAdditive(
        from: CGFloat, to: CGFloat, duration: Double, mediaTimingFunction: CAMediaTimingFunction
    ) {
        self.hyListViewAnimate(
            from: from as NSNumber, to: to as NSNumber, keyPath: "bounds.origin.y",
            timingFunction: CAMediaTimingFunctionName.easeInEaseOut.rawValue, duration: duration,
            mediaTimingFunction: mediaTimingFunction, additive: true)
    }

    func hyListViewAnimateBoundsOriginAdditive(
        from: CGPoint, to: CGPoint, duration: Double, mediaTimingFunction: CAMediaTimingFunction
    ) {
        self.hyListViewAnimate(
            from: NSValue(cgPoint: from), to: NSValue(cgPoint: to), keyPath: "bounds.origin",
            timingFunction: CAMediaTimingFunctionName.easeInEaseOut.rawValue, duration: duration,
            mediaTimingFunction: mediaTimingFunction, additive: true)
    }

    func hyListViewAnimateBoundsOriginAdditive(
        from: CGPoint, to: CGPoint, duration: Double,
        timingFunction: String = CAMediaTimingFunctionName.easeInEaseOut.rawValue,
        mediaTimingFunction: CAMediaTimingFunction? = nil
    ) {
        self.hyListViewAnimate(
            from: NSValue(cgPoint: from), to: NSValue(cgPoint: to), keyPath: "bounds.origin",
            timingFunction: timingFunction, duration: duration,
            mediaTimingFunction: mediaTimingFunction, additive: true)
    }

    func hyListViewAnimateFrame(
        from: CGRect, to: CGRect, duration: Double, delay: Double = 0.0,
        timingFunction: String = CAMediaTimingFunctionName.easeInEaseOut.rawValue,
        mediaTimingFunction: CAMediaTimingFunction? = nil, removeOnCompletion: Bool = true,
        additive: Bool = false, force: Bool = false, completion: ((Bool) -> Void)? = nil
    ) {
        if from == to && !force {
            if let completion = completion {
                completion(true)
            }
            return
        }
        var interrupted = false
        var completedPosition = false
        var completedBounds = false
        let partialCompletion: () -> Void = {
            if interrupted || (completedPosition && completedBounds) {
                if let completion = completion {
                    completion(!interrupted)
                }
            }
        }

        var fromPosition = CGPoint(x: from.midX, y: from.midY)
        var toPosition = CGPoint(x: to.midX, y: to.midY)

        var fromBounds = CGRect(origin: self.bounds.origin, size: from.size)
        var toBounds = CGRect(origin: self.bounds.origin, size: to.size)

        if additive {
            fromPosition.x = -(toPosition.x - fromPosition.x)
            fromPosition.y = -(toPosition.y - fromPosition.y)
            toPosition = CGPoint()

            fromBounds.size.width = -(toBounds.width - fromBounds.width)
            fromBounds.size.height = -(toBounds.height - fromBounds.height)
            toBounds = CGRect()
        }

        self.hyListViewAnimatePosition(
            from: fromPosition, to: toPosition, duration: duration, delay: delay,
            timingFunction: timingFunction, mediaTimingFunction: mediaTimingFunction,
            removeOnCompletion: removeOnCompletion, additive: additive, force: force,
            completion: { value in
                if !value {
                    interrupted = true
                }
                completedPosition = true
                partialCompletion()
            })
        self.hyListViewAnimateBounds(
            from: fromBounds, to: toBounds, duration: duration, delay: delay,
            timingFunction: timingFunction, mediaTimingFunction: mediaTimingFunction,
            removeOnCompletion: removeOnCompletion, additive: additive, force: force,
            completion: { value in
                if !value {
                    interrupted = true
                }
                completedBounds = true
                partialCompletion()
            })
    }
}
