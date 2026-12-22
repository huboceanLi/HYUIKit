import UIKit

/// 用同一张路径遮罩裁剪底色和渐变层。滚动只移动视图，不重绘每一行。
final class ListSkeletonView: UIView {
    private let shapes = CAShapeLayer()
    private let band = CAGradientLayer()
    // 折叠页头或拖动窗口时会重算动画行程，沿用起点以保留当前进度。
    private let animationStart = CACurrentMediaTime()
    private var renderedSize = CGSize.zero
    private var direction: UIUserInterfaceLayoutDirection?
    var configuration: HYListSkeleton {
        didSet { invalidateLayout() }
    }

    init(_ configuration: HYListSkeleton) {
        self.configuration = configuration
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        clipsToBounds = true
        layer.mask = shapes
        layer.addSublayer(band)
        band.startPoint = CGPoint(x: 0, y: 0.5)
        band.endPoint = CGPoint(x: 1, y: 0.5)
        for name in [
            UIAccessibility.reduceMotionStatusDidChangeNotification,
            UIApplication.didBecomeActiveNotification,
        ] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(animationChanged(_:)), name: name, object: nil)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateAnimation()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        invalidateLayout()
    }

    func invalidateLayout() {
        direction = nil
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let currentDirection = effectiveUserInterfaceLayoutDirection
        guard renderedSize != bounds.size || direction != currentDirection else { return }
        renderedSize = bounds.size
        direction = currentDirection
        let path = configuration.path(
            size: bounds.size, direction: currentDirection, traits: traitCollection)
        let highlight = configuration.highlightColor.resolvedColor(with: traitCollection)
        let clear = highlight.withAlphaComponent(0).cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backgroundColor = configuration.fillColor
        shapes.frame = bounds
        shapes.path = path
        band.colors = [clear, highlight.cgColor, clear]
        CATransaction.commit()
        updateAnimation()
    }

    @objc private func animationChanged(_ notification: Notification) {
        updateAnimation()
    }

    private func updateAnimation() {
        shapes.removeAnimation(forKey: "pulse")
        band.removeAnimation(forKey: "sweep")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        band.isHidden = true
        guard window != nil, direction != nil, !bounds.isEmpty,
            !UIAccessibility.isReduceMotionEnabled
        else { return }
        switch configuration.animation {
        case .none:
            break
        case .pulse(let duration):
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.beginTime = shapes.convertTime(animationStart, from: nil)
            pulse.fromValue = 1
            pulse.toValue = 0.45
            pulse.duration = (duration.isFinite && duration > 0 ? duration : 1.5) / 2
            pulse.autoreverses = true
            pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            pulse.repeatCount = .infinity
            shapes.add(pulse, forKey: "pulse")
        case .shimmer(let axis, let duration):
            addSweep(axis, duration: duration)
        }
    }

    private func addSweep(_ axis: HYListSkeleton.Direction, duration: TimeInterval) {
        let vertical = axis == .vertical
        let reversed = !vertical && direction == .rightToLeft
        let length = vertical ? bounds.height : bounds.width
        let cross = vertical ? bounds.width : bounds.height
        let width = min(260, max(100, length * 0.55))
        let tilt: CGFloat = axis == .diagonal ? .pi / 10 : 0
        // 倾斜后仍覆盖整个横截面，首尾两帧的高光均在可见区域外。
        let margin = (width / cos(tilt) + cross * tan(tilt)) / 2
        let angle = vertical ? CGFloat.pi / 2 : (reversed ? -tilt : tilt)
        let height = cross / cos(tilt) + width * tan(tilt)
        band.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        band.position =
            vertical ? CGPoint(x: cross / 2, y: -margin) : CGPoint(x: -margin, y: cross / 2)
        band.setAffineTransform(CGAffineTransform(rotationAngle: angle))
        band.isHidden = false

        let sweep = CABasicAnimation(keyPath: vertical ? "position.y" : "position.x")
        sweep.beginTime = band.convertTime(animationStart, from: nil)
        sweep.fromValue = reversed ? length + margin : -margin
        sweep.toValue = reversed ? -margin : length + margin
        sweep.duration = duration.isFinite && duration > 0 ? duration : 1.5
        sweep.timingFunction = CAMediaTimingFunction(name: .linear)
        sweep.repeatCount = .infinity
        band.add(sweep, forKey: "sweep")
    }
}
