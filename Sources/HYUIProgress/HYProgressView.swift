import HYUIDesign
import UIKit

/// 支持确定进度与等待状态的进度条。中央内容可放取消按钮等业务控件。
public final class HYProgressView: UIView {
    public enum Style { case linear, circular }

    /// 修改样式保留进度。线形模式从阅读起点向终点绘制。
    public var style: Style {
        didSet {
            invalidateIntrinsicContentSize()
            setNeedsLayout()
        }
    }
    /// 轨道厚度。非正数使用默认值。
    public var thickness: CGFloat = 4 {
        didSet {
            invalidateIntrinsicContentSize()
            setNeedsLayout()
        }
    }
    /// 填充色和轨道色传 nil 恢复主题色。
    public var progressColor: UIColor? { didSet { applyColors() } }
    public var trackColor: UIColor? { didSet { applyColors() } }
    /// 中央视图在圆环内部按自身测量尺寸居中。
    public var centerView: UIView? {
        didSet {
            guard oldValue !== centerView else { return }
            if let centerView, isDescendant(of: centerView) {
                self.centerView = oldValue
                return
            }
            if oldValue?.superview === self { oldValue?.removeFromSuperview() }
            if let centerView { addSubview(centerView) }
            isAccessibilityElement = centerView == nil
            setNeedsLayout()
        }
    }
    /// 进度范围 0...1，设置进度会退出等待状态。
    public var progress: CGFloat {
        get { value }
        set { setProgress(newValue, animated: false) }
    }
    /// 等待时保留已知进度，恢复后继续显示。
    public var isIndeterminate = false {
        didSet {
            guard oldValue != isIndeterminate else { return }
            render(animated: false)
        }
    }

    private let track = CAShapeLayer()
    private let fill = CAShapeLayer()
    private var value: CGFloat = 0
    private var stroke: CGFloat { thickness.isFinite && thickness > 0 ? thickness : 4 }
    private lazy var source = hyDesignSource()

    public init(style: Style = .linear) {
        self.style = style
        super.init(frame: .zero)
        isAccessibilityElement = true
        accessibilityTraits = .updatesFrequently
        for shape in [track, fill] {
            shape.fillColor = nil
            shape.lineCap = .round
            layer.addSublayer(shape)
        }
        source.bind(self, key: "HYProgress") { view, _, _ in
            view.applyColors()
            view.updateValue()
            view.setNeedsLayout()
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(updateMotion),
            name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
        render(animated: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// 从动画当前显示的进度继续，避免多次更新时跳回旧终点。
    public func setProgress(_ progress: CGFloat, animated: Bool) {
        value = progress.isFinite ? min(1, max(0, progress)) : 0
        if isIndeterminate { isIndeterminate = false } else { render(animated: animated) }
    }

    public override var intrinsicContentSize: CGSize {
        if style == .linear { return CGSize(width: UIView.noIntrinsicMetric, height: stroke) }
        let side = max(44, stroke * 3)
        return CGSize(width: side, height: side)
    }

    public override func sizeThatFits(_ size: CGSize) -> CGSize {
        if style == .linear { return CGSize(width: max(0, size.width), height: stroke) }
        return intrinsicContentSize
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let line = min(stroke, bounds.width, bounds.height)
        let radius = max(0, (min(bounds.width, bounds.height) - line) / 2)
        let path: UIBezierPath
        switch style {
        case .circular:
            path = UIBezierPath(
                arcCenter: CGPoint(x: bounds.width / 2, y: bounds.height / 2),
                radius: radius, startAngle: -.pi / 2, endAngle: .pi * 1.5, clockwise: true)
        case .linear:
            path = UIBezierPath()
            let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
            let left = CGPoint(x: line / 2, y: bounds.height / 2)
            let right = CGPoint(x: bounds.width - line / 2, y: bounds.height / 2)
            path.move(to: rtl ? right : left)
            path.addLine(to: rtl ? left : right)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for shape in [track, fill] {
            shape.frame = bounds
            shape.path = path.cgPath
            shape.lineWidth = line
        }
        CATransaction.commit()
        if let centerView {
            let limit =
                style == .circular ? max(0, 2 * radius - line) : min(bounds.width, bounds.height)
            let fit = centerView.sizeThatFits(CGSize(width: limit, height: limit))
            let width = min(limit, max(0, fit.width))
            let height = min(limit, max(0, fit.height))
            centerView.frame = CGRect(
                x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width,
                height: height)
        }
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        applyColors()
        setNeedsLayout()
    }

    private func applyColors() {
        let color = progressColor ?? source.snapshot.design.color(.primary)
        fill.strokeColor = color.resolvedColor(with: traitCollection).cgColor
        track.strokeColor =
            (trackColor ?? color.withAlphaComponent(0.16)).resolvedColor(with: traitCollection)
            .cgColor
    }

    private func updateValue() {
        if isIndeterminate {
            accessibilityValue = source.snapshot.text("hy.status.loading")
        } else {
            accessibilityValue = NumberFormatter.localizedString(
                from: NSNumber(value: Double(value)), number: .percent)
        }
    }

    private func render(animated: Bool) {
        let previous = fill.presentation()?.strokeEnd ?? fill.strokeEnd
        fill.removeAnimation(forKey: "progress")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fill.strokeEnd = isIndeterminate ? 0.3 : value
        CATransaction.commit()
        updateValue()
        updateMotion()
        guard animated, window != nil, UIView.areAnimationsEnabled,
            !UIAccessibility.isReduceMotionEnabled
        else { return }
        let change = CABasicAnimation(keyPath: "strokeEnd")
        change.fromValue = previous
        change.toValue = value
        change.duration = 0.22
        fill.add(change, forKey: "progress")
    }

    public override var isHidden: Bool { didSet { updateMotion() } }
    public override func didMoveToWindow() {
        super.didMoveToWindow()
        updateMotion()
    }

    @objc private func updateMotion() {
        guard isIndeterminate, window != nil, !isHidden, !UIAccessibility.isReduceMotionEnabled
        else {
            fill.removeAnimation(forKey: "waiting")
            return
        }
        guard fill.animation(forKey: "waiting") == nil else { return }
        let motion = CAAnimationGroup()
        motion.duration = 1
        motion.repeatCount = .infinity
        motion.autoreverses = true
        motion.animations = ["strokeStart", "strokeEnd"].map { key in
            let part = CABasicAnimation(keyPath: key)
            part.fromValue = key == "strokeStart" ? 0.0 : 0.3
            part.toValue = key == "strokeStart" ? 0.7 : 1.0
            part.duration = 1
            return part
        }
        fill.add(motion, forKey: "waiting")
    }
}
