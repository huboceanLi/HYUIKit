import UIKit
import XCTest
@testable import HYUITabBar
#if DEBUG && canImport(HYGallery)
import Lottie
@testable import HYGallery
#endif

final class TabBarTests: XCTestCase {
    private enum Section: String { case messages, explore }

    private final class Content: UIView, HYTabBarContent {
        private(set) var state: HYTabBarItemState?
        func update(_ state: HYTabBarItemState) { self.state = state }
        override var intrinsicContentSize: CGSize { CGSize(width: 16, height: 10) }
    }

    private final class Page: UIViewController {
        var appearances = 0
        var disappearances = 0
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            appearances += 1
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            disappearances += 1
        }
    }

    @MainActor
    func testLazySelectionCacheAndRelease() throws {
        let tabs = HYTabBarController()
        var builds = 0
        let first = HYTabBarItem(id: Section.messages, title: "消息") { UIViewController() }
        let second = HYTabBarItem(id: Section.explore, title: "发现") {
            builds += 1
            return UIViewController()
        }
        XCTAssertTrue(tabs.setTabs([first, second]))
        tabs.loadViewIfNeeded()
        XCTAssertEqual(tabs.selectedID, "messages")
        XCTAssertTrue(tabs.setBadge(.count(128), for: Section.explore))
        XCTAssertNil(tabs.viewController(for: "explore"))
        XCTAssertEqual(builds, 0)
        XCTAssertTrue(tabs.selectTab(Section.explore))
        let page = try XCTUnwrap(tabs.selectedViewController)
        XCTAssertEqual(tabs.children.count, 1)
        XCTAssertFalse(tabs.releasePage(for: "explore"))
        tabs.selectTab(Section.messages)
        XCTAssertNil(page.parent)
        tabs.selectTab(Section.explore)
        XCTAssertTrue(tabs.selectedViewController === page)
        XCTAssertEqual(builds, 1)
        tabs.selectTab(Section.messages)
        XCTAssertTrue(tabs.releasePage(for: "explore"))
        tabs.selectTab(Section.explore)
        XCTAssertFalse(tabs.selectedViewController === page)
        XCTAssertEqual(builds, 2)
    }

    @MainActor
    func testItemEditsAreAtomicAndKeepSelectionByID() {
        let tabs = HYTabBarController()
        let a = HYTabBarItem(id: "a", title: "甲") { UIViewController() }
        let b = HYTabBarItem(id: "b", title: "乙", badge: .dot) { UIViewController() }
        XCTAssertTrue(tabs.setTabs([a, b], selectedID: "b"))
        let selected = tabs.selectedViewController
        XCTAssertFalse(tabs.setTabs([a, a]))
        XCTAssertFalse(tabs.setTabs([.init(id: "empty", title: "缺少页面")]))
        XCTAssertFalse(tabs.setTabs([a, b], selectedID: "missing"))
        XCTAssertFalse(tabs.insertTab(a))
        XCTAssertFalse(tabs.moveTab("b", to: 2))
        XCTAssertTrue(tabs.moveTab("b", to: 0))
        XCTAssertEqual(tabs.items.map(\.id), ["b", "a"])
        XCTAssertEqual(tabs.items.first?.badge, .dot)
        XCTAssertTrue(selected === tabs.selectedViewController)
        XCTAssertTrue(tabs.replaceTab(.init(id: "b", title: "替换") { UIViewController() }))
        XCTAssertFalse(selected === tabs.selectedViewController)
        XCTAssertTrue(tabs.removeTab("b"))
        XCTAssertEqual(tabs.selectedID, "a")
        XCTAssertNil(tabs.viewController(for: "b"))
        XCTAssertTrue(tabs.removeTab("a"))
        XCTAssertNil(tabs.selectedViewController)
        XCTAssertTrue(tabs.tabBar.isHidden)
        XCTAssertTrue(tabs.insertTab(b))
        XCTAssertFalse(tabs.tabBar.isHidden)
    }

    @MainActor
    func testFactoryCannotStealPageOrAliasAnotherTab() {
        let tabs = HYTabBarController()
        let page = UIViewController()
        tabs.setTabs([.init(id: "first", title: "甲") { page }, .init(id: "second", title: "乙") { page }])
        XCTAssertFalse(tabs.selectTab("second"))
        XCTAssertEqual(tabs.selectedID, "first")
        XCTAssertTrue(page.parent === tabs)
        XCTAssertNil(tabs.viewController(for: "second"))
        let other = HYTabBarItem(id: "other", title: "其他") { UIViewController() }
        tabs.insertTab(other)
        tabs.selectTab("other")
        let container = UIViewController()
        container.addChild(page)
        page.didMove(toParent: container)
        XCTAssertFalse(tabs.selectTab("first"))
        XCTAssertTrue(page.parent === container)
        XCTAssertEqual(tabs.selectedID, "other")
    }

    @MainActor
    func testAdjacentSelectionSkipsActionsAndDisabledPages() {
        let tabs = HYTabBarController()
        var action = HYTabBarItem(id: "action", title: "新增")
        action.isAction = true
        var disabled = HYTabBarItem(id: "disabled", title: "关闭") { UIViewController() }
        disabled.isEnabled = false
        tabs.setTabs([.init(id: "first", title: "甲") { UIViewController() }, action, disabled,
                      .init(id: "last", title: "乙") { UIViewController() }])
        XCTAssertFalse(tabs.allowsPageSwipe)
        tabs.selectAdjacent(forward: true)
        XCTAssertEqual(tabs.selectedID, "last")
        tabs.selectAdjacent(forward: true)
        XCTAssertEqual(tabs.selectedID, "last")
        tabs.selectAdjacent(forward: false)
        XCTAssertEqual(tabs.selectedID, "first")
    }

    @MainActor
    func testStandaloneActionsVetoAndGestureDispatch() {
        let bar = HYTabBar(frame: .zero)
        var action = HYTabBarItem(id: "compose", title: "新增")
        action.isAction = true
        var disabled = HYTabBarItem(id: "disabled", title: "禁用")
        disabled.isEnabled = false
        bar.setItems([.init(id: "one", title: "甲"), .init(id: "two", title: "乙"), action, disabled])
        var events: [HYTabBar.Event] = []
        bar.onEvent = { event, _ in events.append(event) }
        bar.shouldSelect = { $0.id != "two" }
        XCTAssertFalse(bar.selectTab("disabled"))
        XCTAssertFalse(bar.selectTab("two"))
        XCTAssertTrue(events.isEmpty)
        bar.shouldSelect = nil
        bar.selectTab("compose")
        XCTAssertEqual(bar.selectedID, "one")
        bar.selectTab("two")
        bar.selectTab("two")
        bar.activate("two", userTap: true)
        bar.activate("two", userTap: true)
        bar.longPress("one")
        XCTAssertEqual(events, [.didTapAction, .willSelect, .didSelect, .didReselect, .didDoubleTap, .didLongPress])
        XCTAssertEqual(bar.selectedID, "two")
    }

    @MainActor
    func testCustomContentBadgeAndDesignUpdatesPreserveIdentity() throws {
        let context = HYDesignContext()
        let bar = HYTabBar(frame: CGRect(x: 0, y: 0, width: 340, height: 52))
        bar.hyDesignContext = context
        let content = Content(), badge = Content()
        var item = HYTabBarItem(id: "mail", title: "邮件")
        item.customView = { content }
        item.customBadgeView = { badge }
        bar.setItems([item, .init(id: "other", title: "设置")])
        let control = try XCTUnwrap(content.superview)
        let original = try XCTUnwrap(content.state?.font.pointSize)
        XCTAssertTrue(badge.isHidden)
        bar.setBadge(.count(128), for: "mail")
        XCTAssertEqual(badge.state?.badge, .count(128))
        XCTAssertTrue(control.accessibilityValue?.contains("128") == true)
        XCTAssertFalse(badge.isHidden)
        context.update {
            $0.localization = .init("ar", strings: ["邮件": "البريد"], direction: .rightToLeft)
            $0.fontScale = 1.5
        }
        bar.layoutIfNeeded()
        XCTAssertEqual(content.state?.title, "البريد")
        XCTAssertGreaterThan(try XCTUnwrap(content.state?.font.pointSize), original)
        XCTAssertTrue(content.superview === control)
        XCTAssertGreaterThan(control.frame.midX, bar.surface.bounds.midX)
        XCTAssertEqual(bar.surface.selection.center.x, control.center.x, accuracy: 0.5)
        XCTAssertEqual(bar.selectedID, "mail")
        bar.selectTab("other")
        XCTAssertEqual(content.state?.isSelected, false)
        bar.setBadge(.count(0), for: "mail")
        XCTAssertTrue(badge.isHidden)
        XCTAssertNil(control.accessibilityValue)
    }

    @MainActor
    func testFloatingBarLayoutAndSelection() throws {
        let bar = HYTabBar(frame: .zero)
        var action = HYTabBarItem(id: "more", title: "更多")
        action.isAction = true
        bar.setItems([.init(id: "first", title: "甲"), action, .init(id: "last", title: "乙")])
        let size = bar.sizeThatFits(CGSize(width: 390, height: CGFloat.greatestFiniteMagnitude))
        XCTAssertEqual(size.height, 91)
        bar.frame = CGRect(origin: .zero, size: size)
        bar.layoutIfNeeded()
        let surface = bar.surface
        XCTAssertEqual(surface.frame, CGRect(x: 21, y: 8, width: 348, height: 62))
        let edge = try XCTUnwrap(bar.subviews.compactMap { $0 as? HYTabBarEdgeView }.first)
        let mask = try XCTUnwrap(edge.layer.mask as? CAGradientLayer)
        XCTAssertEqual(edge.frame, bar.bounds)
        XCTAssertEqual(mask.endPoint.y * edge.bounds.height, 40, accuracy: 0.01)
        XCTAssertFalse(bar.point(inside: CGPoint(x: 195, y: 4), with: nil))
        XCTAssertFalse(bar.point(inside: CGPoint(x: 22, y: 9), with: nil))
        XCTAssertTrue(bar.point(inside: surface.center, with: nil))
        let original = surface.selection.frame
        XCTAssertEqual(original.height, 54)
        XCTAssertTrue(bar.selectTab("more"))
        XCTAssertEqual(surface.selection.frame, original)
        bar.shouldSelect = { _ in false }
        XCTAssertFalse(bar.selectTab("last"))
        XCTAssertEqual(surface.selection.frame, original)
        bar.shouldSelect = nil
        XCTAssertTrue(bar.selectTab("last"))
        XCTAssertEqual(surface.selection.frame.midX, surface.bounds.width - original.midX, accuracy: 0.5)
        bar.frame.size.width = 1024
        bar.layoutIfNeeded()
        XCTAssertEqual(surface.bounds.width, 500)
        XCTAssertEqual(surface.center.x, bar.bounds.midX)
        bar.setItems([])
        XCTAssertTrue(surface.isHidden)
        XCTAssertTrue(edge.isHidden)
        XCTAssertFalse(bar.point(inside: surface.center, with: nil))
    }

    func testLensMotionKeepsShortPressAndSettlesAfterReversal() {
        var motion = HYTabBarLensMotion()
        let start = CGRect(x: 4, y: 4, width: 72, height: 54)
        let end = start.offsetBy(dx: 144, dy: 0)
        motion.reset(to: start)
        motion.press(end, at: 1)
        motion.settle(on: end, at: 1.03, cancelled: false)
        XCTAssertTrue(motion.isRaised(at: 1.20))
        XCTAssertFalse(motion.isRaised(at: 1.23))
        motion.advance(to: 1.12)
        XCTAssertGreaterThan(motion.frame.height, start.height)
        motion.press(start, at: 1.13)
        motion.drag(to: 110, at: 1.16)
        motion.advance(to: 1.18)
        XCTAssertGreaterThan(motion.stretch, 0)
        motion.drag(to: 70, at: 1.19)
        XCTAssertEqual(motion.centerX, 70)
        motion.settle(on: start, at: 1.2, cancelled: true)
        XCTAssertFalse(motion.isRaised(at: 1.2))
        for step in 1...120 { motion.advance(to: 1.2 + Double(step) / 60) }
        XCTAssertEqual(motion.frame, start)
    }

    @MainActor
    func testPreviewMasksAndDragCommit() throws {
        let bar = HYTabBar(frame: CGRect(x: 0, y: 0, width: 390, height: 91))
        var first = HYTabBarItem(id: "first", title: "甲", image: UIImage(systemName: "star"))
        first.style.normalColor = .black
        first.style.selectedColor = .purple
        bar.setItems([first, .init(id: "last", title: "乙")])
        bar.layoutIfNeeded()
        let lens = bar.surface.lens
        let idle = try XCTUnwrap(lens.normal.subviews.first as? HYTabBarItemFace)
        let active = try XCTUnwrap(lens.highlighted.subviews.first as? HYTabBarItemFace)
        XCTAssertEqual(idle.icon.tintColor, UIColor.black)
        XCTAssertEqual(active.icon.tintColor, UIColor.purple)
        XCTAssertTrue(lens.accessibilityElementsHidden)
        var events: [HYTabBar.Event] = []
        bar.onEvent = { event, _ in events.append(event) }
        let start = idle.center
        let end = try XCTUnwrap(lens.normal.subviews.last).center
        let offset: CGFloat = 9
        let halfway = CGPoint(x: (start.x + end.x) / 2, y: start.y)
        bar.beginPreview(at: CGPoint(x: start.x + offset, y: start.y))
        bar.movePreview(to: CGPoint(x: halfway.x + offset, y: halfway.y))
        XCTAssertEqual(lens.selection.center.x, halfway.x, accuracy: 0.01)
        let hole = try XCTUnwrap((lens.normal.layer.mask as? CAShapeLayer)?.path)
        let reveal = try XCTUnwrap((lens.highlighted.layer.mask as? CAShapeLayer)?.path)
        for point in [start, halfway, end] {
            XCTAssertNotEqual(hole.contains(point, using: .evenOdd), reveal.contains(point))
        }
        XCTAssertTrue(reveal.contains(halfway))
        XCTAssertTrue(events.isEmpty)
        XCTAssertEqual(bar.selectedID, "first")
        bar.endPreview(at: end)
        XCTAssertEqual(bar.selectedID, "last")
        XCTAssertEqual(events, [.willSelect, .didSelect])
        XCTAssertEqual(lens.selection.center.x, end.x, accuracy: 0.01)
    }

    @MainActor
    func testInvalidDragAndNavigationReturnToCommittedItem() throws {
        let bar = HYTabBar(frame: CGRect(x: 0, y: 0, width: 390, height: 91))
        var action = HYTabBarItem(id: "add", title: "添加")
        action.isAction = true
        var disabled = HYTabBarItem(id: "off", title: "禁用")
        disabled.isEnabled = false
        bar.setItems([.init(id: "first", title: "甲"), action, disabled, .init(id: "last", title: "乙")])
        bar.layoutIfNeeded()
        let points = bar.surface.lens.normal.subviews.map(\.center)
        XCTAssertEqual(points.count, 4)
        let start = try XCTUnwrap(points.first)
        let last = try XCTUnwrap(points.last)
        bar.onEvent = { _, _ in XCTFail("取消或拦截时不应提交选择") }
        bar.shouldSelect = { _ in false }
        for target in points.dropFirst() {
            bar.beginPreview(at: start)
            bar.movePreview(to: target)
            bar.endPreview(at: target)
            XCTAssertEqual(bar.surface.selection.center.x, start.x, accuracy: 0.01)
        }
        bar.shouldSelect = nil
        bar.beginPreview(at: start)
        bar.movePreview(to: last)
        bar.cancelInteraction()
        bar.endPreview(at: last)
        XCTAssertEqual(bar.selectedID, "first")
        XCTAssertEqual(bar.surface.selection.center.x, start.x, accuracy: 0.01)
    }

    @MainActor
    func testGlassAndBlurFollowDesignWithoutReplacingItems() throws {
        let design = try HYDesign.defaults()
        let context = HYDesignContext(design: design)
        let bar = HYTabBar(frame: .zero)
        bar.hyDesignContext = context
        bar.setItems([.init(id: "mail", title: "邮件")])
        let effect = bar.surface.effectView
        let control = try XCTUnwrap(effect.contentView.subviews.first { $0 is HYTabBarItemView })
        if !UIAccessibility.isReduceTransparencyEnabled {
            #if compiler(>=6.2)
            if #available(iOS 26, *) {
                XCTAssertTrue(try XCTUnwrap(effect.effect as? UIGlassEffect).isInteractive)
            } else {
                XCTAssertTrue(effect.effect is UIBlurEffect)
            }
            #else
            XCTAssertTrue(effect.effect is UIBlurEffect)
            #endif
            let blur = try design.applying(overrides: Data(#"{"theme":{"material":"blur"}}"#.utf8))
            context.update { $0.theme = blur }
            XCTAssertTrue(effect.effect is UIBlurEffect)
        }
        let solid = try design.applying(overrides: Data(#"{"theme":{"material":"solid"}}"#.utf8))
        context.update { $0.theme = solid }
        XCTAssertNil(effect.effect)
        XCTAssertTrue(control.superview === effect.contentView)
        XCTAssertEqual(bar.selectedID, "mail")
    }

    @MainActor
    func testFloatingBarExternalConstraintsMatchFrameLayout() {
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 360, height: 200))
        let bar = HYTabBar(frame: .zero)
        host.addSubview(bar)
        bar.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: host.bottomAnchor)
        ])
        bar.setItems([.init(id: "first", title: "甲")])
        bar.configuration.height = 70
        host.layoutIfNeeded()
        XCTAssertEqual(bar.frame, CGRect(x: 0, y: 101, width: 360, height: 99))
        XCTAssertEqual(bar.surface.frame, CGRect(x: 21, y: 8, width: 318, height: 70))
        XCTAssertFalse(bar.translatesAutoresizingMaskIntoConstraints)
    }

    @MainActor
    func testBadgeLimitAndTextDoNotChangeSelectionOrAccessibilityCount() throws {
        let bar = HYTabBar(frame: CGRect(x: 0, y: 0, width: 320, height: 52))
        var style = HYTabBarBadgeStyle()
        style.maximumCount = 9
        bar.configuration.badgeStyle = style
        bar.setItems([.init(id: "first", title: "甲"), .init(id: "mail", title: "邮件")])
        let control = try XCTUnwrap(bar.surface.effectView.contentView.subviews.compactMap { $0 as? HYTabBarItemView }.last)
        bar.setBadge(.count(120), for: "mail", animated: false)
        let bubble = try XCTUnwrap(control.subviews.compactMap { $0 as? UILabel }.first { $0.text == "9+" })
        XCTAssertFalse(bubble.isHidden)
        XCTAssertTrue(control.accessibilityValue?.contains("120") == true)
        bar.setBadge(.text("NEW"), for: "mail")
        XCTAssertEqual(bubble.text, "NEW")
        bar.setBadge(.text(""), for: "mail")
        XCTAssertTrue(bubble.isHidden)
        XCTAssertNil(control.accessibilityValue)
        XCTAssertFalse(bar.setBadge(.dot, for: "missing"))
        XCTAssertEqual(bar.selectedID, "first")
    }

    @MainActor
    func testStaticIconAnimationAndInvalidJSONFallback() throws {
        let bar = HYTabBar(frame: CGRect(x: 0, y: 0, width: 320, height: 52))
        let image = UIImage(systemName: "safari")
        let data = try Data(contentsOf: XCTUnwrap(Bundle.main.url(forResource: "TabCompass", withExtension: "json")))
        bar.setItems([
            .init(id: "static", title: "静态", image: image),
            .init(id: "named", title: "动画", image: image, animation: .named("TabCompass.json")),
            .init(id: "data", title: "数据", animation: .data(data)),
            .init(id: "messages", title: "聊天", animation: .named("TabChat")),
            .init(id: "settings", title: "设置", animation: .named("TabSettings")),
            .init(id: "invalid", title: "回退", image: image, animation: .data(Data("bad".utf8)))
        ])
        let controls = bar.surface.effectView.contentView.subviews.compactMap { $0 as? HYTabBarItemView }
        XCTAssertEqual(controls.filter(\.hasAnimation).map(\.id), ["named", "data", "messages", "settings"])
        bar.selectTab("invalid")
        let icon = try XCTUnwrap(controls.last?.highlightedFace.icon)
        XCTAssertFalse(icon.isHidden)
        XCTAssertNotNil(icon.image)
    }

    #if DEBUG && canImport(HYGallery)
    /// 连同底栏下方的列表一起截图，检查玻璃采样、渐变和最后一行的避让。
    @MainActor
    func testGalleryFloatingBarOverScrollingContent() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let tabs = TabBarGallery(settings: try GallerySettings(session: scene.session))
        let window = UIWindow(windowScene: scene)
        window.rootViewController = HYNavigationController(rootViewController: tabs)
        window.isHidden = false
        defer { window.isHidden = true }
        try await waitUntil { tabs.canSwitchPages && tabs.tabBar.window === window }
        let scope = try XCTUnwrap(tabs.view.hyDesignContext)
        let page = try XCTUnwrap(tabs.selectedViewController)
        let scroll = try XCTUnwrap(page.view.subviews.compactMap { $0 as? UIScrollView }.first)
        let defaults = try HYDesign.defaults()
        let blur = try defaults.applying(overrides: Data(#"{"theme":{"material":"blur"}}"#.utf8))
        for (name, design, style) in [("light", defaults, HYDesign.Scheme.light),
                                      ("dark", defaults, .dark), ("blur", blur, .light)] {
            scope.update {
                $0.theme = design
                $0.appearance = style
            }
            window.layoutIfNeeded()
            let surface = tabs.tabBar.surface
            XCTAssertEqual(surface.traitCollection.userInterfaceStyle, style == .dark ? .dark : .light)
            if UIAccessibility.isReduceTransparencyEnabled {
                XCTAssertNil(surface.effectView.effect)
            } else if name == "blur" {
                XCTAssertTrue(surface.effectView.effect is UIBlurEffect)
            } else {
                #if compiler(>=6.2)
                if #available(iOS 26, *) {
                    XCTAssertTrue(surface.effectView.effect is UIGlassEffect)
                }
                #endif
            }
            let top = surface.convert(surface.bounds, to: window).minY
            XCTAssertEqual(scroll.convert(scroll.bounds, to: window).maxY, window.bounds.maxY, accuracy: 1)
            XCTAssertEqual(window.bounds.maxY - scroll.adjustedContentInset.bottom, top, accuracy: 1)
            let bottom = max(-scroll.adjustedContentInset.top,
                             scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
            scroll.contentOffset.y = bottom
            window.layoutIfNeeded()
            XCTAssertLessThanOrEqual(scroll.convert(CGPoint(x: 0, y: scroll.contentSize.height), to: window).y,
                                     top + 1)
            if name != "dark" { scroll.contentOffset.y = -scroll.adjustedContentInset.top }
            // 给系统一次合成背景材质的机会，截图仅包含当前示例窗口底部。
            try await Task.sleep(nanoseconds: 300_000_000)
            let area = CGRect(x: 0, y: window.bounds.maxY - 210, width: window.bounds.width, height: 210)
            let image = UIGraphicsImageRenderer(bounds: area).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            let attachment = XCTAttachment(image: image)
            attachment.name = "TabBar-page-" + name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    /// 从真实示例窗口采集抬起、跨图标裁切和回落三个状态，检查预览期间页面保持不变。
    @MainActor
    func testGalleryLiftAndDragAcrossItems() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let tabs = TabBarGallery(settings: try GallerySettings(session: scene.session))
        let window = UIWindow(windowScene: scene)
        window.rootViewController = HYNavigationController(rootViewController: tabs)
        window.isHidden = false
        defer { window.isHidden = true }
        let bar = tabs.tabBar
        try await waitUntil { tabs.canSwitchPages && bar.window === window }
        window.layoutIfNeeded()
        let lens = bar.surface.lens
        let original = lens.selection.bounds.size
        let start = try XCTUnwrap(lens.normal.subviews.first).center
        let end = try XCTUnwrap(lens.normal.subviews.last).center
        bar.beginPreview(at: start)
        if !UIAccessibility.isReduceMotionEnabled && UIView.areAnimationsEnabled &&
            bar.hyResolvedDesignContext.snapshot.design.animation.enabled {
            try await waitUntil { lens.selection.bounds.height > original.height + 2 }
            captureTabBar(bar, name: "raised")
        }
        bar.movePreview(to: CGPoint(x: start.x + (end.x - start.x) * 0.125, y: start.y))
        captureTabBar(bar, name: "crossing")
        XCTAssertEqual(tabs.selectedID, "messages")
        XCTAssertNil(tabs.viewController(for: "settings"))
        bar.movePreview(to: end)
        bar.endPreview(at: end)
        XCTAssertEqual(tabs.selectedID, "settings")
        try await waitUntil {
            abs(lens.selection.center.x - end.x) < 0.1 && lens.selection.bounds.size == original
        }
        captureTabBar(bar, name: "settled")
    }

    /// 在实际示例的窗口中检查播放，而非仅验证 JSON 能否解析。
    @MainActor
    func testGalleryChatAndSettingsAnimationPlayback() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let settings = try GallerySettings(session: scene.session)
        let tabs = TabBarGallery(settings: settings)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = HYNavigationController(rootViewController: tabs)
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        try await waitUntil { tabs.canSwitchPages && tabs.tabBar.window === window }
        let controls = tabs.tabBar.surface.effectView.contentView.subviews.compactMap { $0 as? HYTabBarItemView }
        let motion = !UIAccessibility.isReduceMotionEnabled && UIView.areAnimationsEnabled &&
            tabs.tabBar.hyResolvedDesignContext.snapshot.design.animation.enabled
        XCTAssertEqual(tabs.selectedID, "messages")
        for (index, id) in ["settings", "messages", "settings", "messages"].enumerated() {
            let control = try XCTUnwrap(controls.first { $0.id == id })
            let animation = try XCTUnwrap(control.highlightedFace.animation)
            let normal = try XCTUnwrap(control.normal.animation)
            XCTAssertFalse(normal.isHidden)
            XCTAssertFalse(control.isSelected)
            control.sendActions(for: .touchUpInside)
            XCTAssertEqual(tabs.selectedID, id)
            XCTAssertFalse(animation.isHidden)
            XCTAssertFalse(animation.bounds.isEmpty)
            if motion {
                try await waitUntil {
                    let progress = animation.realtimeAnimationProgress
                    return animation.isAnimationPlaying && progress > 0.15 && progress < 1
                }
                if index < 2 { captureTabBar(tabs.tabBar, name: id + "-playing") }
                try await waitUntil { !animation.isAnimationPlaying }
            }
            XCTAssertFalse(animation.isAnimationPlaying)
            XCTAssertEqual(animation.currentProgress, 1, accuracy: 0.01)
            try await waitUntil { !normal.isAnimationPlaying }
            XCTAssertEqual(normal.currentProgress, 1, accuracy: 0.01)
            if index >= 2 { captureTabBar(tabs.tabBar, name: id + "-finished") }
        }
    }

    @MainActor
    private func captureTabBar(_ bar: HYTabBar, name: String) {
        let image = UIGraphicsImageRenderer(bounds: bar.bounds).image { _ in
            bar.drawHierarchy(in: bar.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = "TabBar-" + name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func waitUntil(file: StaticString = #filePath, line: UInt = #line,
                           _ condition: () -> Bool) async throws {
        let deadline = CACurrentMediaTime() + 3
        while CACurrentMediaTime() < deadline {
            if condition() { return }
            try await Task.sleep(nanoseconds: 16_000_000)
        }
        XCTFail("等待底栏展示或动画进度超时", file: file, line: line)
    }
    #endif

    private final class TabHost: HYTabBarController {
        var onFirstAppearance: (() -> Void)?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            onFirstAppearance?()
            onFirstAppearance = nil
        }
    }

    @MainActor
    func testAppearanceNavigationAndBarHeight() async throws {
        let first = Page(), second = Page()
        HYNavigation(first).configure(title: "甲")
        HYNavigation(second).configure(title: "乙")
        let tabs = TabHost()
        let appeared = expectation(description: "等待底栏容器完成首次展示")
        tabs.onFirstAppearance = { appeared.fulfill() }
        tabs.setTabs([.init(id: "a", title: "甲") { first }, .init(id: "b", title: "乙") { second }])
        first.additionalSafeAreaInsets.bottom = 7
        tabs.tabBar.configuration.height = 60
        let stack = HYNavigationController(rootViewController: tabs)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = stack
        window.isHidden = false
        defer { window.isHidden = true }
        // 完成布局时容器仍可能处于入场期间，此时禁止切换子页面。
        await fulfillment(of: [appeared], timeout: 3)
        window.layoutIfNeeded()
        XCTAssertEqual(first.appearances, 1)
        XCTAssertEqual(tabs.navigationItem.title, "甲")
        let capsule = tabs.tabBar.surface
        let capsuleTop = capsule.convert(capsule.bounds, to: tabs.view).minY
        let overlap = tabs.view.safeAreaLayoutGuide.layoutFrame.maxY - capsuleTop
        XCTAssertEqual(capsule.bounds.height, tabs.tabBar.contentHeight, accuracy: 1)
        XCTAssertEqual(first.view.bounds.size, tabs.view.bounds.size)
        XCTAssertEqual(first.additionalSafeAreaInsets.bottom, 7 + overlap, accuracy: 1)
        XCTAssertTrue(tabs.selectTab("b"))
        XCTAssertEqual(first.disappearances, 1)
        XCTAssertEqual(first.additionalSafeAreaInsets.bottom, 7, accuracy: 1)
        XCTAssertEqual(second.additionalSafeAreaInsets.bottom, overlap, accuracy: 1)
        XCTAssertEqual(second.appearances, 1)
        XCTAssertEqual(tabs.navigationItem.title, "乙")
        XCTAssertTrue(tabs.activeNavigationChild === second)
        HYNavigation(first).configure(title: "后台更新")
        XCTAssertEqual(tabs.navigationItem.title, "乙")
        XCTAssertTrue(tabs.selectTab("a"))
        XCTAssertEqual(first.appearances, 2)
        XCTAssertEqual(second.disappearances, 1)
        XCTAssertEqual(tabs.navigationItem.title, "后台更新")
    }
}
