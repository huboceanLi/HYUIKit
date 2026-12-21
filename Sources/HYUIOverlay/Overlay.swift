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

/// 由当前页面呈现，状态和异步任务只属于这一次展示。
@MainActor
public final class HYOverlayHandle: UIViewController {
    /// 关闭原因。`action` 的关联值为操作数组的下标，从 0 开始。
    /// `cancel` 为取消按钮，`backdrop` 为点击遮罩，`programmatic` 为主动关闭，`hostRemoved` 为展示提前终止。
    public enum Reason { case action(Int), cancel, backdrop, programmatic, hostRemoved }
    private let design: HYDesign
    private let bottom: Bool
    private let heading: String?
    private let body: String?
    private let content: UIView?
    private let actions: [HYAction]
    private let layout: HYDesign.Layout
    private var state = HYActionState()
    private var callback: ((Reason) -> Void)?
    private var task: Task<Void, Never>?
    private let surface = UIVisualEffectView()
    private let list = UIStackView()
    private let actionsBox = UIStackView()
    private let scroll = UIScrollView()
    private var buttons = [UIButton]()
    private lazy var errorLabel = design.label("", HYFont.f15.medium, color: .destructive)

    private init(design: HYDesign, bottom: Bool, title: String?, message: String?, content: UIView?,
                 layout: HYDesign.Layout?, actions: [HYAction], onClose: ((Reason) -> Void)?) {
        self.design = design
        self.bottom = bottom
        self.heading = title
        self.body = message
        self.content = content
        self.layout = layout ?? design.components.alert.buttonLayout
        self.actions = actions
        self.callback = onClose
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// 居中与贴底卡片共用的底层展示入口。`bottom` 决定位置，`layout` 决定操作区排列。
    /// - Returns: 成功发起展示后返回句柄，缺少可用宿主或操作项时返回 `nil`。
    public static func presentCard(from host: UIViewController, design: HYDesign, bottom: Bool,
                                        title: String?, message: String?, content: UIView?,
                                        layout: HYDesign.Layout?, actions: [HYAction],
                                        onClose: ((Reason) -> Void)?) -> HYOverlayHandle? {
        guard host.hyCanPresent, !actions.isEmpty else { return nil }
        let card = HYOverlayHandle(design: design, bottom: bottom, title: title, message: message,
                                   content: content, layout: layout, actions: actions, onClose: onClose)
        host.view.endEditing(true)
        host.present(card, animated: true)
        return card
    }

    /// 建立遮罩、材质容器和可滚动内容区。内容与操作按钮共同滚动，兼顾键盘和大字号。
    public override func viewDidLoad() {
        super.viewDidLoad()
        view.accessibilityViewIsModal = true
        view.backgroundColor = UIColor.black.withAlphaComponent(0.38)
        let dim = UIControl()
        dim.translatesAutoresizingMaskIntoConstraints = false
        // 仅带取消项的贴底卡片允许点击遮罩退出。提交期间不接受遮罩操作。
        if bottom, actions.contains(where: { $0.role == .cancel }) {
            dim.addAction(UIAction { [weak self] _ in
                guard let self, self.state.phase == .ready else { return }
                self.close(.backdrop)
            }, for: .touchUpInside)
        }
        view.addSubview(dim)
        surface.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(surface)
        surface.layer.cornerRadius = bottom ? design.components.sheet.cornerRadius : design.components.alert.cornerRadius
        surface.layer.cornerCurve = .continuous
        surface.clipsToBounds = true
        applyMaterial()
        NotificationCenter.default.addObserver(self, selector: #selector(applyMaterial),
            name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)

        let inset: CGFloat = bottom ? 16 : 24
        list.axis = .vertical
        list.spacing = 12
        list.translatesAutoresizingMaskIntoConstraints = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.contentInsetAdjustmentBehavior = .never
        surface.contentView.addSubview(scroll)
        scroll.addSubview(list)
        if let heading {
            let label = design.label(heading, HYFont.f17.bold)
            label.accessibilityTraits = .header
            label.textAlignment = .center
            list.addArrangedSubview(label)
        }
        if let body {
            let label = design.label(body, HYFont.f15.regular, color: .textSecondary)
            label.textAlignment = .center
            list.addArrangedSubview(label)
        }
        if let content { list.addArrangedSubview(content) }
        errorLabel.isHidden = true
        errorLabel.textAlignment = .center
        list.addArrangedSubview(errorLabel)
        list.addArrangedSubview(actionsBox)
        actionsBox.axis = .vertical
        actionsBox.spacing = design.components.alert.actions.spacing
        for (i, action) in actions.enumerated() {
            let button = UIButton(configuration: design.buttonStyle(action.title, role: action.role))
            button.addAction(UIAction { [weak self] _ in self?.tap(i) }, for: .touchUpInside)
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: design.components.alert.actions.height).isActive = true
            buttons.append(button)
            actionsBox.addArrangedSubview(button)
        }

        // 遮罩保留全屏，只有交互卡片避开活动折痕、相机和键盘。
        let area = HYContentArea(in: view, preferBottom: bottom)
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
            surface.widthAnchor.constraint(lessThanOrEqualTo: area.widthAnchor, constant: bottom ? -20 : -32),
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

    // 降低透明度优先于设计材质。系统支持时采用玻璃，旧系统或显式指定模糊时使用系统模糊。
    @objc private func applyMaterial() {
        surface.effect = nil
        surface.backgroundColor = .clear
        if UIAccessibility.isReduceTransparencyEnabled || design.theme.material == .solid {
            surface.backgroundColor = design.color(.background)
            return
        }
        #if compiler(>=6.2)
        if #available(iOS 26, *), design.theme.material != .blur {
            surface.effect = UIGlassEffect(style: .regular)
            return
        }
        #endif
        surface.effect = UIBlurEffect(style: .systemThickMaterial)
    }

    /// 每次布局重新检查文字宽度，折叠、旋转或改变字号后允许恢复到横排。
    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // 不依赖设备类型。两段文字都能放下时才使用等宽横排。
        let room = (list.bounds.width - actionsBox.spacing) / 2 - 28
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

    /// 根据卡片位置执行缩放或上移动画，尊重系统减弱动态效果设置。
    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard design.animation.enabled, !UIAccessibility.isReduceMotionEnabled else { return }
        surface.transform = bottom ? CGAffineTransform(translationX: 0, y: 60) : CGAffineTransform(scaleX: 0.94, y: 0.94)
        UIView.animate(withDuration: design.animation.duration, delay: 0, options: [.curveEaseOut]) { self.surface.transform = .identity }
    }

    @objc private func cancel() {
        if let i = actions.firstIndex(where: { $0.role == .cancel }) { tap(i) }
    }

    /// 辅助功能退出手势与键盘 Escape 共用取消逻辑。未提供取消项或正在提交时不执行。
    public override func accessibilityPerformEscape() -> Bool {
        guard state.phase == .ready, actions.contains(where: { $0.role == .cancel }) else { return false }
        cancel()
        return true
    }

    // 提交状态切换先于异步任务，防止同一轮点击触发多次业务请求。
    private func tap(_ i: Int) {
        guard state.phase == .ready else { return }
        let action = actions[i]
        switch action.behavior {
        case .keepOpen(let handler): handler()
        case .dismiss(let handler):
            close(action.role == .cancel ? .cancel : .action(i), after: handler)
        case .submit(let submit):
            guard state.begin() else { return }
            errorLabel.isHidden = true
            content?.isUserInteractionEnabled = false
            buttons.forEach { $0.isEnabled = false }
            buttons[i].configuration?.showsActivityIndicator = true
            task = Task { [weak self] in
                let error = await submit()
                // 异步操作可能忽略取消信号。结果返回后再次核对状态，防止已关闭的弹层恢复交互。
                guard !Task.isCancelled, let self, self.state.phase == .busy else { return }
                if let error {
                    self.state.retry()
                    self.content?.isUserInteractionEnabled = true
                    self.buttons[i].configuration?.showsActivityIndicator = false
                    self.buttons.forEach { $0.isEnabled = true }
                    self.errorLabel.text = error
                    self.errorLabel.isHidden = false
                    self.view.layoutIfNeeded()
                    self.scroll.scrollRectToVisible(self.errorLabel.convert(self.errorLabel.bounds, to: self.scroll), animated: true)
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
        dismiss(animated: true) {
            self.finish(reason)
            after?()
        }
    }

    private func finish(_ reason: Reason) {
        guard state.finish() else { return }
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

public extension UIViewController {
    /// 当前控制器已在窗口中，且没有占用展示位置的页面或尚未结束的转场。
    var hyCanPresent: Bool {
        viewIfLoaded?.window != nil && presentedViewController == nil &&
        !isBeingDismissed && !isBeingPresented && transitionCoordinator == nil
    }
}
