import HYUIDesign
import UIKit

/// 气泡负责裁剪和缩放，两个数字独立滚动。模型层始终保留最终状态。
final class BadgeBubble: UIView {
    private static let duration: CFTimeInterval = 0.2
    private let current = HYAdaptiveLabel()
    private let previous = HYAdaptiveLabel()
    private var outline = UIColor.clear
    var adjustsLineHeightForContent = true {
        didSet {
            guard oldValue != adjustsLineHeightForContent else { return }
            current.adjustsLineHeightForContent = adjustsLineHeightForContent
            previous.adjustsLineHeightForContent = adjustsLineHeightForContent
            if !bounds.isEmpty { display(current.text, animated: false, force: true) }
        }
    }

    init(design: HYDesign) {
        super.init(frame: .zero)
        accessibilityIdentifier = "HYBadgeView.bubble"
        accessibilityElementsHidden = true
        isUserInteractionEnabled = false
        clipsToBounds = true
        layer.borderWidth = 1.5
        current.accessibilityIdentifier = "HYBadgeView.bubble.current"
        previous.accessibilityIdentifier = "HYBadgeView.bubble.previous"
        previous.alpha = 0
        for label in [previous, current] {
            label.textAlignment = .center
            // 角标尺寸受按钮边缘空间限制，数字使用固定字号。
            label.font = design.font(HYFont.system.fixed.size(12).semibold)
            addSubview(label)
        }
        apply(design)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func apply(_ design: HYDesign) {
        backgroundColor = design.color(.destructive)
        outline = design.color(.background)
        current.textColor = design.color(.onPrimary)
        previous.textColor = current.textColor
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.borderColor = outline.resolvedColor(with: traitCollection).cgColor
    }

    /// 圆点与数字直接切换。连续的 99+ 不重复滚动。
    func display(_ text: String?, animated: Bool, force: Bool = false) {
        let first = bounds.isEmpty
        guard force || first || current.text != text else { return }
        stopMotion()
        previous.text = current.text
        current.text = text
        let height: CGFloat = text == nil ? 11 : current.lineHeight(minimum: 20, width: .greatestFiniteMagnitude)
        let width =
            text == nil ? height : max(height, ceil(current.intrinsicContentSize.width) + 10)
        bounds.size = CGSize(width: width, height: height)
        layer.cornerRadius = height / 2
        current.frame = bounds
        previous.bounds.size = CGSize(
            width: max(width, ceil(previous.intrinsicContentSize.width)), height: height)
        previous.center = CGPoint(x: bounds.midX, y: bounds.midY)

        guard animated, text != nil else { return }
        if first {
            scale([0, 1.2, 1])
            animate(layer, "opacity", from: 0, to: 1, duration: Self.duration / 2)
        } else if previous.text != nil {
            // 增减都向上滚动半个气泡高度。
            animate(previous.layer, "transform.translation.y", from: 0, to: -height / 2)
            animate(previous.layer, "opacity", from: 1, to: 0)
            animate(current.layer, "transform.translation.y", from: height / 2, to: 0)
            animate(current.layer, "opacity", from: 0, to: 1)
            scale([1, 1.1, 1])
        }
    }

    /// 退场视图不再复用，完成回调只能移除它自己。
    func dismiss(animated: Bool, completion: @escaping () -> Void) {
        stopMotion()
        guard animated, current.text != nil else {
            removeFromSuperview()
            completion()
            return
        }
        let shrink = CABasicAnimation(keyPath: "transform.scale")
        shrink.fromValue = 1
        shrink.toValue = 0
        shrink.duration = Self.duration
        shrink.fillMode = .forwards
        shrink.isRemovedOnCompletion = false
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            self?.removeFromSuperview()
            completion()
        }
        layer.add(shrink, forKey: "transform.scale")
        CATransaction.commit()
    }

    func stopMotion() {
        layer.removeAnimation(forKey: "transform.scale")
        layer.removeAnimation(forKey: "opacity")
        for label in [previous, current] {
            label.layer.removeAnimation(forKey: "transform.translation.y")
            label.layer.removeAnimation(forKey: "opacity")
        }
    }

    private func scale(_ values: [Double]) {
        let animation = CAKeyframeAnimation(keyPath: "transform.scale")
        animation.values = values
        animation.duration = Self.duration
        layer.add(animation, forKey: "transform.scale")
    }

    private func animate(
        _ target: CALayer, _ path: String, from: CGFloat, to: CGFloat,
        duration: CFTimeInterval = BadgeBubble.duration
    ) {
        let animation = CABasicAnimation(keyPath: path)
        animation.fromValue = from
        animation.toValue = to
        animation.duration = duration
        target.add(animation, forKey: path)
    }
}
