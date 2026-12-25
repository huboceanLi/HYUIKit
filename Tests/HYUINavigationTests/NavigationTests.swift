import UIKit
import XCTest
@testable import HYUINavigation

final class NavigationTests: XCTestCase {
    private final class PageContainer: UIViewController, HYNavigationHosting {
        var activeNavigationChild: UIViewController?

        func install(_ page: UIViewController) {
            addChild(page)
            view.addSubview(page.view)
            page.didMove(toParent: self)
        }

        func select(_ page: UIViewController?) {
            activeNavigationChild = page
            for child in children { child.view.isHidden = child !== page }
            refreshNavigation()
        }
    }

    // 导航代理和转场来源都依赖实际的窗口生命周期，不手工模拟系统的 appearance 回调。
    @MainActor
    private func show(_ stack: UIViewController) async throws -> UIWindow {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = try XCTUnwrap(scenes.first)
        let window = UIWindow(windowScene: scene)
        await showForTesting(stack, in: window)
        stack.view.layoutIfNeeded()
        return window
    }

    @MainActor
    func testNavigationHostKeepsItemsAndLoadingSeparate() throws {
        let container = PageContainer()
        let first = UIViewController(), second = UIViewController()
        container.install(first)
        container.install(second)
        let stack = HYNavigationController(rootViewController: container)
        stack.loadViewIfNeeded()
        let context = HYDesignContext()
        let messages = HYNavigation(first, context: context)
        let contacts = HYNavigation(second, context: context)
        let titleView = UILabel()
        let action = HYNavigation.Item("add", title: "新增") { _ in }
        messages.configure(title: "消息", titleView: titleView, trailing: [action])
        contacts.configure(title: "通讯录", trailing: [action])
        container.select(first)
        let button = try XCTUnwrap(messages.item("add"))
        messages.setLoading(true, for: "add")
        XCTAssertTrue(container.navigationItem.titleView === titleView)
        XCTAssertTrue(container.navigationItem.rightBarButtonItem === button)
        XCTAssertTrue(button.customView is UIActivityIndicatorView)
        XCTAssertTrue(stack.childForStatusBarStyle === first)

        container.select(second)
        context.update { $0.localization = .init("en", strings: ["通讯录": "Contacts", "新增": "Add"]) }
        messages.configure(title: "未读", trailing: [action])
        XCTAssertEqual(container.navigationItem.title, "Contacts")
        XCTAssertNil(container.navigationItem.titleView)
        XCTAssertTrue(container.navigationItem.rightBarButtonItem === contacts.item("add"))
        XCTAssertEqual(container.navigationItem.rightBarButtonItem?.title, "Add")
        XCTAssertTrue(container.navigationItem.rightBarButtonItem?.isEnabled == true)
        XCTAssertTrue(stack.childForStatusBarHidden === second)

        container.select(first)
        XCTAssertEqual(container.navigationItem.title, "未读")
        XCTAssertTrue(container.navigationItem.rightBarButtonItem === button)
        XCTAssertFalse(button.isEnabled)
        container.select(nil)
        XCTAssertNil(container.navigationItem.title)
        XCTAssertNil(container.navigationItem.rightBarButtonItem)
    }

    @MainActor
    func testInactiveChildCannotReuseActionOrTransitionSource() async throws {
        let container = PageContainer()
        let first = UIViewController(), second = UIViewController()
        container.install(first)
        container.install(second)
        let stack = HYNavigationController(rootViewController: container)
        let window = try await show(stack)
        defer { window.isHidden = true }
        var sources: [HYPresentationSource] = []
        var action = HYNavigation.Item("more", title: "更多") { sources.append($0) }
        action.allowsRapidTaps = true
        HYNavigation(first).configure(title: "消息", trailing: [action])
        HYNavigation(second).configure(title: "联系人", trailing: [action])
        container.select(first)
        let button = try XCTUnwrap(container.navigationItem.rightBarButtonItem)
        try tap(button)
        guard case let .item(resolve)? = sources.first else { return XCTFail("缺少按钮来源") }
        XCTAssertTrue(resolve() === button)
        container.select(second)
        XCTAssertNil(resolve())
        try tap(button)
        XCTAssertEqual(sources.count, 1)
    }

    @MainActor
    func testNavigationOnlyRoutesFromSelectedChildOfVisibleHost() {
        let root = UIViewController(), container = PageContainer()
        let first = UIViewController(), second = UIViewController()
        container.install(first)
        container.install(second)
        container.select(first)
        let stack = HYNavigationController(rootViewController: root)
        stack.pushViewController(container, animated: false)
        HYNavigation(second).push(UIViewController())
        HYNavigation(second).back(animated: false)
        HYNavigation(first).push(second)
        XCTAssertEqual(stack.viewControllers, [root, container])
        HYNavigation(first).back(animated: false)
        XCTAssertEqual(stack.viewControllers, [root])
        stack.pushViewController(container, animated: false)
        stack.pushViewController(root, animated: false)
        XCTAssertEqual(stack.viewControllers, [root, container])
        let detail = UIViewController()
        HYNavigation(first).push(detail)
        XCTAssertTrue(stack.topViewController === detail)
        HYNavigation(first).back(animated: false)
        XCTAssertEqual(stack.viewControllers, [root, container, detail])
    }

    @MainActor
    func testHiddenBarFollowsSelectedPageAndRestoresAfterPop() async throws {
        let container = PageContainer()
        let profile = UIViewController(), contacts = UIViewController()
        HYNavigation(profile).setHidden(true)
        container.install(profile)
        container.install(contacts)
        container.select(profile)
        let stack = HYNavigationController(rootViewController: container)
        let window = try await show(stack)
        defer { window.isHidden = true }
        XCTAssertTrue(stack.isNavigationBarHidden)
        container.select(contacts)
        XCTAssertFalse(stack.isNavigationBarHidden)
        HYNavigation(profile).setHidden(true)
        XCTAssertFalse(stack.isNavigationBarHidden)
        container.select(profile)
        let detail = UIViewController()
        HYNavigation(detail).configure(title: "设置")
        stack.pushViewController(detail, animated: false)
        stack.view.layoutIfNeeded()
        XCTAssertTrue(stack.topViewController === detail)
        XCTAssertEqual(detail.navigationItem.title, "设置")
        XCTAssertFalse(stack.isNavigationBarHidden)
        HYNavigation(profile).configure(title: "我的")
        XCTAssertEqual(stack.navigationBar.topItem?.title, "设置")
        stack.popViewController(animated: false)
        stack.view.layoutIfNeeded()
        XCTAssertTrue(stack.topViewController === container)
        XCTAssertTrue(stack.isNavigationBarHidden)
        XCTAssertEqual(container.navigationItem.title, "我的")
        HYNavigation(profile).setHidden(false)
        XCTAssertFalse(stack.isNavigationBarHidden)
    }

    @MainActor
    func testOriginalEntryAndSystemBackSurviveReconfiguration() throws {
        let page = UIViewController()
        let nav = HYNavigation(page)
        let hostItem = UIBarButtonItem()
        page.navigationItem.leftBarButtonItem = hostItem
        nav.configure(title: "详情", trailing: [
            .init("info", symbol: "info.circle", label: "信息") { _ in }
        ], scroll: .fixed)
        XCTAssertTrue(page.navigationItem.leftBarButtonItem === hostItem)
        XCTAssertEqual(nav.item("info")?.accessibilityLabel, "信息")
        let custom = UISwitch()
        nav.configure(title: "编辑", titleView: custom, leading: [
            .init("cancel", icon: .close, label: "关闭") { _ in }
        ])
        XCTAssertTrue(page.navigationItem.titleView === custom)
        XCTAssertNil(nav.item("info"))
        XCTAssertTrue(try XCTUnwrap(nav.item("cancel")) === page.navigationItem.leftBarButtonItem)
        nav.configure(title: "详情")
        XCTAssertNil(nav.item("cancel"))
        XCTAssertFalse(page.navigationItem.hidesBackButton)
        XCTAssertNil(page.navigationItem.titleView)
        XCTAssertEqual(page.navigationItem.title, "详情")
    }

    @MainActor
    func testSystemItemsKeepNativeBackgroundAndDuoPlacement() throws {
        let page = UIViewController()
        let nav = HYNavigation(page)
        nav.configure(title: "编辑", leading: [
            .init("back", icon: .back, label: "返回") { _ in }
        ], trailing: [
            .init("more", symbol: "ellipsis", label: "更多", menu: UIMenu(children: [UIAction(title: "置顶") { _ in }])),
            .init("detail", symbol: "rectangle.stack", label: "详情") { _ in },
            .init("save", title: "保存") { _ in }
        ])
        let back = try XCTUnwrap(nav.item("back"))
        let more = try XCTUnwrap(nav.item("more"))
        let detail = try XCTUnwrap(nav.item("detail"))
        let save = try XCTUnwrap(nav.item("save"))
        for item in [back, more, detail, save] {
            XCTAssertNil(item.customView)
            XCTAssertEqual(item.width, 0)
            #if compiler(>=6.2)
            if #available(iOS 26, *) {
                XCTAssertFalse(item.hidesSharedBackground)
                XCTAssertTrue(item.sharesBackground)
            }
            #endif
        }
        for icon in [back, more, detail] {
            XCTAssertNotNil(icon.image)
            XCTAssertNil(icon.title)
            #if compiler(>=6.4.1) && !targetEnvironment(macCatalyst)
            if #available(iOS 27.1, *) {
                XCTAssertEqual(icon.axisBehavior, .verticalPreferred)
            }
            #endif
        }
        XCTAssertEqual(more.menu?.children.first?.title, "置顶")
        XCTAssertNil(more.action)
        XCTAssertNotNil(detail.action)
        XCTAssertEqual(save.title, "保存")
        XCTAssertNil(save.image)
        #if compiler(>=6.4.1) && !targetEnvironment(macCatalyst)
        if #available(iOS 27.1, *) {
            XCTAssertEqual(save.axisBehavior, .automatic)
        }
        #endif
    }

    @MainActor
    func testSwitchingContentResetsMenuImageAndAxis() throws {
        let page = UIViewController()
        let nav = HYNavigation(page)
        let menu = UIMenu(children: [UIAction(title: "置顶") { _ in }])
        nav.configure(title: "列表", trailing: [.init("action", symbol: "ellipsis", label: "更多", menu: menu)])
        let item = try XCTUnwrap(nav.item("action"))
        nav.configure(title: "列表", trailing: [.init("action", title: "编辑") { _ in }])
        XCTAssertTrue(nav.item("action") === item)
        XCTAssertNil(item.image)
        XCTAssertNil(item.menu)
        XCTAssertNotNil(item.action)
        XCTAssertEqual(item.title, "编辑")
        #if compiler(>=6.4.1) && !targetEnvironment(macCatalyst)
        if #available(iOS 27.1, *) { XCTAssertEqual(item.axisBehavior, .automatic) }
        #endif
        nav.configure(title: "列表", trailing: [.init("action", symbol: "ellipsis", label: "更多", menu: menu)])
        XCTAssertNil(item.action)
        XCTAssertNil(item.title)
        XCTAssertNotNil(item.menu)
        XCTAssertNotNil(item.image)
    }

    @MainActor
    private func tap(_ item: UIBarButtonItem) throws {
        let action = try XCTUnwrap(item.action)
        let target = try XCTUnwrap(item.target)
        UIControl().sendAction(action, to: target, for: nil)
    }

    @MainActor
    func testLoadingRestoresNativeItemAndLatestEnabledState() throws {
        let page = UIViewController()
        let nav = HYNavigation(page)
        var count = 0
        let save = HYNavigation.Item("save", icon: .done, label: "完成") { _ in count += 1 }
        nav.configure(title: "编辑", trailing: [save])
        let item = try XCTUnwrap(nav.item("save"))
        #if compiler(>=6.2)
        if #available(iOS 26, *) { XCTAssertEqual(item.style, .prominent) }
        #endif
        nav.setLoading(true, for: "save")
        let spinner = try XCTUnwrap(item.customView as? UIActivityIndicatorView)
        nav.configure(title: "提交中", trailing: [save])
        XCTAssertTrue(item === nav.item("save"))
        XCTAssertTrue(item.customView === spinner)
        XCTAssertTrue(spinner.isAnimating)
        XCTAssertEqual(spinner.accessibilityLabel, "完成")
        XCTAssertFalse(item.isEnabled)
        try tap(item)
        XCTAssertEqual(count, 0)
        item.isEnabled = false
        nav.setLoading(false, for: "save")
        XCTAssertNil(item.customView)
        XCTAssertNotNil(item.image)
        XCTAssertFalse(item.isEnabled)
        item.isEnabled = true
        try tap(item)
        XCTAssertEqual(count, 1)
    }

    @MainActor
    func testActionReuseTapIntervalAndRemoval() throws {
        let page = UIViewController()
        let nav = HYNavigation(page)
        var events: [String] = []
        nav.configure(title: "详情", trailing: [
            .init("toggle", title: "编辑") { _ in events.append("old") }
        ])
        let button = try XCTUnwrap(nav.item("toggle"))
        try tap(button)
        nav.configure(title: "详情", trailing: [
            .init("toggle", title: "完成") { _ in events.append("new") }
        ])
        try tap(button)
        XCTAssertEqual(events, ["old"])
        var toggle = HYNavigation.Item("toggle", title: "完成") { _ in events.append("new") }
        toggle.allowsRapidTaps = true
        nav.configure(title: "详情", trailing: [toggle])
        XCTAssertTrue(nav.item("toggle") === button)
        try tap(button)
        nav.configure(title: "详情")
        try tap(button)
        XCTAssertEqual(events, ["old", "new"])
    }

    @MainActor
    func testTransitionSourceTracksMovedAndRemovedItems() async throws {
        let page = UIViewController()
        let window = try await show(page)
        defer { window.isHidden = true }
        let nav = HYNavigation(page)
        var source: HYPresentationSource?
        let detail = HYNavigation.Item("detail", symbol: "rectangle.stack", label: "详情") { source = $0 }
        nav.configure(title: "列表", trailing: [detail])
        let original = try XCTUnwrap(nav.item("detail"))
        try tap(original)
        guard case let .item(resolve) = source else { return XCTFail("缺少栏按钮转场来源") }
        XCTAssertTrue(resolve() === original)
        nav.configure(title: "列表", leading: [detail])
        let moved = try XCTUnwrap(nav.item("detail"))
        XCTAssertTrue(resolve() === moved)
        nav.configure(title: "列表")
        XCTAssertNil(resolve())
    }

    @MainActor
    func testBackOnlyPopsVisiblePage() {
        let root = UIViewController()
        let stack = UINavigationController(rootViewController: root)
        let detail = UIViewController()
        stack.pushViewController(detail, animated: false)
        HYNavigation(root).back(animated: false)
        XCTAssertTrue(stack.topViewController === detail)
        HYNavigation(detail).back(animated: false)
        HYNavigation(root).back(animated: false)
        XCTAssertEqual(stack.viewControllers, [root])
    }
}
