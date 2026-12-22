import UIKit
@_exported import HYUIPresentation

/// 基于系统导航栏的页面操作。保留系统布局，让外屏和内屏横向时的侧边导航跟随 UIKit 调整。
@MainActor
public struct HYNavigation {
    /// 导航栏随滚动收起的偏好。支持该能力的系统可使用固定、自动或向下滚动收起模式。
    public enum ScrollBehavior { case automatic, fixed, minimize }
    private weak var owner: UIViewController?
    private let design: HYDesign
    private var context: HYDesignContext?
    private let inheritsDesign: Bool

    /// 弱引用当前页面。传入所在窗口的设计快照，页面释放后操作自动失效。
    public init(_ owner: UIViewController, design: HYDesign? = nil) {
        self.owner = owner
        self.design = design ?? HYDesignContext.shared.snapshot.design
        inheritsDesign = design == nil
    }

    public init(_ owner: UIViewController, context: HYDesignContext) {
        self.init(owner, design: context.snapshot.design)
        self.context = context
    }

    /// 左右操作按各自从外到内的顺序排列。未传 leading 时保留系统返回或宿主的左侧操作。
    /// 传入空数组可移除左侧操作。自定义标题视图应提供固有尺寸，title 仍用作页面名称。
    public func configure(title: String, titleView: UIView? = nil, leading: [Item]? = nil,
                          trailing: [Item] = [], scroll: ScrollBehavior = .automatic) {
        guard let owner else { return }
        guard let context = context ?? (inheritsDesign ? owner.view.hyDesignSource() : nil) else {
            HYDesignContext.unbind(owner, key: "HYNavigation")
            apply(to: owner, title: title, titleView: titleView, leading: leading, trailing: trailing, scroll: scroll)
            return
        }
        context.bind(owner, key: "HYNavigation") { page, snapshot, changes in
            guard !changes.isDisjoint(with: [.appearance, .theme, .language, .direction]) else { return }
            func localized(_ item: Item) -> Item {
                var result = item
                result.label = snapshot.text(item.label)
                return result
            }
            HYNavigation(page, design: snapshot.design).apply(to: page, title: snapshot.text(title),
                titleView: titleView, leading: leading?.map(localized), trailing: trailing.map(localized), scroll: scroll)
        }
    }

    private func apply(to owner: UIViewController, title: String, titleView: UIView?,
                       leading: [Item]?, trailing: [Item], scroll: ScrollBehavior) {
        let nav = owner.navigationItem
        nav.title = title
        nav.titleView = titleView
        if let leading {
            nav.leftBarButtonItems = actions(leading, replacing: nav.leftBarButtonItems, owner: owner)
        } else if nav.leftBarButtonItems?.contains(where: { $0 is NavigationAction }) == true {
            nav.leftBarButtonItems = nav.leftBarButtonItems?.filter { !($0 is NavigationAction) }
        }
        nav.rightBarButtonItems = actions(trailing, replacing: nav.rightBarButtonItems, owner: owner)
        #if compiler(>=6.4)
        if #available(iOS 27, *) {
            switch scroll {
            case .fixed: nav.navigationBarMinimization.minimizationBehavior = .never
            case .minimize: nav.navigationBarMinimization.minimizationBehavior = .onScrollDown
            case .automatic: nav.navigationBarMinimization.minimizationBehavior = .automatic
            }
        }
        #endif
    }

    private func actions(_ specs: [Item], replacing old: [UIBarButtonItem]?, owner: UIViewController) -> [UIBarButtonItem] {
        specs.map { spec in
            let item = old?.first { $0.accessibilityIdentifier == spec.id } as? NavigationAction
                ?? NavigationAction()
            item.update(spec, owner: owner, design: design)
            return item
        }
    }

    /// 从当前两侧的操作中重新定位锚点。已移除的项目返回 nil。
    public func item(_ id: String) -> UIBarButtonItem? {
        guard let nav = owner?.navigationItem else { return nil }
        return Self.find(id, in: nav)
    }

    static func find(_ id: String, in nav: UINavigationItem) -> UIBarButtonItem? {
        nav.rightBarButtonItems?.first { $0.accessibilityIdentifier == id }
            ?? nav.leftBarButtonItems?.first { $0.accessibilityIdentifier == id }
    }

    /// 原地替换为系统加载指示器并锁定点击。结束后恢复最近一次设置的 isEnabled。
    public func setLoading(_ loading: Bool, for id: String) {
        (item(id) as? NavigationAction)?.loading = loading
    }

    /// 只有当前可见页能返回。优先出栈，模态根页面则关闭自身，普通根页面保持不动。
    public func back(animated: Bool = true) {
        guard let owner, owner.presentedViewController == nil, owner.transitionCoordinator == nil else { return }
        if let nav = owner.navigationController {
            guard nav.visibleViewController === owner, nav.transitionCoordinator == nil else { return }
            if nav.viewControllers.count > 1 {
                nav.popViewController(animated: animated)
            } else if nav.presentingViewController?.presentedViewController === nav {
                nav.dismiss(animated: animated)
            }
        } else if owner.presentingViewController?.presentedViewController === owner {
            owner.dismiss(animated: animated)
        }
    }

    /// 从可见页面压入二级页面。当前已有转场时忽略请求，来源不可用时沿用系统动画。
    public func push(_ target: UIViewController, source: HYPresentationSource? = nil) {
        guard let owner, let nav = owner.navigationController, nav.visibleViewController === owner,
              nav.transitionCoordinator == nil else { return }
        source?.prepare(target, from: owner)
        nav.pushViewController(target, animated: true)
    }

    /// 展开的分栏容器展示详情列，折叠或单栏容器使用普通入栈。
    public func showDetail(_ target: UIViewController) {
        guard let owner else { return }
        if let split = owner.splitViewController, !split.isCollapsed {
            split.showDetailViewController(UINavigationController(rootViewController: target), sender: owner)
        } else { push(target) }
    }
}
