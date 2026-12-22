import UIKit

/// 单导航栈中的自定义容器通过此协议选择提供导航栏内容的直接子页面。
/// 容器负责安装子页面，切换完成后调用 refreshNavigation()。无需依赖特定 Tab 组件。
@MainActor
public protocol HYNavigationHosting: AnyObject where Self: UIViewController {
    var activeNavigationChild: UIViewController? { get }
}

public extension HYNavigationHosting {
    /// 选中项改变或手动调整了子页面的 navigationItem 时调用。空选中项会清除旧内容。
    func refreshNavigation() {
        (navigationController as? HYNavigationController)?.refreshNavigation(for: self)
    }
}

/// 使用系统导航栏和返回手势的单栈容器。普通页面直接配置自己的 navigationItem。
/// 默认由自身接收导航代理回调。子类重写 willShow / didShow 时应调用 super。
@MainActor
open class HYNavigationController: UINavigationController, UINavigationControllerDelegate {
    open override func viewDidLoad() {
        super.viewDidLoad()
        if delegate == nil { delegate = self }
        if let topViewController { applyNavigation(for: topViewController, animated: false) }
    }

    /// 已经属于某个容器的页面不能再次入栈，允许同时打开多个同类型的详情页。
    open override func pushViewController(_ viewController: UIViewController, animated: Bool) {
        guard viewController.parent == nil, !viewControllers.contains(where: { $0 === viewController }) else { return }
        super.pushViewController(viewController, animated: animated)
    }

    open override var childForStatusBarStyle: UIViewController? {
        topViewController.map { navigationContent(of: $0) }
    }

    open override var childForStatusBarHidden: UIViewController? { childForStatusBarStyle }

    open func navigationController(_ navigationController: UINavigationController,
                                   willShow viewController: UIViewController, animated: Bool) {
        applyNavigation(for: viewController, animated: animated)
        // 交互返回取消时不会再为原页面发送一次 willShow。
        navigationController.transitionCoordinator?.animate(alongsideTransition: nil) { [weak self] context in
            guard context.isCancelled, let self, let top = self.topViewController else { return }
            self.applyNavigation(for: top, animated: false)
        }
    }

    open func navigationController(_ navigationController: UINavigationController,
                                   didShow viewController: UIViewController, animated: Bool) {
        refreshNavigation(for: viewController)
    }

    /// 仅栈顶可以更新共享导航栏。被详情页覆盖时保留子页面自己的最新配置。
    func refreshNavigation(for page: UIViewController, animated: Bool = false) {
        guard isViewLoaded, topViewController === page else { return }
        applyNavigation(for: page, animated: animated)
    }

    private func navigationContent(of page: UIViewController) -> UIViewController {
        guard let container = page as? HYNavigationHosting,
              let child = container.activeNavigationChild, child.parent === page else { return page }
        return child
    }

    private func applyNavigation(for page: UIViewController, animated: Bool) {
        let content = navigationContent(of: page)
        if page is HYNavigationHosting {
            // 复用子页面的实际按钮，保留该页的菜单、加载状态、点击间隔及转场来源。
            let source = content === page ? nil : content.navigationItem
            let item = page.navigationItem
            item.title = source?.title
            item.titleView = source?.titleView
            item.leftBarButtonItems = source?.leftBarButtonItems
            item.rightBarButtonItems = source?.rightBarButtonItems
            item.largeTitleDisplayMode = source?.largeTitleDisplayMode ?? .automatic
            item.backButtonDisplayMode = source?.backButtonDisplayMode ?? .default
            item.standardAppearance = source?.standardAppearance
            item.scrollEdgeAppearance = source?.scrollEdgeAppearance
            item.compactAppearance = source?.compactAppearance
            item.compactScrollEdgeAppearance = source?.compactScrollEdgeAppearance
            #if compiler(>=6.4)
            if #available(iOS 27, *) {
                item.navigationBarMinimization.minimizationBehavior =
                    source?.navigationBarMinimization.minimizationBehavior ?? .automatic
            }
            #endif
        }
        let hidden = HYNavigation.prefersHiddenBar(content)
        if isNavigationBarHidden != hidden { setNavigationBarHidden(hidden, animated: animated) }
        setNeedsStatusBarAppearanceUpdate()
    }
}
