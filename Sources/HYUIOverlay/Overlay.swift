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

/// 保留标题参与尺寸计算，避免长标题被圆环替换时改变按钮高度。
private final class AlertActionButton: UIButton {
    private var ring: UIImageView?
    private var loading = false
    var indicatorColor: UIColor?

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
            icon.accessibilityIdentifier = "HYAlert.loading"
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
    /// 关闭原因。`action` 的关联值为操作数组的下标，从 0 开始。
    /// `cancel` 为取消按钮，`backdrop` 为点击遮罩，`programmatic` 为主动关闭，`hostRemoved` 为展示提前终止。
    public enum Reason { case action(Int), cancel, backdrop, programmatic, hostRemoved }
    private let design: HYDesign
    private let bottom: Bool
    private let options: HYAlertOptions
    private var disabledActions = Set<Int>()
    private let heading: String?
    private let body: String?
    private let content: UIView?
    private let actions: [HYAction]
    private let layout: HYDesign.Layout
    private var state = HYActionState()
    private var callback: ((Reason) -> Void)?
    private var task: Task<Void, Never>?
    private var contentInteractionBeforeSubmit: Bool?
    private let dim = UIControl()
    private let surface = UIVisualEffectView()
    private var hasAppeared = false
    private var animates: Bool {
        design.animation.enabled && design.animation.duration > 0 && !UIAccessibility.isReduceMotionEnabled
    }
    private let list = UIStackView()
    private let actionsBox = UIStackView()
    private let scroll = UIScrollView()
    private let bodyScroll = UIScrollView()
    private let bodyStack = UIStackView()
    private var bodyFit: NSLayoutConstraint?
    private weak var area: HYContentArea?
    private var inset: CGFloat { bottom ? 16 : 14 }
    private var buttons = [UIButton]()
    private lazy var errorLabel = design.label("", HYFont.f15.medium, color: .destructive)

    private init(design: HYDesign, bottom: Bool, title: String?, message: String?, content: UIView?,
                 layout: HYDesign.Layout?, options: HYAlertOptions, actions: [HYAction], onClose: ((Reason) -> Void)?) {
        self.design = design
        self.bottom = bottom
        self.options = bottom ? HYAlertOptions() : options
        self.heading = title
        self.body = message
        self.content = content
        self.layout = layout ?? design.components.alert.buttonLayout
        self.actions = actions
        self.callback = onClose
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        if bottom {
            modalTransitionStyle = .crossDissolve
        } else {
            transitioningDelegate = self
        }
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// 居中与贴底卡片共用的底层展示入口。`bottom` 决定位置，`layout` 决定操作区排列。
    /// - Returns: 成功发起展示后返回句柄，缺少可用宿主或操作项时返回 `nil`。
    public static func presentCard(from host: UIViewController, design: HYDesign, bottom: Bool,
                                        title: String?, message: String?, content: UIView?,
                                        layout: HYDesign.Layout?, options: HYAlertOptions = .init(), actions: [HYAction],
                                        submitIndicator: SubmitIndicator? = nil, onClose: ((Reason) -> Void)?) -> HYOverlayHandle? {
        guard host.hyCanPresent, !actions.isEmpty, content?.superview == nil,
              !(content is UIWindow), content !== host.viewIfLoaded else { return nil }
        let card = HYOverlayHandle(design: design, bottom: bottom, title: title, message: message,
                                   content: content, layout: layout, options: options, actions: actions, onClose: onClose)
        if !bottom { card.submitIndicator = submitIndicator }
        host.view.endEditing(true)
        // 居中弹窗自行处理入场，避免系统交叉淡入改变玻璃祖先视图的透明度。
        host.present(card, animated: bottom)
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
        let canDismiss = bottom ? actions.contains(where: { $0.role == .cancel }) : options.dismissOnBackdrop
        if canDismiss {
            dim.addAction(UIAction { [weak self] _ in
                guard let self, self.state.phase == .ready else { return }
                self.close(.backdrop)
            }, for: .touchUpInside)
        }
        view.addSubview(dim)
        surface.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(surface)
        applyMaterial()
        NotificationCenter.default.addObserver(self, selector: #selector(applyMaterial),
            name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)

        list.axis = .vertical
        list.spacing = 12
        list.translatesAutoresizingMaskIntoConstraints = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.delaysContentTouches = bottom
        surface.contentView.addSubview(scroll)
        scroll.addSubview(list)
        addBody()
        list.addArrangedSubview(actionsBox)
        actionsBox.axis = .vertical
        actionsBox.spacing = design.components.alert.actions.spacing
        for (i, action) in actions.enumerated() {
            let style = design.buttonStyle(action.title, role: action.role)
            let button: UIButton
            if bottom {
                button = UIButton(configuration: style)
            } else {
                let item = AlertActionButton(frame: .zero)
                item.configuration = style
                item.accessibilityLabel = action.title
                styleAlertButton(item, role: action.role)
                button = item
            }
            button.accessibilityIdentifier = "HYOverlay.action.\(i)"
            button.isEnabled = !disabledActions.contains(i)
            button.addAction(UIAction { [weak self] _ in self?.tap(i) }, for: .touchUpInside)
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: design.components.alert.actions.height).isActive = true
            buttons.append(button)
            actionsBox.addArrangedSubview(button)
        }

        // 遮罩保留全屏，只有交互卡片避开活动折痕、相机和键盘。
        let area = HYContentArea(in: view, preferBottom: bottom)
        self.area = area
        let maxWidth = bottom ? design.components.sheet.maxWidth : design.components.alert.maxWidth
        let width = surface.widthAnchor.constraint(equalToConstant: maxWidth)
        width.priority = .defaultHigh
        // 内容短时收紧卡片。高度不足时让此约束让步，由滚动区域承载剩余内容。
        let fit = scroll.heightAnchor.constraint(equalTo: list.heightAnchor, constant: 2 * inset)
        fit.priority = UILayoutPriority(749)
        let edges = scroll.contentLayoutGuide
        NSLayoutConstraint.activate([
            dim.topAnchor.constraint(equalTo: view.topAnchor), dim.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            dim.leadingAnchor.constraint(equalTo: view.leadingAnchor), dim.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            surface.centerXAnchor.constraint(equalTo: area.centerXAnchor),
            surface.widthAnchor.constraint(lessThanOrEqualTo: area.widthAnchor, constant: bottom ? -20 : -40),
            width, fit,
            surface.heightAnchor.constraint(lessThanOrEqualTo: area.heightAnchor,
                multiplier: bottom ? 0.92 : design.components.alert.maxHeightRatio),
            bottom ? surface.bottomAnchor.constraint(equalTo: area.bottomAnchor, constant: -8)
                   : surface.centerYAnchor.constraint(equalTo: area.centerYAnchor),
            scroll.topAnchor.constraint(equalTo: surface.contentView.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: surface.contentView.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: surface.contentView.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: surface.contentView.trailingAnchor),
            list.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -2 * inset),
            list.leadingAnchor.constraint(equalTo: edges.leadingAnchor, constant: inset),
            list.trailingAnchor.constraint(equalTo: edges.trailingAnchor, constant: -inset),
            list.topAnchor.constraint(equalTo: edges.topAnchor, constant: inset),
            list.bottomAnchor.constraint(equalTo: edges.bottomAnchor, constant: -inset)
        ])
        let escape = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(cancel))
        addKeyCommand(escape)
    }

    // 同一张玻璃卡片内使用无描边胶囊，避免在操作区叠加独立玻璃。
    private func styleAlertButton(_ button: AlertActionButton, role: HYButtonRole) {
        let primary = role == .primary
        let accent = design.color(.init(rawValue: design.components.button.backgroundColor))
        let foreground = design.color(primary ? .onPrimary : (role == .destructive ? .destructive : .textPrimary))
        button.indicatorColor = foreground
        let fill = UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 31 / 255) : UIColor(white: 18 / 255, alpha: 26 / 255)
        }
        let pressed = UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 46 / 255) : UIColor(white: 18 / 255, alpha: 38 / 255)
        }
        button.configurationUpdateHandler = { button in
            guard var style = button.configuration else { return }
            style.cornerStyle = .capsule
            style.contentInsets = .init(top: 10, leading: 16, bottom: 10, trailing: 16)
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

    private func addBody() {
        let hasBody = heading != nil || body != nil || options.image != nil ||
            options.attributedMessage != nil || content != nil
        let stack = bottom || !hasBody ? list : bodyStack
        if stack === bodyStack {
            list.spacing = 24
            bodyStack.axis = .vertical
            bodyStack.spacing = 12
            bodyStack.translatesAutoresizingMaskIntoConstraints = false
            bodyScroll.contentInsetAdjustmentBehavior = .never
            bodyScroll.delaysContentTouches = false
            bodyScroll.accessibilityIdentifier = "HYAlert.body"
            list.addArrangedSubview(bodyScroll)
            bodyScroll.addSubview(bodyStack)
            let edges = bodyScroll.contentLayoutGuide
            let hasHeader = heading != nil || body != nil || options.attributedMessage != nil
            let margin: CGFloat = hasHeader ? 16 : 0
            let top: CGFloat = hasHeader ? 14 : 0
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
            label.accessibilityTraits.insert(.header)
            label.textAlignment = options.titleAlignment
            stack.addArrangedSubview(label)
        }
        if body != nil || options.attributedMessage != nil {
            let label = design.label(body ?? "", bottom ? HYFont.f15.regular : HYFont.f17.regular,
                                     color: bottom ? .textSecondary : .textPrimary)
            label.textAlignment = options.messageAlignment
            if let attributed = options.attributedMessage { label.attributedText = attributed }
            stack.addArrangedSubview(label)
        }
        if let content { stack.addArrangedSubview(content) }
        errorLabel.isHidden = true
        errorLabel.textAlignment = .center
        stack.addArrangedSubview(errorLabel)
    }

    // 玻璃由同一块卡片承载。内容、错误文案和按钮均在 contentView 内。
    @objc private func applyMaterial() {
        let solid = UIAccessibility.isReduceTransparencyEnabled || design.theme.material == .solid
        let radius = bottom ? design.components.sheet.cornerRadius : design.components.alert.cornerRadius
        surface.backgroundColor = solid ? design.color(.background) : .clear
        dim.backgroundColor = UIColor.black.withAlphaComponent(bottom ? 0.38 : 0.5)
        #if compiler(>=6.2)
        if #available(iOS 26, *), !solid, design.theme.material != .blur {
            let glass = UIGlassEffect(style: .regular)
            if bottom {
                surface.layer.cornerRadius = radius
                surface.layer.cornerCurve = .continuous
                surface.clipsToBounds = true
            } else {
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
        surface.layer.cornerRadius = radius
        surface.layer.cornerCurve = .continuous
        surface.clipsToBounds = true
        surface.effect = solid ? nil : UIBlurEffect(style: bottom ? .systemThickMaterial : .systemMaterial)
    }

    /// 每次布局重新检查文字宽度，折叠、旋转或改变字号后允许恢复到横排。
    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // 外层高度拟合优先级为 749。正文区域不足 88 pt 时由整卡滚动。
        if let bodyFit, let area {
            let available = area.bounds.height * design.components.alert.maxHeightRatio
            let remaining = available - 2 * inset - list.spacing - actionsBox.bounds.height
            let priority = UILayoutPriority(remaining < 88 ? 751 : 748)
            if bodyFit.priority != priority { bodyFit.priority = priority }
        }
        // 不依赖设备类型。两段文字都能放下时才使用等宽横排。
        let room = (list.bounds.width - actionsBox.spacing) / 2 - (bottom ? 28 : 32)
        let font = design.font(HYFont.f17.semibold)
        let horizontal = layout != .vertical && actions.count == 2 &&
            !traitCollection.preferredContentSizeCategory.isAccessibilityCategory &&
            actions.allSatisfy { ($0.title as NSString).size(withAttributes: [.font: font]).width <= room }
        let axis: NSLayoutConstraint.Axis = horizontal ? .horizontal : .vertical
        if actionsBox.axis != axis {
            actionsBox.axis = axis
            actionsBox.distribution = horizontal ? .fillEqually : .fill
        }
    }

    /// 只在首次入场时播放。玻璃及其祖先的 alpha 保持为 1。
    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard animates else { return }
        if bottom {
            surface.transform = CGAffineTransform(translationX: 0, y: 60)
            UIView.animate(withDuration: design.animation.duration, delay: 0, options: [.curveEaseOut]) {
                self.surface.transform = .identity
            }
        } else if !hasAppeared {
            dim.alpha = 0
            surface.transform = CGAffineTransform(scaleX: 1.08, y: 1.08)
        }
    }

    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !bottom, !hasAppeared else { return }
        hasAppeared = true
        UIView.animate(withDuration: animates ? design.animation.duration : 0, delay: 0,
                       options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]) {
            self.dim.alpha = 1
            self.surface.transform = .identity
        }
    }

    private var cancelIndex: Int? {
        actions.indices.first { actions[$0].role == .cancel && !disabledActions.contains($0) }
    }

    @objc private func cancel() {
        if let cancelIndex { tap(cancelIndex) }
    }

    /// 辅助功能退出手势与键盘 Escape 共用取消逻辑。未提供取消项或正在提交时不执行。
    public override func accessibilityPerformEscape() -> Bool {
        guard state.phase == .ready, let cancelIndex else { return false }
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

    private func setLoading(_ active: Bool, on button: UIButton) {
        if let submitIndicator, let item = button as? AlertActionButton {
            item.setLoading(active, indicator: submitIndicator, animated: animates)
        } else {
            // 贴底卡片和资源缺失的宿主使用系统指示器。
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
                    self.errorLabel.text = error
                    self.errorLabel.isHidden = false
                    self.view.layoutIfNeeded()
                    if self.bodyFit != nil {
                        let frame = self.errorLabel.convert(self.errorLabel.bounds, to: self.bodyScroll)
                        self.bodyScroll.scrollRectToVisible(frame, animated: true)
                    }
                    if self.scroll.contentSize.height > self.scroll.bounds.height {
                        self.scroll.scrollRectToVisible(self.errorLabel.convert(self.errorLabel.bounds, to: self.scroll), animated: true)
                    }
                    UIAccessibility.post(notification: .announcement, argument: error)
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
        dismiss(animated: bottom || animates) {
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
        if let submitIndicator {
            for case let button as AlertActionButton in buttons {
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
        !bottom && animates ? self : nil
    }

    public func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        0.24
    }

    public func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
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
