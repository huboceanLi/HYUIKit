import UIKit
import XCTest
@testable import HYUINavigation

final class NavigationTests: XCTestCase {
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
    func testTransitionSourceTracksMovedAndRemovedItems() throws {
        let page = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 466, height: 678))
        window.rootViewController = page
        window.isHidden = false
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
