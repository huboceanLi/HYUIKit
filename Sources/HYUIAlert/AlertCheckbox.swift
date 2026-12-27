import UIKit
import HYUIDesign
import HYUIOverlay

/// 居中弹窗的可选项。点击整行切换，使用 isSelected 读取状态，用户操作发送 valueChanged。
@MainActor
public final class HYAlertCheckbox: UIControl {
    /// 默认按当前文字的实际笔画增高。关闭后恢复原生行高。
    public var adjustsLineHeightForContent = true {
        didSet {
            guard oldValue != adjustsLineHeightForContent else { return }
            label.adjustsLineHeightForContent = adjustsLineHeightForContent
            invalidateIntrinsicContentSize()
            setNeedsLayout()
            superview?.setNeedsLayout()
        }
    }

    private let icon = UIView()
    private let label: HYAdaptiveLabel
    private var lastWidth: CGFloat = 0
    private let check = UIImageView()
    private let ring = UIImageView()
    private var animates: Bool
    private weak var handle: HYOverlayHandle?
    private var actionIndex: Int?
    private var animatedChange = false
    private var revision = 0

    /// 文案由宿主本地化。selected 控制初始勾选状态，默认不勾选。
    public init(_ title: String, selected: Bool = false, design: HYDesign? = nil, context: HYDesignContext? = nil) {
        let inherits = design == nil
        let design = context?.snapshot.design ?? design ?? HYDesignContext.shared.snapshot.design
        animates = design.animation.enabled
        label = design.label(title, HYFont.f17.regular, color: .textSecondary)
        super.init(frame: .zero)
        isAccessibilityElement = true
        accessibilityLabel = title
        label.textAlignment = .natural
        for child in [icon, label] {
            child.isUserInteractionEnabled = false
            addSubview(child)
        }
        for image in [ring, check] {
            image.frame = CGRect(x: 0, y: 0, width: 20, height: 20)
            image.contentMode = .scaleAspectFit
            icon.addSubview(image)
        }
        updateIcons()
        check.tintColor = design.color(.primary)
        ring.tintColor = UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 64 / 255) : UIColor(white: 18 / 255, alpha: 77 / 255)
        }
        let source = context ?? (inherits ? hyDesignSource(tracksHierarchy: false) : nil)
        source?.bind(self, key: "HYAlert.checkbox") { box, snapshot, _ in
            snapshot.apply(to: box)
            box.animates = snapshot.design.animation.enabled
            box.accessibilityLabel = snapshot.text(title)
            box.check.tintColor = snapshot.design.color(.primary)
            box.label.text = box.accessibilityLabel
            box.label.font = snapshot.design.font(HYFont.f17.regular)
            box.label.textColor = snapshot.design.color(.textSecondary)
            box.label.adjustsFontForContentSizeCategory = snapshot.design.fonts.dynamicType
            box.invalidateIntrinsicContentSize()
            box.superview?.setNeedsLayout()
            box.setNeedsLayout()
        }
        isSelected = selected
        update(animated: false)
        addAction(UIAction { [weak self] _ in self?.toggleSelection() }, for: .touchUpInside)
    }

    // 资源包只包含独立 PNG，直接按倍率读取，避免系统尝试查找不存在的 Assets.car。
    private static func icons(scale: Int) -> (check: UIImage?, ring: UIImage?) {
        func image(_ name: String) -> UIImage? {
            let filename = "\(name)@\(scale)x"
            guard let path = HYAlert.resources?.path(forResource: filename, ofType: "png")
            else { return nil }
            return UIImage(contentsOfFile: path)
        }
        return (
            image("HYAlertChecked")?.withRenderingMode(.alwaysOriginal),
            image("HYAlertUnchecked")?.withRenderingMode(.alwaysTemplate)
        )
    }

    private static let doubleScaleIcons = icons(scale: 2)
    private static let tripleScaleIcons = icons(scale: 3)

    private func updateIcons() {
        let icons =
            traitCollection.displayScale >= 3 ? Self.tripleScaleIcons : Self.doubleScaleIcons
        check.image = icons.check ?? UIImage(systemName: "checkmark.circle.fill")
        ring.image = icons.ring ?? UIImage(systemName: "circle")
    }

    /// 移到不同像素密度的屏幕时重新匹配资源。
    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.displayScale != traitCollection.displayScale {
            updateIcons()
        }
    }

    public override var intrinsicContentSize: CGSize {
        let natural = label.intrinsicContentSize.width + 30
        let limit = CGSize(
            width: bounds.width > 0 ? bounds.width : natural, height: .greatestFiniteMagnitude)
        return CGSize(width: natural, height: sizeThatFits(limit).height)
    }

    public override func sizeThatFits(_ size: CGSize) -> CGSize {
        let text = label.sizeThatFits(
            CGSize(width: max(1, size.width - 30), height: .greatestFiniteMagnitude))
        return CGSize(
            width: max(0, min(size.width, ceil(text.width) + 30)),
            height: max(22, ceil(text.height)))
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        hyRefreshDesignContext()
        if lastWidth != bounds.width {
            lastWidth = bounds.width
            invalidateIntrinsicContentSize()
        }
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let side = min(20, bounds.width, bounds.height)
        icon.frame = CGRect(
            x: rtl ? bounds.width - side : 0, y: bounds.midY - side / 2, width: side, height: side)
        for image in [check, ring] { image.frame = icon.bounds }
        label.frame = CGRect(
            x: rtl ? 0 : 30, y: 0, width: max(0, bounds.width - 30), height: bounds.height)
    }

    public override func didMoveToSuperview() {
        super.didMoveToSuperview()
        hyRefreshDesignContext()
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        hyRefreshDesignContext()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// 将勾选状态同步到指定操作，绑定时立即生效。未绑定时可作为普通可选项读取。
    public func bind(to handle: HYOverlayHandle?, actionAt index: Int) {
        self.handle = handle
        actionIndex = index
        handle?.setActionEnabled(isSelected, at: index)
    }

    public override var isSelected: Bool {
        didSet {
            guard oldValue != isSelected else { return }
            if let actionIndex { handle?.setActionEnabled(isSelected, at: actionIndex) }
            update(animated: animatedChange)
        }
    }

    /// 单行布局保留紧凑高度，点击热区向上下的空白处扩展。
    public override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: 0, dy: -max(0, 44 - bounds.height) / 2).contains(point)
    }

    private func toggleSelection() {
        guard isEnabled, isUserInteractionEnabled else { return }
        animatedChange = true
        isSelected.toggle()
        animatedChange = false
        sendActions(for: .valueChanged)
    }

    public override func accessibilityActivate() -> Bool {
        guard isEnabled, isUserInteractionEnabled else { return false }
        toggleSelection()
        return true
    }

    // 只替换两张图片自己的动画。快速反复点击时，过期回调不能覆盖最后一次选择。
    private func update(animated: Bool) {
        accessibilityTraits = isSelected ? [.button, .selected] : .button
        revision &+= 1
        let current = revision
        finishAnimation()
        guard animated, animates, !UIAccessibility.isReduceMotionEnabled else { return }
        check.isHidden = false
        ring.isHidden = false
        let duration = isSelected ? 0.3 : 0.2
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, revision == current else { return }
            finishAnimation()
        }
        let scale = CAKeyframeAnimation(keyPath: "transform.scale")
        scale.values = isSelected ? [0.9, 0.9, 1.1, 1] : [1, 0.9]
        scale.keyTimes = isSelected ? [0, NSNumber(value: 1.0 / 3), NSNumber(value: 2.0 / 3), 1] : [0, 1]
        add(scale, to: check, duration: duration)
        if isSelected {
            let opacity = CAKeyframeAnimation(keyPath: "opacity")
            opacity.values = [0, 1, 1]
            opacity.keyTimes = [0, NSNumber(value: 0.05 / duration), 1]
            opacity.calculationMode = .discrete
            add(opacity, to: check, duration: duration)
        }
        let outline = CABasicAnimation(keyPath: "transform.scale")
        outline.fromValue = isSelected ? 1 : 0
        outline.toValue = isSelected ? 0 : 1
        add(outline, to: ring, duration: duration)
        CATransaction.commit()
    }

    private func add(_ animation: CAPropertyAnimation, to image: UIImageView, duration: TimeInterval) {
        animation.duration = duration
        animation.fillMode = .forwards
        animation.isRemovedOnCompletion = false
        image.layer.add(animation, forKey: animation.keyPath)
    }

    private func finishAnimation() {
        check.isHidden = !isSelected
        ring.isHidden = isSelected
        check.layer.removeAnimation(forKey: "opacity")
        check.layer.removeAnimation(forKey: "transform.scale")
        ring.layer.removeAnimation(forKey: "transform.scale")
    }
}
