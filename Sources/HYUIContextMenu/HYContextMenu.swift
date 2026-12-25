import HYUIDesign
import UIKit

/// 使用系统上下文菜单响应长按、辅助点击和键盘操作。每次展示重新询问内容，便于复用。
@MainActor public final class HYContextMenu: NSObject, UIContextMenuInteractionDelegate {
    /// 普通操作的简写。使用完整 UIMenu 构造器即可提供子菜单、勾选和异步内容。
    public struct Action {
        public let title: String
        public let image: UIImage?
        public let attributes: UIMenuElement.Attributes
        fileprivate let handler: @MainActor () -> Void

        public init(
            _ title: String, image: UIImage? = nil, attributes: UIMenuElement.Attributes = [],
            action: @escaping @MainActor () -> Void
        ) {
            self.title = title
            self.image = image
            self.attributes = attributes
            self.handler = action
        }
    }

    /// 按需构造预览。返回的控制器自动继承来源的设计环境。
    public var preview: (() -> UIViewController?)?
    /// 用户确认预览后，在菜单关闭动画完成时调用。
    public var onCommit: ((UIViewController) -> Void)?
    /// 列表复用时可通过稳定 ID 判断菜单是否仍适用。菜单显示时换绑请调用 detach。
    public var isValid: () -> Bool = { true }

    private static var bindingKey: UInt8 = 0
    private weak var source: UIView?
    private var interaction: UIContextMenuInteraction?
    private let makeMenu: () -> UIMenu?
    private var originalMenu: UIMenu?
    private var originalPrimary = false
    private var installedMenu: UIMenu?

    private init(source: UIView, makeMenu: @escaping () -> UIMenu?) {
        self.source = source
        self.makeMenu = makeMenu
    }

    /// 安装简单操作。来源需允许交互；同一来源重复安装只保留最后一次。
    @discardableResult public static func attach(to view: UIView, actions: [Action])
        -> HYContextMenu
    {
        let binding = attach(to: view) { nil }
        binding.actions = actions
        return binding
    }

    /// 提供完整的系统菜单。闭包由来源视图间接持有，访问宿主时请弱引用。
    @discardableResult public static func attach(to view: UIView, menu: @escaping () -> UIMenu?)
        -> HYContextMenu
    {
        let binding = install(on: view, menu: menu)
        let interaction = UIContextMenuInteraction(delegate: binding)
        binding.interaction = interaction
        view.addInteraction(interaction)
        return binding
    }

    /// 点击按钮时显示原生菜单，重新绑定或移除时恢复原来的按钮菜单。
    @discardableResult public static func primary(
        on button: UIButton, menu: @escaping () -> UIMenu?
    ) -> HYContextMenu {
        let binding = install(on: button, menu: menu)
        binding.originalMenu = button.menu
        binding.originalPrimary = button.showsMenuAsPrimaryAction
        let items = UIDeferredMenuElement.uncached { [weak binding] completion in
            guard let menu = binding?.resolvedMenu() else {
                completion([])
                return
            }
            completion(menu.children)
        }
        let root = UIMenu(children: [items])
        binding.installedMenu = root
        button.menu = root
        button.showsMenuAsPrimaryAction = true
        return binding
    }

    private static func install(on view: UIView, menu: @escaping () -> UIMenu?) -> HYContextMenu {
        (objc_getAssociatedObject(view, &bindingKey) as? HYContextMenu)?.detach()
        let binding = HYContextMenu(source: view, makeMenu: menu)
        objc_setAssociatedObject(view, &bindingKey, binding, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return binding
    }

    private var actions: [Action]?

    func resolvedMenu() -> UIMenu? {
        guard let source, isValid() else { return nil }
        guard let actions else { return makeMenu() }
        guard !actions.isEmpty else { return nil }
        let snapshot = source.hyResolvedDesignContext.snapshot
        return UIMenu(
            children: actions.map { item in
                UIAction(
                    title: snapshot.text(item.title), image: item.image, attributes: item.attributes
                ) { [weak self] _ in
                    guard let self, self.source != nil, self.isValid() else { return }
                    item.handler()
                }
            })
    }

    /// 移除本次绑定。旧句柄无法移除新绑定。
    public func detach() {
        guard let source else { return }
        self.source = nil
        if let interaction {
            interaction.dismissMenu()
            source.removeInteraction(interaction)
            self.interaction = nil
        }
        if let button = source as? UIButton, let installedMenu, button.menu === installedMenu {
            button.menu = originalMenu
            button.showsMenuAsPrimaryAction = originalPrimary
        }
        objc_setAssociatedObject(source, &Self.bindingKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    public func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let source, source.window != nil, !source.isHidden, source.alpha > 0,
            !source.bounds.isEmpty, let menu = resolvedMenu()
        else { return nil }
        return UIContextMenuConfiguration(
            identifier: nil,
            previewProvider: { [weak self] in
                guard let self, let view = self.source, self.isValid(),
                    let preview = self.preview?()
                else { return nil }
                preview.view.hyInheritPresentationContext(from: view.hyDesignSource())
                return preview
            }, actionProvider: { _ in menu })
    }

    public func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willPerformPreviewActionForMenuWith configuration: UIContextMenuConfiguration,
        animator: UIContextMenuInteractionCommitAnimating
    ) {
        guard let controller = animator.previewViewController else { return }
        animator.addCompletion { [weak self] in
            guard let self, self.source?.window != nil, self.isValid() else { return }
            self.onCommit?(controller)
        }
    }
}
