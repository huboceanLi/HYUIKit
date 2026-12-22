import UIKit
@_exported import HYUIDesign
import HYUICore

/// 弹窗与贴底卡片共用的操作定义。闭包由展示页持有，访问宿主时建议弱引用。
@MainActor
public struct HYAction {
    /// 点击后的关闭时机和提交方式。
    public enum Behavior {
        /// 先关闭弹层，再执行回调，便于继续展示下一个界面。
        case dismiss(@MainActor () -> Void)
        /// nil 表示成功，非空文案由宿主本地化，原地显示后允许重试。
        case submit(@MainActor () async -> String?)
        /// 执行本地交互并保留当前卡片，不触发关闭回调。
        case keepOpen(@MainActor () -> Void)
    }
    let title: String
    let role: HYButtonRole
    let behavior: Behavior

    /// 创建一个操作。默认采用次要按钮样式，点击后直接关闭。
    public init(_ title: String, role: HYButtonRole = .secondary, behavior: Behavior = .dismiss({})) {
        self.title = title
        self.role = role
        self.behavior = behavior
    }
}

/// 单次居中弹窗的展示选项。底部操作列表沿用独立的关闭规则。
public struct HYAlertOptions {
    /// 标题上方的装饰图，按比例放入 48 pt 区域。语义信息请同时写入文案。
    public let image: UIImage?
    /// 提供时覆盖普通正文，保留调用方设置的文字属性。
    public let attributedMessage: NSAttributedString?
    /// 标题对齐方式。多行说明和勾选项可统一使用自然对齐。
    public let titleAlignment: NSTextAlignment
    /// 正文对齐方式。
    public let messageAlignment: NSTextAlignment
    /// 是否允许点击遮罩关闭，默认为关闭此功能。提交中始终忽略遮罩点击。
    public let dismissOnBackdrop: Bool

    /// 所有参数均为可选项，只影响本次展示。
    public init(image: UIImage? = nil, attributedMessage: NSAttributedString? = nil,
                titleAlignment: NSTextAlignment = .center, messageAlignment: NSTextAlignment = .center,
                dismissOnBackdrop: Bool = false) {
        self.titleAlignment = titleAlignment
        self.image = image
        self.attributedMessage = attributedMessage.map { NSAttributedString(attributedString: $0) }
        self.messageAlignment = messageAlignment
        self.dismissOnBackdrop = dismissOnBackdrop
    }
}

/// 按下即反馈。开始滚动后允许列表取消按钮点击，避免拖动误触。
private final class OverlayScrollView: UIScrollView {
    override func touchesShouldCancel(in view: UIView) -> Bool {
        if view is OverlayActionButton { return true }
        return super.touchesShouldCancel(in: view)
    }
}

/// 保留标题参与尺寸计算，避免长标题被圆环替换时改变按钮高度。
private final class OverlayActionButton: UIButton {
    private var ring: UIImageView?
    private var loading = false
    var accessibilityIdentifierForLoading = "HYAlert.loading"
    var indicatorColor: UIColor? { didSet { ring?.tintColor = indicatorColor } }

    override func layoutSubviews() {
        super.layoutSubviews()
        // UIKit 在更新配置或切换禁用状态时可能重新设置标题透明度。
        if loading { titleLabel?.alpha = 0 }
        ring?.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    func setLoading(_ active: Bool, indicator: HYOverlayHandle.SubmitIndicator, animated: Bool) {
        guard loading != active else { return }
        loading = active
        let icon = ring ?? UIImageView(image: indicator.image.withRenderingMode(.alwaysTemplate))
        if ring == nil {
            ring = icon
            icon.accessibilityIdentifier = accessibilityIdentifierForLoading
            icon.isAccessibilityElement = false
            icon.isUserInteractionEnabled = false
            icon.contentMode = .scaleAspectFit
            icon.bounds.size = CGSize(width: indicator.size, height: indicator.size)
            icon.center = CGPoint(x: bounds.midX, y: bounds.midY)
            icon.tintColor = indicatorColor
            icon.tintAdjustmentMode = .normal
            icon.alpha = 0
            addSubview(icon)
        }
        if active && animated {
            let rotation = CABasicAnimation(keyPath: "transform.rotation.z")
            rotation.toValue = 2 * Double.pi
            rotation.duration = 1
            rotation.isCumulative = true
            rotation.repeatCount = .greatestFiniteMagnitude
            rotation.isRemovedOnCompletion = false
            icon.layer.add(rotation, forKey: "HYAlert.rotation")
        }
        UIView.animate(withDuration: animated ? indicator.fadeDuration : 0, delay: 0,
                       options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.titleLabel?.alpha = active ? 0 : 1
            icon.alpha = active ? 1 : 0
        } completion: { _ in
            // 失败后立即重试时，上一轮淡出不得移除新动画。
            guard !active, !self.loading, self.ring === icon else { return }
            icon.layer.removeAnimation(forKey: "HYAlert.rotation")
            icon.removeFromSuperview()
            self.ring = nil
        }
    }
}

/// 由当前页面呈现，状态和异步任务只属于这一次展示。
@MainActor
public final class HYOverlayHandle: UIViewController {
    /// 居中弹窗的提交圆环。由上层提供图片、边长和标题切换时长。
    public typealias SubmitIndicator = (image: UIImage, size: CGFloat, fadeDuration: TimeInterval)
    private var submitIndicator: SubmitIndicator?

    /// 紧凑样式用于勾选弹窗和选择面板的顶栏。
    public static func loadingIndicator(compact: Bool) -> SubmitIndicator? {
        guard let image = HYDesign.buttonLoadingImage() else { return nil }
        return (image, compact ? 18 : 24, compact ? 0.45 : 0)
    }

    /// 操作列表将取消项固定在列表下方。选择面板将关闭和确认放到内容上方。
    public enum BottomLayout {
        case actions(dismissOnBackdrop: Bool)
        case picker
        case custom(style: HYSheetPanelStyle, dismissOnBackdrop: Bool)
    }
    private var bottomLayout = BottomLayout.actions(dismissOnBackdrop: true)
    private var isPicker: Bool {
        if case .picker = bottomLayout { return bottom }
        return false
    }
    private var isCustom: Bool {
        if case .custom = bottomLayout { return bottom }
        return false
    }
    private var panelStyle: HYSheetPanelStyle {
        if case .custom(let style, _) = bottomLayout { return style }
        return .selection
    }
    private var sheetConstraints: (width: NSLayoutConstraint, center: NSLayoutConstraint,
                                   bottom: NSLayoutConstraint, fit: NSLayoutConstraint, padding: NSLayoutConstraint)?
    private var pinnedControls: UIView?

    /// 关闭原因。`action` 的关联值为操作数组的下标，从 0 开始。
    /// `cancel` 为取消按钮，`backdrop` 为点击遮罩，`programmatic` 为主动关闭，`hostRemoved` 为展示提前终止。
    public enum Reason { case action(Int), cancel, backdrop, programmatic, hostRemoved }
    private var design: HYDesign
    private var presentation: HYDesignSnapshot?
    private weak var headingLabel: UILabel?
    private weak var bodyLabel: UILabel?
    private weak var headingIcon: UIImageView?
    private var errorKey: String?
    // 与错误标签共用当前译文。每次提交失败只播报一次，切换语言仅更新可见内容。
    var announceError: (String) -> Void = { message in
        UIAccessibility.post(notification: .announcement, argument: message)
    }
    private var alertWidth: NSLayoutConstraint?
    private var heightLimit: NSLayoutConstraint?
    private var actionHeights: [NSLayoutConstraint] = []
    private let bottom: Bool
    private let options: HYAlertOptions
    private var disabledActions = Set<Int>()
    private let heading: String?
    private let body: String?
    private let content: UIView?
    private let actions: [HYAction]
    private let layout: HYDesign.Layout?
    private var state = HYActionState()
    private var callback: ((Reason) -> Void)?
    private var task: Task<Void, Never>?
    private var contentInteractionBeforeSubmit: Bool?
    private let dim = UIControl()
    private let surface = UIVisualEffectView()
    // Sheet 的按钮与底板玻璃同级，避免在玻璃的 contentView 内再嵌套玻璃。
    private lazy var card: UIView = bottom ? UIView() : surface
    private var hasAppeared = false
    private var animates: Bool {
        design.animation.enabled && design.animation.duration > 0 && !UIAccessibility.isReduceMotionEnabled
    }
    private let list = UIStackView()
    private let actionsBox = UIStackView()
    private lazy var scroll: UIScrollView = bottom ? OverlayScrollView() : UIScrollView()
    private lazy var bodyScroll: UIScrollView = bottom ? OverlayScrollView() : UIScrollView()
    private let bodyStack = UIStackView()
    private var bodyFit: NSLayoutConstraint?
    private weak var area: HYContentArea?
    private var inset: CGFloat { isCustom ? 0 : (bottom ? 16 : 14) }
    private var buttons = [OverlayActionButton]()
    private lazy var errorLabel = design.label("", HYFont.f15.medium, color: .destructive)

    private init(design: HYDesign, bottom: Bool, title: String?, message: String?, content: UIView?,
                 layout: HYDesign.Layout?, options: HYAlertOptions, actions: [HYAction], onClose: ((Reason) -> Void)?) {
        self.design = design
        self.bottom = bottom
        self.options = bottom ? HYAlertOptions() : options
        self.heading = title
        self.body = message
        self.content = content
        self.layout = layout
        self.actions = actions
        self.callback = onClose
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        transitioningDelegate = self
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// 居中与贴底卡片共用的底层展示入口。`bottom` 决定位置，`layout` 决定操作区排列。
    /// - Returns: 成功发起展示后返回句柄，宿主或内容不符合展示条件时返回 `nil`。
    public static func presentCard(from host: UIViewController, design: HYDesign?, context: HYDesignContext? = nil, bottom: Bool,
                                        title: String?, message: String?, content: UIView?,
                                        layout: HYDesign.Layout?, options: HYAlertOptions = .init(), actions: [HYAction],
                                        submitIndicator: SubmitIndicator? = nil,
                                        bottomLayout: BottomLayout = .actions(dismissOnBackdrop: true),
                                        onClose: ((Reason) -> Void)?) -> HYOverlayHandle? {
        guard host.hyCanPresent, content?.superview == nil,
              !(content is UIWindow), content !== host.viewIfLoaded else { return nil }
        if case .custom = bottomLayout {
            guard bottom, content != nil, actions.isEmpty, title == nil, message == nil else { return nil }
        } else if actions.isEmpty { return nil }
        if bottom, case .picker = bottomLayout {
            guard actions.count == 2, actions[1].role == .cancel, content != nil else { return nil }
        }
        let context = context ?? (design == nil ? host.view.hyDesignSource() : nil)
        let card = HYOverlayHandle(design: context?.snapshot.design ?? design ?? .current,
                                   bottom: bottom, title: title, message: message,
                                   content: content, layout: layout, options: options, actions: actions, onClose: onClose)
        card.bottomLayout = bottomLayout
        card.submitIndicator = submitIndicator ?? (bottom && !card.isCustom ? loadingIndicator(compact: card.isPicker) : nil)
        // 模态卡片由 UIKit 挂到新的视图层级，显式延续来源页的配置。
        card.view.hyDesignContext = context ?? design.map { HYDesignContext(design: $0) }
        context?.bind(card, key: "HYOverlay") { handle, snapshot, _ in
            handle.applyPresentation(snapshot)
        }
        host.view.endEditing(true)
        // 卡片自行处理入场，避免系统交叉淡入改变玻璃祖先视图的透明度。
        host.present(card, animated: false)
        return card
    }

    /// 长正文优先独立滚动。操作区过高时整张卡片滚动。
    public override func viewDidLoad() {
        super.viewDidLoad()
        view.accessibilityViewIsModal = true
        view.backgroundColor = .clear
        surface.accessibilityIdentifier = bottom ? "HYSheet.surface" : "HYAlert.surface"
        dim.translatesAutoresizingMaskIntoConstraints = false
        dim.accessibilityIdentifier = "HYOverlay.backdrop"
        var canDismiss = options.dismissOnBackdrop
        if bottom {
            switch bottomLayout {
            case .actions(let allowed): canDismiss = allowed && actions.contains { $0.role == .cancel }
            case .picker: canDismiss = true
            case .custom(_, let allowed): canDismiss = allowed
            }
        }
        if canDismiss {
            dim.addAction(UIAction { [weak self] _ in
                guard let self, self.state.phase == .ready else { return }
                guard !self.bottom || self.isCustom || self.cancelIndex != nil else { return }
                self.close(.backdrop)
            }, for: .touchUpInside)
        }
        view.addSubview(dim)
        card.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(card)
        if bottom {
            surface.isUserInteractionEnabled = false
            surface.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(surface)
            NSLayoutConstraint.activate([
                surface.topAnchor.constraint(equalTo: card.topAnchor),
                surface.bottomAnchor.constraint(equalTo: card.bottomAnchor),
                surface.leadingAnchor.constraint(equalTo: card.leadingAnchor),
                surface.trailingAnchor.constraint(equalTo: card.trailingAnchor)
            ])
            card.clipsToBounds = true
            surface.clipsToBounds = true
        }
        applyMaterial()
        NotificationCenter.default.addObserver(self, selector: #selector(applyMaterial),
            name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)

        list.axis = .vertical
        list.spacing = 12
        list.translatesAutoresizingMaskIntoConstraints = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.delaysContentTouches = false
        let contentHost = bottom ? card : surface.contentView
        contentHost.addSubview(scroll)
        scroll.addSubview(list)
        let metrics = bottom ? design.components.sheet.actions : design.components.alert.actions
        actionsBox.axis = .vertical
        actionsBox.spacing = metrics.spacing
        for (i, action) in actions.enumerated() {
            let button = OverlayActionButton(frame: .zero)
            if bottom { button.accessibilityIdentifierForLoading = "HYSheet.loading" }
            styleButton(button, action: action)
            button.accessibilityIdentifier = "HYOverlay.action.\(i)"
            button.isEnabled = !disabledActions.contains(i)
            button.addAction(UIAction { [weak self] _ in self?.tap(i) }, for: .touchUpInside)
            let height = button.heightAnchor.constraint(greaterThanOrEqualToConstant: isPicker ? 44 : metrics.height)
            height.isActive = true
            actionHeights.append(height)
            buttons.append(button)
        }
        if bottom {
            addSheetContent()
        } else {
            addBody()
            list.addArrangedSubview(actionsBox)
            buttons.forEach { actionsBox.addArrangedSubview($0) }
        }

        // 遮罩保留全屏，只有交互卡片避开活动折痕、相机和键盘。
        let area = HYContentArea(in: view, preferBottom: bottom)
        self.area = area
        let fit = scroll.heightAnchor.constraint(equalTo: list.heightAnchor, constant: 2 * inset)
        fit.priority = UILayoutPriority(749)
        let edges = scroll.contentLayoutGuide
        let padding = list.bottomAnchor.constraint(equalTo: edges.bottomAnchor, constant: -inset)
        let center = card.centerXAnchor.constraint(equalTo: area.centerXAnchor)
        if bottom {
            let width = card.widthAnchor.constraint(equalTo: area.widthAnchor, constant: -20)
            let edge = card.bottomAnchor.constraint(equalTo: area.bottomAnchor, constant: -8)
            sheetConstraints = (width, center, edge, fit, padding)
            NSLayoutConstraint.activate([width, edge])
        } else {
            let width = card.widthAnchor.constraint(equalToConstant: design.components.alert.maxWidth)
            width.priority = .defaultHigh
            alertWidth = width
            NSLayoutConstraint.activate([
                width, card.widthAnchor.constraint(lessThanOrEqualTo: area.widthAnchor, constant: -40),
                card.centerYAnchor.constraint(equalTo: area.centerYAnchor)
            ])
        }
        let limit = card.heightAnchor.constraint(lessThanOrEqualTo: area.heightAnchor,
                                                 multiplier: bottom ? 0.92 : design.components.alert.maxHeightRatio)
        heightLimit = limit
        NSLayoutConstraint.activate([
            dim.topAnchor.constraint(equalTo: view.topAnchor), dim.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            dim.leadingAnchor.constraint(equalTo: view.leadingAnchor), dim.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            center, fit, padding,
            limit,
            scroll.topAnchor.constraint(equalTo: contentHost.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: contentHost.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor),
            list.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -2 * inset),
            list.leadingAnchor.constraint(equalTo: edges.leadingAnchor, constant: inset),
            list.trailingAnchor.constraint(equalTo: edges.trailingAnchor, constant: -inset),
            list.topAnchor.constraint(equalTo: edges.topAnchor, constant: inset)
        ])
        let escape = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(cancel))
        addKeyCommand(escape)
    }

    private func styleButton(_ button: OverlayActionButton, action: HYAction) {
        let role = action.role
        let primary = role == .primary
        let accent = design.color(.init(rawValue: design.components.button.backgroundColor))
        let foreground = design.color(primary ? .onPrimary : (role == .destructive ? .destructive : .textPrimary))
        let iconOnly = isPicker && role == .cancel
        let title = presentation?.text(action.title) ?? action.title
        button.accessibilityLabel = title
        let base = design.buttonStyle(title, role: role)
        let busy = button.configuration?.showsActivityIndicator ?? false
        button.indicatorColor = foreground
        button.configurationUpdateHandler = nil
        var config = base
        var usesGlass = false
        #if compiler(>=6.2)
        if #available(iOS 26, *), bottom, surface.effect is UIGlassEffect {
            // 让系统提供独立玻璃轮廓、高光和按压响应，避免 filled 的背景转换器盖住材质。
            usesGlass = true
            config = primary ? .prominentGlass() : .glass()
            config.baseForegroundColor = foreground
            if primary {
                // 原生强调玻璃使用亮色标题。深色模式中的品牌色通常用于文字，作底色时选用更深的品牌色板。
                let palette = UITraitCollection(userInterfaceStyle: .light)
                config.baseBackgroundColor = accent.resolvedColor(with: palette)
                config.baseForegroundColor = foreground.resolvedColor(with: palette)
                button.indicatorColor = config.baseForegroundColor
            }
            config.titleTextAttributesTransformer = base.titleTextAttributesTransformer
            config.titleAlignment = base.titleAlignment
            config.titleLineBreakMode = base.titleLineBreakMode
        }
        #endif
        config.title = iconOnly ? nil : title
        config.image = iconOnly ? UIImage(systemName: "xmark") : nil
        config.cornerStyle = .capsule
        config.contentInsets = iconOnly ? .zero : .init(top: 10, leading: 16, bottom: 10, trailing: 16)
        config.showsActivityIndicator = busy
        button.configuration = config
        if usesGlass { return }

        // 居中 Alert 和非玻璃 Sheet 继续使用填色胶囊。
        let fill = UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 31 / 255) : UIColor(white: 18 / 255, alpha: 26 / 255)
        }
        let pressed = UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 46 / 255) : UIColor(white: 18 / 255, alpha: 38 / 255)
        }
        button.configurationUpdateHandler = { button in
            guard var style = button.configuration else { return }
            style.background.strokeWidth = 0
            let color = primary ? accent : (button.isHighlighted ? pressed : fill)
            let opacity: CGFloat = button.isEnabled || style.showsActivityIndicator ? 1 : (primary ? 0.7 : 0.5)
            style.baseForegroundColor = foreground.withAlphaComponent(opacity)
            style.baseBackgroundColor = color
            let highlighted = button.isHighlighted
            style.background.backgroundColorTransformer = UIConfigurationColorTransformer { _ in
                primary && highlighted ? color.withAlphaComponent(0.65) : color
            }
            button.configuration = style
        }
        button.setNeedsUpdateConfiguration()
    }

    // 按原始下标保存按钮。改变显示位置不影响 setActionEnabled、提交或关闭回调。
    private func addSheetContent() {
        if isCustom, let content {
            list.addArrangedSubview(content)
            return
        }
        if isPicker {
            let close = buttons[1]
            close.widthAnchor.constraint(equalToConstant: 44).isActive = true
            let bar = UIStackView(arrangedSubviews: [close, UIView(), buttons[0]])
            bar.alignment = .center
            bar.spacing = 8
            bar.accessibilityIdentifier = "HYSheet.toolbar"
            buttons[0].widthAnchor.constraint(greaterThanOrEqualToConstant: 60).isActive = true
            list.addArrangedSubview(bar)
            pinnedControls = bar
            addBody()
            return
        }
        let cancel = actions.firstIndex { $0.role == .cancel }
        for (index, button) in buttons.enumerated() where index != cancel {
            actionsBox.addArrangedSubview(button)
        }
        // 只剩取消且没有说明时，无需另建滚动区。
        if let cancel, buttons.count > 1 || heading != nil || body != nil || content != nil {
            pinnedControls = buttons[cancel]
        }
        addBody()
        if !actionsBox.arrangedSubviews.isEmpty {
            let stack = pinnedControls == nil ? list : bodyStack
            stack.addArrangedSubview(actionsBox)
        }
        if let cancel { list.addArrangedSubview(buttons[cancel]) }
        list.spacing = actionsBox.spacing
    }

    private func addBody() {
        let hasBody = heading != nil || body != nil || options.image != nil ||
            options.attributedMessage != nil || content != nil
        let stack = (bottom ? pinnedControls != nil : hasBody) ? bodyStack : list
        if stack === bodyStack {
            list.spacing = bottom ? 12 : 24
            bodyStack.axis = .vertical
            bodyStack.spacing = 12
            bodyStack.translatesAutoresizingMaskIntoConstraints = false
            bodyScroll.contentInsetAdjustmentBehavior = .never
            bodyScroll.delaysContentTouches = false
            bodyScroll.accessibilityIdentifier = bottom ? "HYSheet.body" : "HYAlert.body"
            list.addArrangedSubview(bodyScroll)
            bodyScroll.addSubview(bodyStack)
            let edges = bodyScroll.contentLayoutGuide
            let hasHeader = heading != nil || body != nil || options.attributedMessage != nil
            let margin: CGFloat = hasHeader && !bottom ? 16 : 0
            let top: CGFloat = hasHeader && !bottom ? 14 : 0
            let fit = bodyScroll.heightAnchor.constraint(equalTo: bodyStack.heightAnchor, constant: top)
            fit.priority = UILayoutPriority(748)
            bodyFit = fit
            NSLayoutConstraint.activate([
                bodyStack.topAnchor.constraint(equalTo: edges.topAnchor, constant: top),
                bodyStack.bottomAnchor.constraint(equalTo: edges.bottomAnchor),
                bodyStack.leadingAnchor.constraint(equalTo: edges.leadingAnchor, constant: margin),
                bodyStack.trailingAnchor.constraint(equalTo: edges.trailingAnchor, constant: -margin),
                bodyStack.widthAnchor.constraint(equalTo: bodyScroll.frameLayoutGuide.widthAnchor, constant: -2 * margin),
                bodyScroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 0), fit
            ])
        }
        if let image = options.image {
            let icon = UIImageView(image: image)
            icon.contentMode = .scaleAspectFit
            headingIcon = icon
            icon.tintColor = design.color(.primary)
            icon.isAccessibilityElement = false
            icon.heightAnchor.constraint(equalToConstant: 48).isActive = true
            icon.widthAnchor.constraint(equalToConstant: 48).isActive = true
            let row = UIStackView(arrangedSubviews: [icon])
            row.axis = .vertical
            row.alignment = .center
            stack.addArrangedSubview(row)
        }
        if let heading {
            let label = design.label(heading, bottom ? HYFont.f17.bold : HYFont.size(19).semibold)
            headingLabel = label
            label.accessibilityTraits.insert(.header)
            label.textAlignment = options.titleAlignment
            stack.addArrangedSubview(label)
        }
        if body != nil || options.attributedMessage != nil {
            let label = design.label(body ?? "", bottom ? HYFont.f15.regular : HYFont.f17.regular,
                                     color: bottom ? .textSecondary : .textPrimary)
            bodyLabel = label
            label.textAlignment = options.messageAlignment
            if let attributed = options.attributedMessage { label.attributedText = attributed }
            stack.addArrangedSubview(label)
        }
        if let content { stack.addArrangedSubview(content) }
        errorLabel.isHidden = true
        errorLabel.textAlignment = .center
        stack.addArrangedSubview(errorLabel)
    }

    private func applyPresentation(_ snapshot: HYDesignSnapshot) {
        design = snapshot.design
        presentation = snapshot
        loadViewIfNeeded()
        snapshot.apply(to: view)
        headingLabel?.text = heading.map { snapshot.text($0) }
        headingLabel?.font = design.font(bottom ? HYFont.f17.bold : HYFont.size(19).semibold)
        headingLabel?.textColor = design.color(.textPrimary)
        headingLabel?.adjustsFontForContentSizeCategory = design.fonts.dynamicType
        headingIcon?.tintColor = design.color(.primary)
        if options.attributedMessage == nil {
            bodyLabel?.text = body.map { snapshot.text($0) }
            bodyLabel?.font = design.font(bottom ? HYFont.f15.regular : HYFont.f17.regular)
            bodyLabel?.textColor = design.color(bottom ? .textSecondary : .textPrimary)
            bodyLabel?.adjustsFontForContentSizeCategory = design.fonts.dynamicType
        }
        errorLabel.text = errorKey.map { snapshot.text($0) }
        errorLabel.font = design.font(HYFont.f15.medium)
        errorLabel.textColor = design.color(.destructive)
        alertWidth?.constant = design.components.alert.maxWidth
        if !bottom, let area, heightLimit?.multiplier != design.components.alert.maxHeightRatio {
            heightLimit?.isActive = false
            heightLimit = card.heightAnchor.constraint(lessThanOrEqualTo: area.heightAnchor,
                                                        multiplier: design.components.alert.maxHeightRatio)
            heightLimit?.isActive = true
        }
        let metrics = bottom ? design.components.sheet.actions : design.components.alert.actions
        actionsBox.spacing = metrics.spacing
        for height in actionHeights { height.constant = isPicker ? 44 : metrics.height }
        applyMaterial()
        view.setNeedsLayout()
    }

    // 贴底面板由布局阶段统一设置底板与内容的四角。
    @objc private func applyMaterial() {
        // 降低透明度可在展示期间切换，保持原按钮、禁用状态和正在执行的操作。
        defer {
            for (button, action) in zip(buttons, actions) { styleButton(button, action: action) }
        }
        let solid = UIAccessibility.isReduceTransparencyEnabled || design.theme.material == .solid
        let radius = design.components.alert.cornerRadius
        surface.backgroundColor = solid ? design.color(.background) : .clear
        dim.backgroundColor = UIColor.black.withAlphaComponent(0.5)
        #if compiler(>=6.2)
        if #available(iOS 26, *), !solid, design.theme.material != .blur {
            let glass = UIGlassEffect(style: .regular)
            if !bottom {
                glass.isInteractive = true
                surface.clipsToBounds = false
                surface.cornerConfiguration = .capsule(maximumRadius: radius)
                dim.backgroundColor = UIColor.black.withAlphaComponent(0.35)
            }
            surface.effect = glass
            return
        }
        if #available(iOS 26, *), !bottom {
            surface.cornerConfiguration = .corners(radius: .fixed(radius))
        }
        #endif
        if !bottom {
            surface.layer.cornerRadius = radius
            surface.layer.cornerCurve = .continuous
        }
        surface.clipsToBounds = true
        surface.effect = solid ? nil : UIBlurEffect(style: .systemMaterial)
    }

    private var sheetGeometry: SheetGeometry?

    public override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        guard let constraints = sheetConstraints else { return }
        let room = HYViewport.resolve(in: view, preferBottom: true).frame
        guard !room.isEmpty else { return }
        let scene = view.window?.windowScene
        let geometry = SheetGeometry(bounds: view.bounds, safe: view.safeAreaLayoutGuide.layoutFrame,
                                     room: room, screen: scene?.screen.bounds.size ?? view.bounds.size,
                                     scale: traitCollection.displayScale, idiom: traitCollection.userInterfaceIdiom,
                                     style: panelStyle, topRadius: design.components.sheet.panelCornerRadius,
                                     statusBarHeight: scene?.statusBarManager?.statusBarFrame.height ?? 0)
        sheetGeometry = geometry
        let extra = geometry.bottomInset
        let changes = [(constraints.width, geometry.width - room.width), (constraints.center, geometry.centerOffset),
                       (constraints.bottom, extra - 8), (constraints.fit, 2 * inset + extra),
                       (constraints.padding, -inset - extra)]
        for (constraint, value) in changes where constraint.constant != value {
            constraint.constant = value
        }
    }

    /// 每次布局重新检查文字宽度，折叠、旋转或改变字号后允许恢复到横排。
    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // 外层高度拟合优先级为 749。正文区域不足 88 pt 时由整卡滚动。
        if let bodyFit, let area {
            let available = area.bounds.height * (bottom ? 0.92 : design.components.alert.maxHeightRatio)
            let fixedHeight = (pinnedControls ?? actionsBox).bounds.height
            let remaining = available - 2 * inset - (sheetGeometry?.bottomInset ?? 0) - list.spacing - fixedHeight
            let priority = UILayoutPriority(remaining < 88 ? 751 : 748)
            if bodyFit.priority != priority { bodyFit.priority = priority }
        }
        if bottom {
            sheetGeometry?.applyCorners(to: card, surface: surface)
            // 内容完整可见时给玻璃边缘、按压伸缩及阴影留出空间。长列表仍裁剪在固定按钮之前。
            if bodyFit != nil { bodyScroll.clipsToBounds = bodyScroll.contentSize.height > bodyScroll.bounds.height + 0.5 }
            return
        }
        // 不依赖设备类型。两段文字都能放下时才使用等宽横排。
        let room = (list.bounds.width - actionsBox.spacing) / 2 - 32
        let font = design.font(HYFont.f17.semibold)
        let horizontal = (layout ?? design.components.alert.buttonLayout) != .vertical && actions.count == 2 &&
            !traitCollection.preferredContentSizeCategory.isAccessibilityCategory &&
            actions.allSatisfy { ((presentation?.text($0.title) ?? $0.title) as NSString).size(withAttributes: [.font: font]).width <= room }
        let axis: NSLayoutConstraint.Axis = horizontal ? .horizontal : .vertical
        if actionsBox.axis != axis {
            actionsBox.axis = axis
            actionsBox.distribution = horizontal ? .fillEqually : .fill
        }
    }

    /// 只在首次入场时播放。玻璃及其祖先的 alpha 保持为 1。
    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard !hasAppeared, animates else { return }
        dim.alpha = 0
        if bottom {
            // 入场前窗口尺寸可能尚未确定，先将整个面板放到可见区外。
            card.transform = CGAffineTransform(translationX: 0, y: view.bounds.height)
        } else {
            card.transform = CGAffineTransform(scaleX: 1.08, y: 1.08)
        }
    }

    // 从卡片实际顶边移至窗口下缘，包含键盘、安全区和折痕造成的额外距离。
    private var sheetExitTransform: CGAffineTransform {
        let top = card.center.y - card.bounds.height / 2
        return CGAffineTransform(translationX: 0, y: max(0, view.bounds.maxY - top))
    }

    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !hasAppeared else { return }
        hasAppeared = true
        if bottom, animates {
            view.layoutIfNeeded()
            card.transform = sheetExitTransform
        }
        UIView.animate(withDuration: animates ? design.animation.duration : 0, delay: 0,
                       options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]) {
            self.dim.alpha = 1
            self.card.transform = .identity
        }
    }

    private var cancelIndex: Int? {
        actions.indices.first { actions[$0].role == .cancel && !disabledActions.contains($0) }
    }

    @objc private func cancel() {
        _ = accessibilityPerformEscape()
    }

    /// 辅助功能退出手势与键盘 Escape 共用取消逻辑。
    public override func accessibilityPerformEscape() -> Bool {
        guard state.phase == .ready else { return false }
        if case .custom(_, let allowed) = bottomLayout {
            guard allowed else { return false }
            close(.cancel)
            return true
        }
        guard let cancelIndex else { return false }
        tap(cancelIndex)
        return true
    }

    /// 按操作数组的原始下标启用或禁用按钮。提交期间仅记录偏好，失败后再恢复。
    /// 越界或弹窗已关闭时不执行。
    public func setActionEnabled(_ enabled: Bool, at index: Int) {
        guard actions.indices.contains(index), state.phase == .ready || state.phase == .busy else { return }
        if enabled { disabledActions.remove(index) } else { disabledActions.insert(index) }
        if state.phase == .ready, buttons.indices.contains(index) { buttons[index].isEnabled = enabled }
    }

    private func setLoading(_ active: Bool, on button: OverlayActionButton) {
        if let submitIndicator {
            button.setLoading(active, indicator: submitIndicator, animated: animates)
        } else {
            // 资源缺失时使用系统指示器。
            button.configuration?.showsActivityIndicator = active
        }
    }

    // 提交状态切换先于异步任务，防止同一轮点击触发多次业务请求。
    private func tap(_ i: Int) {
        guard state.phase == .ready, !disabledActions.contains(i) else { return }
        let action = actions[i]
        switch action.behavior {
        case .keepOpen(let handler): handler()
        case .dismiss(let handler):
            close(action.role == .cancel ? .cancel : .action(i), after: handler)
        case .submit(let submit):
            guard state.begin() else { return }
            errorLabel.isHidden = true
            if bottom { content?.endEditing(true) }
            contentInteractionBeforeSubmit = content?.isUserInteractionEnabled
            content?.isUserInteractionEnabled = false
            buttons.forEach { $0.isEnabled = false }
            setLoading(true, on: buttons[i])
            task = Task { [weak self] in
                guard !Task.isCancelled else { return }
                let error = await submit()
                // 异步操作可能忽略取消信号。结果返回后再次核对状态，防止已关闭的弹层恢复交互。
                guard !Task.isCancelled, let self, self.state.phase == .busy else { return }
                if let error {
                    self.state.retry()
                    self.restoreContentInteraction()
                    self.setLoading(false, on: self.buttons[i])
                    for (index, button) in self.buttons.enumerated() {
                        button.isEnabled = !self.disabledActions.contains(index)
                    }
                    self.errorKey = error
                    self.errorLabel.text = self.presentation?.text(error) ?? error
                    self.errorLabel.isHidden = false
                    self.view.layoutIfNeeded()
                    if self.bodyFit != nil {
                        let frame = self.errorLabel.convert(self.errorLabel.bounds, to: self.bodyScroll)
                        self.bodyScroll.scrollRectToVisible(frame, animated: true)
                    }
                    if self.scroll.contentSize.height > self.scroll.bounds.height {
                        self.scroll.scrollRectToVisible(self.errorLabel.convert(self.errorLabel.bounds, to: self.scroll), animated: true)
                    }
                    if let message = self.errorLabel.text { self.announceError(message) }
                } else { self.close(.action(i)) }
            }
        }
    }

    /// 主动关闭并取消尚未结束的提交任务。仅首次有效关闭会执行完成回调。
    /// 关闭动画完成后先通知 `onClose`，再执行 `completion`。
    public func close(completion: (() -> Void)? = nil) { close(.programmatic, after: completion) }

    private func close(_ reason: Reason, after: (() -> Void)? = nil) {
        guard state.close() else { return }
        task?.cancel()
        dismiss(animated: animates) {
            self.finish(reason)
            after?()
        }
    }

    private func restoreContentInteraction() {
        if let contentInteractionBeforeSubmit {
            content?.isUserInteractionEnabled = contentInteractionBeforeSubmit
            self.contentInteractionBeforeSubmit = nil
        }
    }

    private func finish(_ reason: Reason) {
        guard state.finish() else { return }
        HYDesignContext.unbind(self, key: "HYOverlay")
        if let submitIndicator {
            for button in buttons {
                button.setLoading(false, indicator: submitIndicator, animated: false)
            }
        }
        restoreContentInteraction()
        if let content, content.superview === bodyStack || content.superview === list {
            content.removeFromSuperview()
        }
        let completion = callback
        // 先断开回调引用，再通知宿主，避免宿主回调重入时重复通知。
        callback = nil
        completion?(reason)
    }

    /// 宿主提前退出时取消任务并收尾，正常关闭则由动画完成回调收尾。
    public override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if (isBeingDismissed || presentingViewController == nil), state.close() {
            task?.cancel()
            finish(.hostRemoved)
        }
    }
}

// 在系统关闭转场内淡出合成后的窗口快照，避免直接渐隐玻璃层导致折射提前消失。
// 只使用当前弹窗所属窗口的临时视图，转场结束即移除。
extension HYOverlayHandle: UIViewControllerTransitioningDelegate, UIViewControllerAnimatedTransitioning {
    public func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        animates ? self : nil
    }

    public func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        bottom ? design.animation.duration : 0.24
    }

    public func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
        if bottom {
            // 材质与内容一起移出，只有同级遮罩改变透明度。
            UIView.animate(withDuration: transitionDuration(using: transitionContext), delay: 0,
                           options: [.curveEaseInOut, .beginFromCurrentState]) {
                self.card.transform = self.sheetExitTransform
                self.dim.alpha = 0
            } completion: { _ in
                if transitionContext.transitionWasCancelled {
                    self.card.transform = .identity
                    self.dim.alpha = 1
                }
                transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
            }
            return
        }
        guard let window = viewIfLoaded?.window, let snapshot = window.snapshotView(afterScreenUpdates: false) else {
            transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
            return
        }
        let container = transitionContext.containerView
        snapshot.frame = container.convert(window.bounds, from: window)
        snapshot.isUserInteractionEnabled = false
        snapshot.accessibilityElementsHidden = true
        container.addSubview(snapshot)
        surface.isHidden = true
        dim.isHidden = true
        UIView.animate(withDuration: transitionDuration(using: transitionContext), delay: 0, options: [.curveEaseInOut]) {
            snapshot.alpha = 0
        } completion: { _ in
            snapshot.removeFromSuperview()
            let cancelled = transitionContext.transitionWasCancelled
            if cancelled {
                self.surface.isHidden = false
                self.dim.isHidden = false
            }
            transitionContext.completeTransition(!cancelled)
        }
    }
}

public extension UIViewController {
    /// 当前控制器已在窗口中，且没有占用展示位置的页面或尚未结束的转场。
    var hyCanPresent: Bool {
        viewIfLoaded?.window != nil && presentedViewController == nil &&
        !isBeingDismissed && !isBeingPresented && transitionCoordinator == nil
    }
}
