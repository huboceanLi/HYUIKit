import UIKit
@_exported import HYUIOverlay
@_exported import HYUIPresentation

/// 功能面板入口。可选系统面板、宽窗口锚定展示或始终贴底的操作列表。
@MainActor
public enum HYSheet {
    /// 简单内容可以直接交给面板，复杂流程走 controller 入口。
    ///
    /// 传入未添加到其他父视图的内容，内部滚动容器会为键盘留出空间。
    /// - Returns: 已发起展示时返回 `true`。宿主忙碌或视图已有父容器时返回 `false`。
    @discardableResult
    public static func show(from host: UIViewController, design: HYDesign? = nil, context: HYDesignContext? = nil, content: UIView,
                            source: HYPresentationSource? = nil, anchorWhenWide: Bool = true) -> Bool {
        guard host.hyCanPresent, content.superview == nil, !(content is UIWindow),
              content !== host.viewIfLoaded else { return false }
        let page = UIViewController()
        let context = context ?? (design == nil ? host.view.hyDesignSource() : nil)
        let design = context?.snapshot.design ?? design ?? .current
        func style(_ page: UIViewController, _ design: HYDesign) {
            if #available(iOS 26, *), !UIAccessibility.isReduceTransparencyEnabled,
               design.theme.material != .solid {
                page.view.backgroundColor = .clear
            } else {
                page.view.backgroundColor = design.color(.background)
            }
        }
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        page.view.addSubview(scroll)
        scroll.addSubview(content)
        let safe = page.view.safeAreaLayoutGuide
        let top = content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor)
        let bottom = content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor)
        let leading = content.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor)
        let trailing = content.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor)
        let width = content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor)
        func update(_ page: UIViewController, _ design: HYDesign) {
            style(page, design)
            let margin = design.metrics.margin
            top.constant = max(margin, 20)
            bottom.constant = -margin
            leading.constant = margin
            trailing.constant = -margin
            width.constant = -2 * margin
        }
        if let context {
            context.bind(page, key: "HYSheet.background") { page, snapshot, _ in update(page, snapshot.design) }
        } else {
            update(page, design)
        }
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: safe.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: page.view.keyboardLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            top, bottom, leading, trailing, width
        ])
        return show(from: host, design: design, context: context, controller: page, source: source, anchorWhenWide: anchorWhenWide)
    }

    /// 设计要求始终贴底时使用明确的卡片，不借用系统 actionSheet 的位置。
    ///
    /// - Returns: 贴底卡片的关闭句柄，无法展示或操作数组为空时返回 `nil`。
    @discardableResult
    public static func actions(from host: UIViewController, design: HYDesign? = nil, context: HYDesignContext? = nil,
                               title: String? = nil, actions: [HYAction]) -> HYOverlayHandle? {
        self.actions(from: host, design: design, context: context, title: title, message: nil, actions: actions)
    }

    /// 贴底操作列表，可附说明和未挂载的自定义视图。第一个取消项单独置底，操作下标仍按传入顺序。
    /// 点击遮罩需要存在可用的取消项，关闭时仅通知 onClose(.backdrop)，不执行取消按钮回调。
    /// 提交中忽略遮罩和取消。返回 nil 表示未展示，且不会移动传入的视图。
    @discardableResult
    public static func actions(from host: UIViewController, design: HYDesign? = nil, context: HYDesignContext? = nil,
                               title: String? = nil, message: String? = nil, content: UIView? = nil,
                               dismissOnBackdrop: Bool = true, actions: [HYAction],
                               onClose: ((HYOverlayHandle.Reason) -> Void)? = nil) -> HYOverlayHandle? {
        HYOverlayHandle.presentCard(from: host, design: design, context: context, bottom: true, title: title,
                                    message: message, content: content, layout: .vertical, actions: actions,
                                    bottomLayout: .actions(dismissOnBackdrop: dismissOnBackdrop), onClose: onClose)
    }

    /// 整张贴底卡片由调用方排版，不添加标题、按钮或水平内边距。
    /// 内容需有固有高度或完整的纵向约束。超高时整卡滚动，底部安全区由组件留出。
    /// 默认可点遮罩或按 Escape 关闭。关闭此行为时，请在内容中提供调用 handle.close() 的入口。
    @discardableResult
    public static func custom(from host: UIViewController, design: HYDesign? = nil, context: HYDesignContext? = nil, content: UIView,
                              style: HYSheetPanelStyle = .standard, dismissOnBackdrop: Bool = true,
                              onClose: ((HYOverlayHandle.Reason) -> Void)? = nil) -> HYOverlayHandle? {
        HYOverlayHandle.presentCard(from: host, design: design, context: context, bottom: true, title: nil, message: nil,
                                    content: content, layout: .vertical, actions: [],
                                    bottomLayout: .custom(style: style, dismissOnBackdrop: dismissOnBackdrop),
                                    onClose: onClose)
    }

    /// 展示自定义选择器，传入可自行确定高度的视图。顶栏关闭图标使用 cancelTitle 作为读屏名称。
    /// 确认下标为 0，关闭下标为 1。submit 中读取当前选择，返回 nil 关闭，返回错误文案保留选择并重试。
    /// 关闭后移除内容再通知 onClose。宿主忙碌或内容已挂载时返回 nil。
    @discardableResult
    public static func picker(from host: UIViewController, design: HYDesign? = nil, context: HYDesignContext? = nil,
                              title: String? = nil, content: UIView, cancelTitle: String, confirmTitle: String,
                              submit: @escaping @MainActor () async -> String?,
                              onClose: ((HYOverlayHandle.Reason) -> Void)? = nil) -> HYOverlayHandle? {
        let items = [
            HYAction(confirmTitle, behavior: .submit(submit)),
            HYAction(cancelTitle, role: .cancel)
        ]
        return HYOverlayHandle.presentCard(from: host, design: design, context: context, bottom: true, title: title,
                                           message: nil, content: content, layout: .vertical, actions: items,
                                           bottomLayout: .picker, onClose: onClose)
    }

    /// 展示可管理自身生命周期的功能页。系统负责面板在窗口尺寸变化时的自适应。
    ///
    /// - Parameters:
    ///   - host: 当前可见、可发起展示的宿主控制器。
    ///   - design: 本次展示使用的配置快照。
    ///   - controller: 尚未挂载或展示的目标页面。
    ///   - source: 触发按钮或视图，用于定位弹出框或关联缩放动画。
    ///   - anchorWhenWide: 宽窗口中是否允许使用有来源的弹出框。
    /// - Returns: 已发起展示返回 `true`，宿主或目标状态冲突返回 `false`。
    @discardableResult
    public static func show(from host: UIViewController, design: HYDesign? = nil, context: HYDesignContext? = nil, controller: UIViewController,
                            source: HYPresentationSource? = nil, anchorWhenWide: Bool = true) -> Bool {
        guard host.hyCanPresent, controller !== host, controller.parent == nil, controller.presentingViewController == nil,
              controller.presentedViewController == nil, !controller.isBeingDismissed,
              controller.viewIfLoaded?.window == nil else { return false }
        // 横放的外屏仍可能是紧凑宽度。内屏展开后，也要检查当前分栏实际剩余的空间。
        let viewport = HYViewport.resolve(in: host.view)
        let room = viewport.frame
        let explicit = context ?? design.map { HYDesignContext(design: $0) }
        let environment = controller.view.hyInheritPresentationContext(
            from: explicit ?? host.view.hyDesignSource(), replacingLocal: explicit != nil)
        let design = environment.snapshot.design
        let preferredWidth = design.components.sheet.maxWidth
        func configure(_ sheet: UISheetPresentationController?) {
            sheet?.detents = [.medium(), .large()]
            func update(_ sheet: UISheetPresentationController?, design: HYDesign) {
                sheet?.prefersGrabberVisible = design.components.sheet.grabber
                // nil 让 UIKit 按当前窗口决定四角，popover 收窄为系统面板时也沿用此规则。
                let radius = design.components.sheet.cornerRadius
                sheet?.preferredCornerRadius = radius == -1 ? nil : radius
            }
            controller.view.hyDesignSource().bind(controller, key: "HYSheet.presentation") { [weak sheet] _, snapshot, _ in
                update(sheet, design: snapshot.design)
            }
        }
        if anchorWhenWide, viewport.style != .compact,
           room.width >= min(preferredWidth + 48, 640), room.height >= 300,
           let pop = source?.preparePopover(controller, from: host) {
            configure(pop.adaptiveSheetPresentationController)
            controller.preferredContentSize = CGSize(width: min(room.width - 48, preferredWidth),
                                                     height: min(350, room.height - 48))
            host.present(controller, animated: true)
            return true
        }
        // 折叠或重排可能使锚点失效。退回系统面板，避免展示没有合法来源的 popover。
        controller.modalPresentationStyle = .pageSheet
        configure(controller.sheetPresentationController)
        source?.prepare(controller, from: host)
        host.present(controller, animated: true)
        return true
    }
}
