import UIKit
@_exported import HYUINavigation

/// 单导航栈的一级页面容器。只挂载当前页面，未选中的实例保留在缓存中。
/// 外层 HYNavigationController 入栈详情时，底栏与整个一级页面一起转场。
@MainActor
open class HYTabBarController: UIViewController, HYNavigationHosting {
    public private(set) lazy var tabBar: HYTabBar = {
        let bar = HYTabBar(frame: .zero)
        bar.owner = self
        return bar
    }()
    public var items: [HYTabBarItem] { tabBar.items }
    public var selectedID: String? { tabBar.selectedID }
    public private(set) var selectedViewController: UIViewController?
    public var activeNavigationChild: UIViewController? { selectedViewController }
    open override var childForStatusBarStyle: UIViewController? { selectedViewController }
    open override var childForStatusBarHidden: UIViewController? { selectedViewController }

    private let content = UIView()
    private var appliedBottomInset: CGFloat = 0
    private var pages: [String: UIViewController] = [:]
    private let swipeFilter = PageSwipeFilter()
    private var swipes: [UISwipeGestureRecognizer] = []
    private var visible = false
    private(set) var canSwitchPages = true

    /// 内容区左右轻扫切换相邻可用页面。默认关闭，保留边缘返回、横向滚动和控件操作。
    public var allowsPageSwipe = false {
        didSet { if isViewLoaded { updateSwipes() } }
    }

    open override func viewDidLoad() {
        super.viewDidLoad()
        content.clipsToBounds = true
        view.addSubview(content)
        view.addSubview(tabBar)
        updateSwipes()
        if items.isEmpty { setupTabs() }
    }

    private func updateSwipes() {
        if allowsPageSwipe && swipes.isEmpty {
            for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
                let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))
                swipe.direction = direction
                swipe.delegate = swipeFilter
                content.addGestureRecognizer(swipe)
                swipes.append(swipe)
            }
        }
        for swipe in swipes { swipe.isEnabled = allowsPageSwipe }
    }

    @objc private func swiped(_ gesture: UISwipeGestureRecognizer) {
        let rtl = tabBar.effectiveUserInterfaceLayoutDirection == .rightToLeft
        selectAdjacent(forward: (gesture.direction == .left) != rtl)
    }

    func selectAdjacent(forward: Bool) {
        let available = items.filter { $0.isEnabled && !$0.isAction }
        guard let index = available.firstIndex(where: { $0.id == selectedID }) else { return }
        let next = index + (forward ? 1 : -1)
        if available.indices.contains(next) { selectTab(available[next].id) }
    }

    /// 首次加载且没有从外部设置过项目时调用。子类在此调用 setTabs。
    open func setupTabs() {}

    // 父页面转场由 UIKit 自动转发给唯一的子控制器。转场期间不更换接收回调的对象。
    open override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        canSwitchPages = false
        refreshNavigation()
    }

    open override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        visible = true
        canSwitchPages = true
    }

    open override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        canSwitchPages = false
        tabBar.cancelInteraction()
    }

    open override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        visible = false
        canSwitchPages = true
    }

    func updateBarHeight() {
        tabBar.isHidden = items.isEmpty
        viewIfLoaded?.setNeedsLayout()
    }

    open override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = view.bounds
        content.frame = bounds
        selectedViewController?.view.frame = content.bounds
        let safe = view.safeAreaInsets
        let height = items.isEmpty ? 0 : min(tabBar.preferredHeight(safeBottom: safe.bottom),
                                            max(0, bounds.height - safe.top))
        tabBar.frame = CGRect(x: bounds.minX, y: bounds.maxY - height, width: bounds.width, height: height)
        updatePageInset()
    }

    // 页面铺到底部，让列表经过玻璃下方。安全区只补足胶囊遮挡，不重复计算系统底边和渐变。
    private func updatePageInset() {
        guard let page = selectedViewController else { return }
        let overlap = max(0, tabBar.bounds.height - HYTabBarEdgeView.extensionHeight - view.safeAreaInsets.bottom)
        guard appliedBottomInset != overlap else { return }
        let delta = overlap - appliedBottomInset
        appliedBottomInset = overlap
        page.additionalSafeAreaInsets.bottom += delta
    }

    /// 设置初始页面或批量更新。相同标识保留缓存，删除项目同时释放对应缓存。
    /// 配置变更不触发用户点击回调。传入明确的 selectedID 时，指定项必须可用且对应页面。
    @discardableResult
    public func setTabs(_ items: [HYTabBarItem], selectedID: String? = nil) -> Bool {
        tabBar.setItems(items, selectedID: selectedID)
    }

    /// 业务切换与点击都经过 shouldSelect。无效标识、禁用项和容器转场期间返回 false。
    @discardableResult
    public func selectTab(_ id: String) -> Bool { tabBar.selectTab(id) }

    @discardableResult
    public func selectTab<ID: RawRepresentable>(_ id: ID) -> Bool where ID.RawValue == String {
        selectTab(id.rawValue)
    }

    /// 更新未读状态，包括尚未创建页面的项目。
    @discardableResult
    public func setBadge(_ badge: HYTabBarBadge, for id: String, animated: Bool = true) -> Bool {
        tabBar.setBadge(badge, for: id, animated: animated)
    }

    @discardableResult
    public func setBadge<ID: RawRepresentable>(_ badge: HYTabBarBadge, for id: ID,
                                               animated: Bool = true) -> Bool where ID.RawValue == String {
        setBadge(badge, for: id.rawValue, animated: animated)
    }

    /// 仅读取已创建的页面，不触发懒加载。
    public func viewController(for id: String) -> UIViewController? { pages[id] }

    /// 只释放未选中的页面。再次选中时重新调用页面工厂。
    @discardableResult
    public func releasePage(for id: String) -> Bool {
        guard id != selectedID else { return false }
        return pages.removeValue(forKey: id) != nil
    }

    /// 插入新项目，省略位置时追加到末尾。
    @discardableResult
    public func insertTab(_ item: HYTabBarItem, at index: Int? = nil) -> Bool {
        var next = items
        let position = index ?? next.count
        guard (0...next.count).contains(position) else { return false }
        next.insert(item, at: position)
        return setTabs(next)
    }

    /// 移除当前页面时自动选中剩余的第一个可用页面。
    @discardableResult
    public func removeTab(_ id: String) -> Bool {
        guard items.contains(where: { $0.id == id }) else { return false }
        return setTabs(items.filter { $0.id != id })
    }

    /// 移动到指定的最终索引，保留页面实例和未读状态。
    @discardableResult
    public func moveTab(_ id: String, to index: Int) -> Bool {
        var next = items
        guard next.indices.contains(index), let old = next.firstIndex(where: { $0.id == id }) else { return false }
        let moved = next.remove(at: old)
        next.insert(moved, at: index)
        return setTabs(next)
    }

    /// 替换同标识的配置和页面工厂，丢弃旧缓存。当前页面会立即重新创建。
    @discardableResult
    public func replaceTab(_ item: HYTabBarItem) -> Bool {
        var next = items
        guard let index = next.firstIndex(where: { $0.id == item.id }) else { return false }
        next[index] = item
        return tabBar.apply(next, requested: nil, replacing: item.id)
    }

    /// 创建失败时保留旧页面。不同标识不能共享同一实例，也不能挂载其他容器的子页面。
    func prepare(_ item: HYTabBarItem, replace: Bool) -> UIViewController? {
        if !replace, let page = pages[item.id] {
            if page === selectedViewController { return page.parent === self ? page : nil }
            guard page.parent == nil, page.presentingViewController == nil,
                  page.viewIfLoaded?.window == nil else { return nil }
            return page
        }
        guard let page = item.makePage?(), page !== self, page.parent == nil,
              page.presentingViewController == nil, page.viewIfLoaded?.window == nil,
              !pages.values.contains(where: { $0 === page }) else { return nil }
        var ancestor = parent
        while let current = ancestor {
            guard current !== page else { return nil }
            ancestor = current.parent
        }
        return page
    }

    func install(_ page: UIViewController?, replacing: String?, animated: Bool) {
        let retained = Set(items.filter { !$0.isAction }.map(\.id))
        pages = pages.filter { retained.contains($0.key) && $0.key != replacing }
        if let page, let selectedID { pages[selectedID] = page }
        updateBarHeight()
        let previous = selectedViewController
        guard previous !== page else { return }

        // 仅在已展示的容器内切页时手动配对 appearance 回调，离屏配置不伪造页面曝光。
        previous?.willMove(toParent: nil)
        if visible { previous?.beginAppearanceTransition(false, animated: false) }
        previous?.viewIfLoaded?.removeFromSuperview()
        if visible { previous?.endAppearanceTransition() }
        if let previous, appliedBottomInset != 0 {
            previous.additionalSafeAreaInsets.bottom -= appliedBottomInset
            appliedBottomInset = 0
        }
        previous?.removeFromParent()
        selectedViewController = page
        if let page {
            addChild(page)
            let fade = animated && visible && UIView.areAnimationsEnabled &&
                !UIAccessibility.isReduceMotionEnabled && tabBar.hyResolvedDesignContext.snapshot.design.animation.enabled
            if visible { page.beginAppearanceTransition(true, animated: fade) }
            page.view.frame = content.bounds
            content.addSubview(page.view)
            if isViewLoaded { updatePageInset() }
            page.didMove(toParent: self)
            if visible { page.endAppearanceTransition() }
            if fade {
                let transition = CATransition()
                transition.type = .fade
                transition.duration = 0.18
                content.layer.add(transition, forKey: "HYTabBar.selection")
            }
        }
        refreshNavigation()
    }

    /// 业务可在此拒绝切换或拦截纯操作项。返回 false 时保留选中状态。
    open func shouldSelect(_ item: HYTabBarItem) -> Bool { true }
    /// 即将展示不同的页面。此时仍能访问原选中项。
    open func willSelect(_ item: HYTabBarItem) {}
    /// 页面已挂载，导航栏已同步。
    open func didSelect(_ item: HYTabBarItem) {}
    /// 再次点击当前项，等待双击识别结束后触发。
    open func didReselect(_ item: HYTabBarItem) {}
    /// 同一项快速点击两次，只发送一次双击。
    open func didDoubleTap(_ item: HYTabBarItem) {}
    /// 长按不改变选中项。
    open func didLongPress(_ item: HYTabBarItem) {}
    /// 纯操作项不触发页面切换。
    open func didTapAction(_ item: HYTabBarItem) {}

    func handle(_ event: HYTabBar.Event, item: HYTabBarItem) {
        switch event {
        case .willSelect: willSelect(item)
        case .didSelect: didSelect(item)
        case .didReselect: didReselect(item)
        case .didDoubleTap: didDoubleTap(item)
        case .didLongPress: didLongPress(item)
        case .didTapAction: didTapAction(item)
        }
    }
}

/// 从触点向上检查滚动区域，避免夺走轮播、滑块或屏幕边缘返回的触摸序列。
@MainActor
private final class PageSwipeFilter: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let surface = gestureRecognizer.view else { return false }
        let x = touch.location(in: surface).x
        guard x > 24, x < surface.bounds.width - 24 else { return false }
        var view = touch.view
        while let current = view, current !== surface {
            if current is UIControl { return false }
            if let scroll = current as? UIScrollView, scroll.isScrollEnabled {
                let inset = scroll.adjustedContentInset
                if scroll.alwaysBounceHorizontal ||
                    scroll.contentSize.width + inset.left + inset.right > scroll.bounds.width + 1 { return false }
            }
            view = current.superview
        }
        return true
    }
}
