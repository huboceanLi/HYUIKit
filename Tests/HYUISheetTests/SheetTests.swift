import UIKit
import XCTest
import HYUISheet
@testable import HYUIOverlay

private final class SheetHost: UIViewController {
    var captured: UIViewController?
    override func present(_ controller: UIViewController, animated: Bool, completion: (() -> Void)? = nil) {
        captured = controller
        completion?()
    }
}

private final class PresentationHost: UIViewController {
    var didPresent: (() -> Void)?
    override func present(_ controller: UIViewController, animated: Bool, completion: (() -> Void)? = nil) {
        super.present(controller, animated: animated) { [weak self] in
            completion?()
            self?.didPresent?()
        }
    }
}

final class SheetTests: XCTestCase {
    @MainActor
    private func host(_ window: UIWindow) -> SheetHost {
        let page = SheetHost()
        window.rootViewController = page
        window.addSubview(page.view)
        return page
    }

    @MainActor
    private func find<T: UIView>(_ id: String, in root: UIView, as type: T.Type) throws -> T {
        var views = [root]
        while let view = views.popLast() {
            if view.accessibilityIdentifier == id, let match = view as? T { return match }
            views.append(contentsOf: view.subviews)
        }
        return try XCTUnwrap(nil as T?, "缺少 \(id)")
    }

    @MainActor
    func testSystemSheetRespectsControllerScope() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let page = host(window)
        let controller = UIViewController()
        let own = HYDesignContext()
        controller.view.hyDesignContext = own
        XCTAssertTrue(HYSheet.show(from: page, controller: controller))
        XCTAssertTrue(controller.view.hyResolvedDesignContext === own)
    }

    @MainActor
    func testSystemSheetCarriesHostEnvironmentIntoCustomContent() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let page = host(window)
        let context = HYDesignContext(localization: .init("en", strings: ["确认": "OK"]))
        page.view.hyDesignContext = context
        let label = UILabel()
        XCTAssertTrue(HYSheet.show(from: page, content: label))
        let sheet = try XCTUnwrap(page.captured)
        XCTAssertEqual(label.hyResolvedDesignContext.snapshot.text("确认"), "OK")
        context.update { $0.appearance = .dark }
        XCTAssertEqual(sheet.view.overrideUserInterfaceStyle, .dark)
        page.view.hyDesignContext = HYDesignContext(localization: .init("fr", strings: ["确认": "Valider"]))
        XCTAssertEqual(label.hyResolvedDesignContext.snapshot.text("确认"), "Valider")
    }

    @MainActor
    func testDynamicSheetKeepsContentAndUpdatesActions() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let page = host(window)
        let context = HYDesignContext()
        let input = UITextField()
        input.text = "未提交"
        let card = try XCTUnwrap(HYSheet.actions(from: page, context: context, title: "标题", content: input,
                                                actions: [HYAction("关闭", role: .cancel)]))
        let button = try find("HYOverlay.action.0", in: card.view, as: UIButton.self)
        context.update {
            $0.appearance = .dark
            $0.localization = .init("ar", strings: ["关闭": "إغلاق"])
        }
        XCTAssertTrue(input.isDescendant(of: card.view))
        XCTAssertEqual(input.text, "未提交")
        XCTAssertEqual(button.configuration?.title, "إغلاق")
        XCTAssertEqual(card.view.overrideUserInterfaceStyle, .dark)
        XCTAssertEqual(card.view.semanticContentAttribute, .forceRightToLeft)
    }

    func testPanelGeometryUsesAvailableWidthAndSeparateCorners() {
        func panel(_ w: CGFloat, _ h: CGFloat, _ idiom: UIUserInterfaceIdiom = .phone,
                   _ style: HYSheetPanelStyle = .standard, insets: UIEdgeInsets = .zero,
                   room: CGRect? = nil) -> SheetGeometry {
            let rect = CGRect(x: 0, y: 0, width: w, height: h)
            let safe = rect.inset(by: insets)
            return SheetGeometry(bounds: rect, safe: safe, room: room ?? safe, screen: rect.size,
                                 scale: 3, idiom: idiom, style: style, topRadius: 38)
        }
        let phone = panel(440, 956, insets: .init(top: 60, left: 0, bottom: 20, right: 0))
        XCTAssertEqual(phone.width, 420)
        XCTAssertEqual(phone.top, 38)
        XCTAssertEqual(phone.bottomRight, 60)
        XCTAssertEqual(phone.bottomInset, 20)
        let keyboard = panel(852, 393, insets: .init(top: 0, left: 52, bottom: 20, right: 52),
                             room: CGRect(x: 52, y: 0, width: 748, height: 200))
        XCTAssertEqual(keyboard.width, 728)
        XCTAssertEqual(keyboard.bottomInset, 0)
        XCTAssertEqual(keyboard.bottomLeft, 53)
        XCTAssertEqual(panel(1024, 768, .pad).width, 1004)
        let selection = panel(1024, 768, .pad, .selection)
        XCTAssertEqual(selection.width, 653)
        XCTAssertTrue(selection.followsWindow)
        XCTAssertEqual(panel(480, 768, .pad, .selection).width, 460)
        let outer = panel(466, 678)
        XCTAssertEqual([outer.top, outer.bottomLeft, outer.bottomRight], [40, 8, 48])
        let inner = panel(951, 669, insets: .init(top: 0, left: 52, bottom: 0, right: 52))
        XCTAssertEqual([inner.top, inner.bottomLeft, inner.bottomRight], [48, 48, 48])
        XCTAssertEqual(inner.width, 653)
        XCTAssertEqual(panel(669, 951).width, 649)
        let folded = panel(669, 951, room: CGRect(x: 350, y: 0, width: 319, height: 951))
        XCTAssertEqual(folded.width, 299)
    }

    @MainActor
    func testCustomPanelFitsContentAndReleasesItAfterBackdrop() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let page = PresentationHost()
        let presented = expectation(description: "等待面板挂载到窗口")
        page.didPresent = { presented.fulfill() }
        window.rootViewController = page
        window.isHidden = false
        defer { window.isHidden = true }
        let content = UIView()
        let height = content.heightAnchor.constraint(equalToConstant: 130)
        height.isActive = true
        let closed = expectation(description: "点遮罩后归还内容")
        let card = try XCTUnwrap(HYSheet.custom(from: page, content: content) { reason in
            guard case .backdrop = reason else { return XCTFail("错误关闭原因") }
            XCTAssertNil(content.superview)
            closed.fulfill()
        })
        await fulfillment(of: [presented], timeout: 3)
        card.view.layoutIfNeeded()
        let surface = try find("HYSheet.surface", in: card.view, as: UIVisualEffectView.self)
        XCTAssertEqual(surface.bounds.width, content.bounds.width, accuracy: 0.5)
        XCTAssertEqual(surface.convert(surface.bounds, to: card.view).maxY, card.view.bounds.maxY - 8, accuracy: 1)
        XCTAssertEqual(surface.bounds.height, 130 + card.view.safeAreaInsets.bottom, accuracy: 1)
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            XCTAssertEqual(surface.cornerConfiguration, surface.superview?.cornerConfiguration)
        }
        #endif
        height.constant = 180
        card.invalidateContentLayout()
        card.view.layoutIfNeeded()
        XCTAssertEqual(surface.bounds.height, 180 + card.view.safeAreaInsets.bottom, accuracy: 1)
        height.constant = 3000
        card.invalidateContentLayout()
        card.view.layoutIfNeeded()
        let scroll = try XCTUnwrap(content.superview?.superview as? UIScrollView)
        XCTAssertGreaterThan(scroll.contentSize.height, scroll.bounds.height)
        let dim = try find("HYOverlay.backdrop", in: card.view, as: UIControl.self)
        dim.sendActions(for: .touchUpInside)
        card.close()
        await fulfillment(of: [closed], timeout: 3)
        XCTAssertNil(page.presentedViewController)
    }

    @MainActor
    func testCustomPanelEscapeAndOwnership() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let page = host(window)
        let content = UILabel()
        content.text = "内容"
        let card = try XCTUnwrap(HYSheet.custom(from: page, content: content, dismissOnBackdrop: false))
        let dim = try find("HYOverlay.backdrop", in: card.view, as: UIControl.self)
        XCTAssertFalse(dim.allControlEvents.contains(.touchUpInside))
        XCTAssertFalse(card.accessibilityPerformEscape())
        XCTAssertNil(HYSheet.custom(from: page, content: content))
        let other = try XCTUnwrap(HYSheet.custom(from: page, content: UILabel(), style: .selection))
        XCTAssertTrue(other.accessibilityPerformEscape())
    }

    @MainActor
    func testInvalidRequestsLeaveContentAlone() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let page = host(window)
        let field = UITextField()
        page.view.addSubview(field)
        XCTAssertNil(HYSheet.actions(from: page, actions: []))
        XCTAssertNil(HYSheet.actions(from: page, content: field, actions: [HYAction("确认")]))
        XCTAssertNil(HYSheet.picker(from: page, content: field, cancelTitle: "关闭", confirmTitle: "保存", submit: { nil }))
        XCTAssertFalse(HYSheet.show(from: page, content: window))
        XCTAssertFalse(HYSheet.show(from: page, controller: page))
        XCTAssertTrue(field.superview === page.view)
        XCTAssertNil(page.captured)
    }

    @MainActor
    func testScrollKeepsCancelOutsideAndUsesSourceIndices() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 650))
        let page = host(window)
        let items = [HYAction("取消", role: .cancel)] + (1...22).map { HYAction("选项 \($0)") }
        let card = try XCTUnwrap(HYSheet.actions(from: page, title: "列表", actions: items))
        card.setActionEnabled(false, at: 1)
        // 宿主拦截了 present，显式完成入场后测量最终布局。
        page.addChild(card)
        card.view.frame = page.view.bounds
        card.beginAppearanceTransition(true, animated: false)
        page.view.addSubview(card.view)
        card.didMove(toParent: page)
        card.view.layoutIfNeeded()
        card.endAppearanceTransition()
        card.view.layoutIfNeeded()
        let body = try find("HYSheet.body", in: card.view, as: UIScrollView.self)
        let cancel = try find("HYOverlay.action.0", in: card.view, as: UIButton.self)
        let first = try find("HYOverlay.action.1", in: card.view, as: UIButton.self)
        XCTAssertFalse(first.isEnabled)
        XCTAssertTrue(cancel.isEnabled)
        XCTAssertTrue(first.isDescendant(of: body))
        XCTAssertFalse(cancel.isDescendant(of: body))
        XCTAssertGreaterThan(body.contentSize.height, body.bounds.height)
        XCTAssertGreaterThanOrEqual(cancel.bounds.height, 54)
        let frame = cancel.convert(cancel.bounds, to: card.view)
        XCTAssertGreaterThanOrEqual(frame.minY, body.convert(body.bounds, to: card.view).maxY)
        XCTAssertTrue(card.view.bounds.contains(frame))
    }

    @MainActor
    func testCancelAndBackdropPolicy() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let page = host(window)
        let items = [HYAction("执行"), HYAction("取消", role: .cancel)]
        let card = try XCTUnwrap(HYSheet.actions(from: page, dismissOnBackdrop: false, actions: items))
        let dim = try find("HYOverlay.backdrop", in: card.view, as: UIControl.self)
        XCTAssertFalse(dim.allControlEvents.contains(.touchUpInside))
        let normal = try XCTUnwrap(HYSheet.actions(from: page, actions: items))
        let shade = try find("HYOverlay.backdrop", in: normal.view, as: UIControl.self)
        XCTAssertTrue(shade.allControlEvents.contains(.touchUpInside))
        normal.setActionEnabled(false, at: 1)
        shade.sendActions(for: .touchUpInside)
        XCTAssertFalse(normal.accessibilityPerformEscape())
        normal.setActionEnabled(true, at: 1)
        XCTAssertTrue(normal.accessibilityPerformEscape())
        let required = try XCTUnwrap(HYSheet.actions(from: page, actions: [HYAction("继续")]))
        XCTAssertFalse(required.accessibilityPerformEscape())
        let blocked = try find("HYOverlay.backdrop", in: required.view, as: UIControl.self)
        XCTAssertFalse(blocked.allControlEvents.contains(.touchUpInside))
    }

    @MainActor
    func testPickerFailureKeepsValueAndUnlocksToolbar() async throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let page = host(window)
        let input = UITextField()
        input.text = "周一"
        let submitted = expectation(description: "只提交一次")
        var count = 0
        let card = try XCTUnwrap(HYSheet.picker(from: page, content: input, cancelTitle: "关闭", confirmTitle: "保存", submit: {
            count += 1
            submitted.fulfill()
            return "模拟失败"
        }))
        let bar = try find("HYSheet.toolbar", in: card.view, as: UIView.self)
        let done = try find("HYOverlay.action.0", in: bar, as: UIButton.self)
        let close = try find("HYOverlay.action.1", in: bar, as: UIButton.self)
        let panel = try find("HYSheet.surface", in: card.view, as: UIVisualEffectView.self)
        XCTAssertFalse(bar.isDescendant(of: panel))
        XCTAssertNotNil(close.configuration?.image)
        XCTAssertEqual(close.accessibilityLabel, "关闭")
        done.sendActions(for: .touchUpInside)
        done.sendActions(for: .touchUpInside)
        let ring = try find("HYSheet.loading", in: done, as: UIImageView.self)
        XCTAssertEqual(ring.bounds.width, 18)
        XCTAssertFalse(close.isEnabled)
        XCTAssertFalse(input.isUserInteractionEnabled)
        XCTAssertFalse(card.accessibilityPerformEscape())
        await fulfillment(of: [submitted], timeout: 2)
        XCTAssertEqual(count, 1)
        XCTAssertTrue(done.isEnabled && close.isEnabled && input.isUserInteractionEnabled)
        XCTAssertEqual(input.text, "周一")
        XCTAssertEqual(ring.alpha, 0)
    }

    @MainActor
    func testHostRemovalCancelsTaskAndReturnsContent() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let page = host(window)
        let input = UITextField()
        var closed = 0
        let card = try XCTUnwrap(HYSheet.actions(from: page, content: input, actions: [
            HYAction("提交", behavior: .submit { XCTFail("任务已取消"); return nil })
        ], onClose: { reason in
            if case .hostRemoved = reason { closed += 1 }
        }))
        let item = try find("HYOverlay.action.0", in: card.view, as: UIButton.self)
        item.sendActions(for: .touchUpInside)
        let ring = try find("HYSheet.loading", in: item, as: UIImageView.self)
        XCTAssertEqual(ring.bounds.width, 24)
        card.viewDidDisappear(false)
        card.viewDidDisappear(false)
        XCTAssertEqual(closed, 1)
        XCTAssertNil(input.superview)
        XCTAssertTrue(input.isUserInteractionEnabled)
    }

    @MainActor
    func testPresentationClosesOnceAndReportsOriginalAction() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let page = UIViewController()
        window.rootViewController = page
        window.isHidden = false
        defer { window.isHidden = true }
        let closed = expectation(description: "完成退出动画")
        var results: [Int] = []
        let card = try XCTUnwrap(HYSheet.actions(from: page, title: "操作", actions: [
            HYAction("取消", role: .cancel), HYAction("确定", role: .primary)
        ], onClose: { reason in
            if case .action(let index) = reason { results.append(index) }
            closed.fulfill()
        }))
        let confirm = try find("HYOverlay.action.1", in: card.view, as: UIButton.self)
        XCTAssertTrue(page.presentedViewController === card)
        XCTAssertTrue(card.view.bounds.contains(confirm.convert(confirm.bounds, to: card.view)))
        confirm.sendActions(for: .touchUpInside)
        card.close()
        await fulfillment(of: [closed], timeout: 3)
        XCTAssertEqual(results, [1])
        XCTAssertNil(page.presentedViewController)
    }

    @MainActor
    func testWidePopoverAndHiddenAnchorFallback() throws {
        guard #available(iOS 17, *) else { throw XCTSkip("需要覆盖窗口尺寸类") }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1024, height: 800))
        let page = host(window)
        page.view.traitOverrides.horizontalSizeClass = .regular
        page.view.frame = window.bounds
        let anchor = UIButton(frame: CGRect(x: 40, y: 60, width: 80, height: 44))
        page.view.addSubview(anchor)
        page.view.layoutIfNeeded()
        let first = UIViewController()
        XCTAssertTrue(HYSheet.show(from: page, controller: first, source: .anchor(anchor)))
        XCTAssertEqual(first.modalPresentationStyle, .popover)
        XCTAssertTrue(first.popoverPresentationController?.sourceView === anchor)
        XCTAssertEqual(first.preferredContentSize.width, 420)
        let popover = try XCTUnwrap(first.popoverPresentationController)
        XCTAssertNil(popover.adaptiveSheetPresentationController.preferredCornerRadius)
        anchor.isHidden = true
        let next = UIViewController()
        XCTAssertTrue(HYSheet.show(from: page, controller: next, source: .anchor(anchor)))
        XCTAssertEqual(next.modalPresentationStyle, .pageSheet)
    }

    @MainActor
    func testSheetButtonsHaveIndependentGlassAndPreserveActions() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let page = host(window)
        var taps = 0
        let items = [
            HYAction("保存", role: .primary),
            HYAction("复制", behavior: .keepOpen { taps += 1 }),
            HYAction("删除", role: .destructive),
            HYAction("取消", role: .cancel)
        ]
        let sheet = try XCTUnwrap(HYSheet.actions(from: page, actions: items))
        let panel = try find("HYSheet.surface", in: sheet.view, as: UIVisualEffectView.self)
        let buttons = try items.indices.map { index in
            try find("HYOverlay.action.\(index)", in: sheet.view, as: UIButton.self)
        }
        for button in buttons {
            XCTAssertFalse(button.isDescendant(of: panel))
            XCTAssertEqual(button.configuration?.cornerStyle, .capsule)
            #if compiler(>=6.2)
            if #available(iOS 26, *), !UIAccessibility.isReduceTransparencyEnabled {
                XCTAssertNil(button.configurationUpdateHandler)
                XCTAssertNil(button.configuration?.background.backgroundColorTransformer)
            }
            #endif
        }
        sheet.setActionEnabled(false, at: 2)
        NotificationCenter.default.post(name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)
        XCTAssertFalse(buttons[2].isEnabled)
        buttons[1].sendActions(for: .touchUpInside)
        XCTAssertEqual(taps, 1)
        let blur = try HYDesign.load(overrides: Data(#"{"theme":{"material":"blur"}}"#.utf8))
        let plain = try XCTUnwrap(HYSheet.actions(from: page, design: blur, actions: items))
        let fallback = try find("HYOverlay.action.0", in: plain.view, as: UIButton.self)
        XCTAssertNotNil(fallback.configurationUpdateHandler)
    }

    @MainActor
    func testSheetMaterialAndCustomMetrics() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let page = host(window)
        let patch = Data(#"{"theme":{"material":"solid"},"components":{"sheet":{"panelCornerRadius":24,"actions":{"height":62}}}}"#.utf8)
        let design = try HYDesign.load(overrides: patch)
        let sheet = try XCTUnwrap(HYSheet.actions(from: page, design: design, actions: [HYAction("确认")]))
        let surface = try find("HYSheet.surface", in: sheet.view, as: UIVisualEffectView.self)
        XCTAssertNil(surface.effect)
        let action = try find("HYOverlay.action.0", in: sheet.view, as: UIButton.self)
        sheet.view.frame = page.view.bounds
        sheet.view.setNeedsLayout()
        sheet.view.layoutIfNeeded()
        XCTAssertGreaterThanOrEqual(action.bounds.height, 62)
        let normal = try XCTUnwrap(HYSheet.actions(from: page, actions: [HYAction("确认")]))
        let panel = try find("HYSheet.surface", in: normal.view, as: UIVisualEffectView.self)
        if UIAccessibility.isReduceTransparencyEnabled {
            XCTAssertNil(panel.effect)
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26, *) {
                XCTAssertTrue(panel.effect is UIGlassEffect)
                return
            }
            #endif
            XCTAssertTrue(panel.effect is UIBlurEffect)
        }
    }

    @MainActor
    func testSystemSheetRadiusFollowsWindowUnlessOverridden() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 466, height: 678))
        let page = host(window)
        let base = try HYDesign.defaults()
        let fixed = try base.applying(overrides: Data(#"{"components":{"sheet":{"cornerRadius":32}}}"#.utf8))
        let automatic = try fixed.applying(overrides: Data(#"{"components":{"sheet":{"cornerRadius":-1}}}"#.utf8))
        let square = try base.applying(overrides: Data(#"{"components":{"sheet":{"cornerRadius":0}}}"#.utf8))
        let cases: [(HYDesign, CGFloat?)] = [(base, nil), (fixed, 32), (automatic, nil), (square, 0)]
        for (design, expected) in cases {
            XCTAssertTrue(HYSheet.show(from: page, design: design, content: UILabel()))
            let sheet = try XCTUnwrap(page.captured?.sheetPresentationController)
            XCTAssertEqual(sheet.preferredCornerRadius, expected)
            XCTAssertEqual(design.components.sheet.panelCornerRadius, 38)
        }
    }

    @MainActor
    func testMissingAnchorFallsBackToSystemSheet() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1024, height: 800))
        let page = host(window)
        let controller = UIViewController()
        XCTAssertTrue(HYSheet.show(from: page, controller: controller, source: .view { nil }))
        XCTAssertTrue(page.captured === controller)
        XCTAssertEqual(controller.modalPresentationStyle, .pageSheet)
        let sheet = try XCTUnwrap(controller.sheetPresentationController)
        XCTAssertEqual(sheet.detents.count, 2)
        if #available(iOS 16, *) {
            XCTAssertEqual(sheet.detents.map(\.identifier), [.medium, .large])
        }
        XCTAssertTrue(sheet.prefersGrabberVisible)
        XCTAssertNil(sheet.preferredCornerRadius)
    }
}
