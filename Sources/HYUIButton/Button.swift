import UIKit
@_exported import HYUIDesign

/// 使用页面设计快照的原生按钮。支持多行标题、图文排列和居中加载。
@MainActor
public final class HYButton: UIButton {
    public typealias Role = HYButtonRole

    /// 横排随书写方向镜像。只有图片和文字同时存在时才保留间距。
    public enum ImagePosition { case leading, trailing, top, bottom }

    /// 未读角标。数量小于等于 0 时隐藏，超过 99 时显示 99+，读屏仍使用实际数量。
    public enum Badge: Equatable {
        case none
        case dot
        case count(Int)
    }

    /// 默认无角标。显示在按钮顶部末端，不改变按钮尺寸。加载时暂时隐藏，点击不会自动清除。
    /// 可见按钮的数字切换自动滚动。列表复用时可用 UIView.performWithoutAnimation 直接赋值。
    public var badge: Badge = .none {
        didSet {
            if !UIView.areAnimationsEnabled { stopBadgeMotion() }
            if badge != oldValue { updateBadge() }
        }
    }

    /// 将未读状态合并到原有读屏值，保留宿主的按钮名称和自定义值。
    public override var accessibilityValue: String? {
        get {
            guard !loading, badgeView != nil else { return super.accessibilityValue }
            let unread = localization.text("hy.status.unread", fallback: "Unread")
            let badgeValue: String
            if case .count(let count) = badge {
                badgeValue = "\(unread) \(count)"
            } else {
                badgeValue = unread
            }
            guard let value = super.accessibilityValue, !value.isEmpty else { return badgeValue }
            return value + ", " + badgeValue
        }
        set { super.accessibilityValue = newValue }
    }

    /// 拖出、重新进入及取消触摸时，按 UIKit 的实际高亮状态通知宿主。
    public var onHighlight: ((Bool) -> Void)?

    /// 设为 false 时使用当前设计配置的固定圆角。
    public var usesCapsuleShape: Bool {
        get { capsuleOverride ?? (design.theme.material == .automatic || design.theme.material == .glass) }
        set { capsuleOverride = newValue; applyShape() }
    }
    private var capsuleOverride: Bool?

    /// 加载时保留图文占位，阻止重复触发。结束时遵循宿主最近一次设置的可用状态。
    public var loading = false {
        didSet {
            guard loading != oldValue else { return }
            if loading {
                stopBadgeMotion()
                // 提交中的底色保持不变，避免系统禁用态覆盖玻璃主题色。
                previousAutomaticUpdates = automaticallyUpdatesConfiguration
                automaticallyUpdatesConfiguration = false
                super.isEnabled = false
                showIndicator()
            } else {
                indicator?.layer.removeAnimation(forKey: rotationKey)
                (indicator as? UIActivityIndicatorView)?.stopAnimating()
                indicator?.removeFromSuperview()
                indicator = nil
                automaticallyUpdatesConfiguration = previousAutomaticUpdates
                super.isEnabled = requestedEnabled
                setNeedsUpdateConfiguration()
            }
            updateContentVisibility()
            if badgeView != nil { setNeedsLayout() }
        }
    }

    public override var isEnabled: Bool {
        get { super.isEnabled }
        set {
            requestedEnabled = newValue
            if !loading { super.isEnabled = newValue }
        }
    }

    public override var isHighlighted: Bool {
        didSet {
            if oldValue != isHighlighted { onHighlight?(isHighlighted) }
        }
    }

    private var design: HYDesign
    private lazy var minimumHeight = heightAnchor.constraint(greaterThanOrEqualToConstant: design.components.button.height)
    private let styleRole: Role
    private var requestedEnabled = true
    private var previousAutomaticUpdates = true
    private var indicator: UIView?
    private var badgeView: ButtonBadgeView?
    private weak var exitingBadge: ButtonBadgeView?
    private lazy var localization = HYLocalization()
    private let rotationKey = "HYButton.rotation"

    /// 创建文字按钮。主操作和危险操作使用强调色，次要和取消使用中性底色。
    public init(_ title: String, role: Role = .primary, design: HYDesign? = nil,
                action: @escaping () -> Void) {
        self.design = design ?? HYDesignContext.shared.snapshot.design
        self.styleRole = role
        super.init(frame: .zero)
        if design == nil {
            bind(to: hyDesignSource(tracksHierarchy: false), title: title)
        } else {
            applyStyle(title: title)
            accessibilityLabel = title
        }
        minimumHeight.isActive = true
        addAction(UIAction { [weak self] _ in
            guard let self, self.isEnabled, !self.loading else { return }
            action()
        }, for: .touchUpInside)
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(refreshStyle),
                           name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(updateMotion),
                           name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
    }

    /// 原地更新样式与标题，不替换按钮、图片、事件和提交状态。
    public convenience init(_ title: String, image: UIImage? = nil, position: ImagePosition = .leading,
                            spacing: CGFloat = 8, role: Role = .primary, context: HYDesignContext,
                            action: @escaping () -> Void) {
        self.init(title, image: image, position: position, spacing: spacing, role: role,
                  design: context.snapshot.design, action: action)
        bind(to: context, title: title)
    }

    /// 跟随配置源更新标题、读屏名称和加载动效。重新绑定保留当前的提交状态。
    public func bind(
        to context: HYDesignContext, title: String, accessibilityLabel: String? = nil
    ) {
        context.bind(self, key: "HYButton") { button, snapshot, _ in
            let motionChanged = button.design.animation.enabled != snapshot.design.animation.enabled
            button.design = snapshot.design
            button.localization = snapshot.localization
            snapshot.apply(to: button)
            button.minimumHeight.constant = snapshot.design.components.button.height
            button.accessibilityLabel = snapshot.text(accessibilityLabel ?? title)
            button.applyStyle(title: snapshot.text(title))
            button.badgeView?.apply(snapshot.design)
            if motionChanged { button.updateMotion() }
            button.invalidateIntrinsicContentSize()
        }
    }

    /// 图文按钮。图片加载失败时自动收起间距。
    public convenience init(_ title: String, image: UIImage?, position: ImagePosition = .leading,
                            spacing: CGFloat = 8, role: Role = .primary, design: HYDesign? = nil,
                            action: @escaping () -> Void) {
        self.init(title, role: role, design: design, action: action)
        setContentImage(image, position: position, spacing: spacing)
    }

    /// 纯图标按钮。读屏名称由调用方提供，触控宽度至少为 44 pt。
    public convenience init(image: UIImage, accessibilityLabel: String, role: Role = .secondary,
                            design: HYDesign? = nil, context: HYDesignContext? = nil, action: @escaping () -> Void) {
        self.init("", image: image, role: role,
                  design: context?.snapshot.design ?? design ?? HYDesignContext.shared.snapshot.design, action: action)
        if design == nil || context != nil {
            bind(to: context ?? hyDesignSource(tracksHierarchy: false), title: "", accessibilityLabel: accessibilityLabel)
        } else {
            self.accessibilityLabel = accessibilityLabel
        }
        configuration?.contentInsets = .zero
        widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// 调整图片及其相对标题的位置，传 nil 移除图片。
    public func setContentImage(_ image: UIImage?, position: ImagePosition = .leading, spacing: CGFloat = 8) {
        guard var style = configuration else { return }
        style.image = image
        switch position {
        case .leading: style.imagePlacement = .leading
        case .trailing: style.imagePlacement = .trailing
        case .top: style.imagePlacement = .top
        case .bottom: style.imagePlacement = .bottom
        }
        let hasTitle = !(style.title ?? "").isEmpty
        style.imagePadding = image != nil && hasTitle ? max(0, spacing) : 0
        configuration = style
    }

    @objc private func refreshStyle() {
        applyStyle(title: configuration?.title ?? "")
    }

    private func applyStyle(title: String) {
        let base = design.buttonStyle(title, role: styleRole)
        var style = base
        #if compiler(>=6.2)
        if #available(iOS 26, *), !UIAccessibility.isReduceTransparencyEnabled,
           design.theme.material == .automatic || design.theme.material == .glass {
            let strong = styleRole == .primary || styleRole == .destructive
            style = strong ? .prominentGlass() : .glass()
            if strong {
                // 与贴底面板保持一致，深色模式下也用深底搭配浅色标题。
                let light = UITraitCollection(userInterfaceStyle: .light)
                style.baseBackgroundColor = base.baseBackgroundColor?.resolvedColor(with: light)
                style.baseForegroundColor = base.baseForegroundColor?.resolvedColor(with: light)
            } else {
                style.baseForegroundColor = base.baseForegroundColor
            }
        }
        #endif
        style.title = title.isEmpty ? nil : title
        style.titleAlignment = .center
        style.titleLineBreakMode = .byWordWrapping
        style.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { [design] attributes in
            var result = attributes
            result.font = design.font(HYFont.size(16).medium)
            return result
        }
        style.contentInsets = configuration?.contentInsets ?? .init(top: 10, leading: 16, bottom: 10, trailing: 16)
        if let current = configuration {
            style.image = current.image
            style.imagePlacement = current.imagePlacement
            style.imagePadding = current.imagePadding
            if current.title == title, let attributed = current.attributedTitle { style.attributedTitle = attributed }
            style.subtitle = current.subtitle
        }
        configuration = style
        applyShape()
        indicator?.tintColor = style.baseForegroundColor
        (indicator as? UIActivityIndicatorView)?.color = style.baseForegroundColor
        updateContentVisibility()
    }

    private func applyShape() {
        guard var style = configuration else { return }
        style.cornerStyle = usesCapsuleShape ? .capsule : .fixed
        if !usesCapsuleShape { style.background.cornerRadius = design.components.button.cornerRadius }
        configuration = style
    }

    private func updateBadge() {
        let animated = window != nil && !bounds.isEmpty && !isHidden && !loading &&
            design.animation.enabled && !UIAccessibility.isReduceMotionEnabled && UIView.areAnimationsEnabled
        exitingBadge?.removeFromSuperview()
        let text: String?
        switch badge {
        case .dot:
            text = nil
        case .count(let count) where count > 0:
            text = count > 99 ? "99+" : String(count)
        default:
            exitingBadge = badgeView
            badgeView = nil
            exitingBadge?.dismiss(animated: animated)
            return
        }

        let view = badgeView ?? ButtonBadgeView(design: design)
        if badgeView == nil {
            badgeView = view
            addSubview(view)
        }
        view.isHidden = loading
        view.display(text, animated: animated)
        layoutBadge()
    }

    private func stopBadgeMotion() {
        exitingBadge?.removeFromSuperview()
        badgeView?.stopMotion()
    }

    private func layoutBadge() {
        guard let badgeView, !badgeView.isHidden else { return }
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let inset = badgeView.bounds.width / 2 + 2
        badgeView.center = CGPoint(x: rtl ? bounds.minX + inset : bounds.maxX - inset,
                                   y: bounds.minY + (clipsToBounds ? badgeView.bounds.height / 2 : 4))
        if subviews.last !== badgeView { bringSubviewToFront(badgeView) }
    }

    private func showIndicator() {
        let view: UIView
        if let image = HYDesign.buttonLoadingImage(scale: traitCollection.displayScale) {
            let ring = UIImageView(image: image)
            ring.contentMode = .scaleAspectFit
            ring.bounds.size = CGSize(width: 24, height: 24)
            view = ring
        } else {
            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.hidesWhenStopped = false
            view = spinner
        }
        view.accessibilityIdentifier = "HYButton.loading"
        view.isAccessibilityElement = false
        view.isUserInteractionEnabled = false
        view.tintAdjustmentMode = .normal
        view.tintColor = configuration?.baseForegroundColor
        view.center = CGPoint(x: bounds.midX, y: bounds.midY)
        indicator = view
        addSubview(view)
        updateMotion()
    }

    @objc private func updateMotion() {
        let animate = design.animation.enabled && !UIAccessibility.isReduceMotionEnabled
        if !animate { stopBadgeMotion() }
        guard let indicator else { return }
        if let spinner = indicator as? UIActivityIndicatorView {
            spinner.color = indicator.tintColor
            if animate { spinner.startAnimating() } else { spinner.stopAnimating() }
            return
        }
        indicator.layer.removeAnimation(forKey: rotationKey)
        guard animate else { return }
        let rotation = CABasicAnimation(keyPath: "transform.rotation.z")
        rotation.toValue = 2 * Double.pi
        rotation.duration = 1
        rotation.repeatCount = .greatestFiniteMagnitude
        rotation.isRemovedOnCompletion = false
        indicator.layer.add(rotation, forKey: rotationKey)
    }

    private func updateContentVisibility() {
        // 保留原有布局，长标题加载前后高度相同。
        let opacity: CGFloat = loading ? 0 : 1
        titleLabel?.alpha = opacity
        subtitleLabel?.alpha = opacity
        imageView?.alpha = opacity
        badgeView?.isHidden = loading
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        hyRefreshDesignContext()
        layoutBadge()
        guard let indicator else { return }
        updateContentVisibility()
        indicator.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    public override func didMoveToSuperview() {
        super.didMoveToSuperview()
        hyRefreshDesignContext()
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        hyRefreshDesignContext()
        if window != nil { updateMotion() } else { stopBadgeMotion() }
    }
}
