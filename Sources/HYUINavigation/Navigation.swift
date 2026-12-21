import UIKit
@_exported import HYUIPresentation

/// 基于系统导航栏的页面操作。保留系统布局，让外屏和内屏横向时的侧边导航跟随 UIKit 调整。
@MainActor
public struct HYNavigation {
    /// 描述一个导航栏操作。使用稳定标识定位当前按钮，避免依赖排列下标。
    public struct Item {
        let id: String
        let symbol: String
        let label: String
        let handler: (HYPresentationSource) -> Void

        /// - Parameters:
        ///   - id: 当前页面内唯一的标识，同时作为无障碍标识和转场来源的查找键。
        ///   - symbol: SF Symbols 图标名。
        ///   - label: 可供辅助功能朗读的本地化文案。
        ///   - handler: 点击回调，参数可直接传给二级页面或面板作为转场来源。
        public init(_ id: String, symbol: String, label: String,
                    handler: @escaping (HYPresentationSource) -> Void) {
            self.id = id
            self.symbol = symbol
            self.label = label
            self.handler = handler
        }
    }

    /// 导航栏随滚动收起的偏好。支持该能力的系统可使用固定、自动或向下滚动收起模式。
    public enum ScrollBehavior { case automatic, fixed, minimize }
    private weak var owner: UIViewController?

    /// 弱引用需要配置的页面，页面释放后导航操作自动失效。
    public init(_ owner: UIViewController) { self.owner = owner }

    /// 更新标题并整体替换尾部按钮。旧系统保留默认滚动行为。
    public func configure(title: String, trailing: [Item] = [], scroll: ScrollBehavior = .automatic) {
        guard let owner else { return }
        let nav = owner.navigationItem
        nav.title = title
        nav.rightBarButtonItems = trailing.map { spec in
            let action = UIAction(title: spec.label, image: UIImage(systemName: spec.symbol)) { [weak owner] _ in
                // 每次转场都重新按标识取按钮，适应旋转、栏位移动和页面重新配置。
                spec.handler(.item { [weak owner] in
                    guard let owner, owner.viewIfLoaded?.window != nil else { return nil }
                    return HYNavigation(owner).item(spec.id)
                })
            }
            let button = UIBarButtonItem(image: UIImage(systemName: spec.symbol), primaryAction: action)
            button.accessibilityIdentifier = spec.id
            button.accessibilityLabel = spec.label
            return button
        }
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

    /// 按标识查找当前尾部按钮。按钮已移除时返回 `nil`。
    public func item(_ id: String) -> UIBarButtonItem? {
        owner?.navigationItem.rightBarButtonItems?.first { $0.accessibilityIdentifier == id }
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
