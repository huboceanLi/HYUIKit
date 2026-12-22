import XCTest
import UIKit
import HYUIAlert
@testable import HYUIOverlay

/// 只拦截系统展示动画，弹窗构建、按钮和异步任务均使用真实实现。
private final class AlertHost: UIViewController {
    override func present(_ viewControllerToPresent: UIViewController, animated flag: Bool,
                          completion: (() -> Void)? = nil) {
        completion?()
    }
}

final class AlertTests: XCTestCase {
    @MainActor
    private func descendants(_ view: UIView) -> [UIView] {
        view.subviews.flatMap { [$0] + descendants($0) }
    }

    @MainActor
    private func host(in window: UIWindow) -> UIViewController {
        let host = AlertHost()
        window.rootViewController = host
        window.addSubview(host.view)
        return host
    }

    @MainActor
    func testLivePresentationKeepsControlState() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = host(in: window)
        let context = HYDesignContext()
        host.view.hyDesignContext = context
        let box = HYAlertCheckbox("同意")
        let card = try XCTUnwrap(HYAlert.show(from: host, title: "标题", content: box,
                                              actions: [HYAction("保存")]))
        box.bind(to: card, actionAt: 0)
        let button = try XCTUnwrap(descendants(card.view).first { $0.accessibilityIdentifier == "HYOverlay.action.0" } as? UIButton)
        context.update {
            $0.fontScale = 1.25
            $0.localization = .init("en", strings: ["标题": "Title", "保存": "Save", "同意": "Agree"])
        }
        XCTAssertEqual(button.configuration?.title, "Save")
        XCTAssertEqual(button.accessibilityLabel, "Save")
        XCTAssertFalse(button.isEnabled)
        XCTAssertEqual(box.accessibilityLabel, "Agree")
        XCTAssertTrue(descendants(card.view).contains { ($0 as? UILabel)?.text == "Title" })
        XCTAssertTrue(box.isDescendant(of: card.view))
        host.view.hyDesignContext = HYDesignContext(localization: .init("fr", strings: ["同意": "Accepter"]))
        XCTAssertEqual(box.accessibilityLabel, "Accepter")
    }

    @MainActor
    func testFailureAnnouncesCurrentTranslationOnce() async throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = host(in: window)
        let context = HYDesignContext(localization: .init("en", strings: ["error.retry": "Retry"]))
        let action = HYAction("提交", role: .primary, behavior: .submit { "error.retry" })
        let card = try XCTUnwrap(HYAlert.show(from: host, context: context, actions: [action]))
        let views = descendants(card.view)
        let submit = try XCTUnwrap(
            views.first { $0.accessibilityIdentifier == "HYOverlay.action.0" } as? UIButton)
        let announced = expectation(description: "播报提交错误")
        var messages: [String] = []
        card.announceError = {
            messages.append($0)
            announced.fulfill()
        }
        submit.sendActions(for: .touchUpInside)
        // 主线程任务尚未返回时切换语言，不能使用提交时缓存的译文。
        context.update { $0.localization = .init("fr", strings: ["error.retry": "Réessayer"]) }
        await fulfillment(of: [announced], timeout: 2)
        let label = try XCTUnwrap(
            views.compactMap { $0 as? UILabel }.first { $0.text == "Réessayer" })
        XCTAssertFalse(label.isHidden)
        XCTAssertEqual(messages, ["Réessayer"])
        context.update { $0.localization = nil }
        XCTAssertEqual(label.text, "Retry")
        XCTAssertEqual(messages.count, 1)
    }

    @MainActor
    func testInvalidRequestsKeepContentInPlace() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = host(in: window)
        let content = UILabel()
        host.view.addSubview(content)
        XCTAssertNil(HYAlert.show(from: host, actions: []))
        XCTAssertNil(HYAlert.show(from: host, content: content, actions: [HYAction("确定")]))
        XCTAssertTrue(content.superview === host.view)
        XCTAssertNil(HYAlert.show(from: UIViewController(), actions: [HYAction("确定")]))
    }

    @MainActor
    func testRichTextAndBackdropAreOptIn() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = host(in: window)
        let text = NSMutableAttributedString(string: "重点")
        let options = HYAlertOptions(image: UIImage(systemName: "star"), attributedMessage: text,
                                     messageAlignment: .natural, dismissOnBackdrop: true)
        text.mutableString.setString("已改动")
        let card = try XCTUnwrap(HYAlert.show(from: host, message: "后备正文", options: options,
                                               actions: [HYAction("取消", role: .cancel)]))
        let views = descendants(card.view)
        let labels = views.compactMap { $0 as? UILabel }
        XCTAssertTrue(labels.contains { $0.attributedText?.string == "重点" })
        XCTAssertFalse(labels.contains { $0.text == "后备正文" })
        let dim = try XCTUnwrap(views.first { $0.accessibilityIdentifier == "HYOverlay.backdrop" } as? UIControl)
        XCTAssertTrue(dim.allControlEvents.contains(.touchUpInside))
        let plain = try XCTUnwrap(HYAlert.show(from: host, message: "默认", actions: [HYAction("关闭")]))
        let shade = try XCTUnwrap(descendants(plain.view).first { $0.accessibilityIdentifier == "HYOverlay.backdrop" } as? UIControl)
        XCTAssertFalse(shade.allControlEvents.contains(.touchUpInside))
    }

    @MainActor
    func testCheckboxResourcesAndConfirmation() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = host(in: window)
        let option = HYAlertCheckbox("我已阅读说明")
        let images = descendants(option).compactMap { ($0 as? UIImageView)?.image }
        XCTAssertEqual(images.count, 2)
        XCTAssertFalse(images.contains { $0.isSymbolImage })
        let card = try XCTUnwrap(HYAlert.show(from: host, content: option, actions: [
            HYAction("确认", role: .primary), HYAction("取消", role: .cancel)
        ]))
        option.bind(to: card, actionAt: 0)
        let views = descendants(card.view)
        let confirm = try XCTUnwrap(views.first { $0.accessibilityIdentifier == "HYOverlay.action.0" } as? UIButton)
        let cancel = try XCTUnwrap(views.first { $0.accessibilityIdentifier == "HYOverlay.action.1" } as? UIButton)
        XCTAssertFalse(confirm.isEnabled)
        for expected in [true, false, true] {
            option.sendActions(for: .touchUpInside)
            XCTAssertEqual(option.isSelected, expected)
            XCTAssertEqual(option.accessibilityTraits.contains(.selected), expected)
            XCTAssertEqual(confirm.isEnabled, expected)
            XCTAssertTrue(cancel.isEnabled)
        }
        XCTAssertTrue(option.accessibilityActivate())
        XCTAssertFalse(confirm.isEnabled)
        option.isSelected = true
        XCTAssertTrue(confirm.isEnabled)
    }

    @MainActor
    func testMaterialAndBackdrop() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = host(in: window)
        for mode in ["automatic", "glass", "blur", "solid"] {
            let design = try HYDesign.load(overrides: Data(#"{"theme":{"material":"\#(mode)"}}"#.utf8))
            let card = try XCTUnwrap(HYAlert.show(from: host, design: design, title: "标题", actions: [HYAction("确定")]))
            let views = descendants(card.view)
            let surface = try XCTUnwrap(views.first { $0.accessibilityIdentifier == "HYAlert.surface" } as? UIVisualEffectView)
            let dim = try XCTUnwrap(views.first { $0.accessibilityIdentifier == "HYOverlay.backdrop" })
            XCTAssertEqual(surface.alpha, 1)
            XCTAssertEqual(card.view.alpha, 1)
            let solid = mode == "solid" || UIAccessibility.isReduceTransparencyEnabled
            #if compiler(>=6.2)
            if #available(iOS 26, *), !solid, mode != "blur" {
                let glass = try XCTUnwrap(surface.effect as? UIGlassEffect)
                XCTAssertTrue(glass.isInteractive)
                XCTAssertEqual(surface.cornerConfiguration, .capsule(maximumRadius: design.components.alert.cornerRadius))
                XCTAssertEqual(try XCTUnwrap(dim.backgroundColor).cgColor.alpha, 0.35, accuracy: 0.001)
                continue
            }
            #endif
            if solid { XCTAssertNil(surface.effect) }
            else { XCTAssertTrue(surface.effect is UIBlurEffect) }
            XCTAssertEqual(try XCTUnwrap(dim.backgroundColor).cgColor.alpha, 0.5, accuracy: 0.001)
        }
    }

    @MainActor
    func testLongBodyLeavesActionsVisible() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = host(in: window)
        let message = String(repeating: "长正文应独立滚动。\n", count: 80)
        let card = try XCTUnwrap(HYAlert.show(from: host, design: try HYDesign.defaults(),
                                               message: message, actions: [HYAction("完成")]))
        card.view.frame = window.bounds
        host.view.addSubview(card.view)
        card.view.layoutIfNeeded()
        let views = descendants(card.view)
        let body = try XCTUnwrap(views.first { $0.accessibilityIdentifier == "HYAlert.body" } as? UIScrollView)
        let action = try XCTUnwrap(views.first { $0.accessibilityIdentifier == "HYOverlay.action.0" })
        XCTAssertGreaterThan(body.bounds.height, 0)
        XCTAssertGreaterThan(body.contentSize.height, body.bounds.height)
        XCTAssertFalse(action.isDescendant(of: body))
        let frame = action.convert(action.bounds, to: card.view)
        XCTAssertTrue(card.view.bounds.contains(frame))
        XCTAssertGreaterThanOrEqual(frame.minY, body.convert(body.bounds, to: card.view).maxY)
    }

    @MainActor
    func testCheckboxSubmissionUsesCompactRingAndRestoresSelection() async throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = host(in: window)
        let option = HYAlertCheckbox("保存选择", selected: true)
        let failed = expectation(description: "勾选提交失败")
        let card = try XCTUnwrap(HYAlert.show(from: host, content: option, actions: [
            HYAction("确认", role: .primary, behavior: .submit {
                failed.fulfill()
                return "请重试"
            }),
            HYAction("取消", role: .cancel)
        ]))
        option.bind(to: card, actionAt: 0)
        let views = descendants(card.view)
        let submit = try XCTUnwrap(views.first { $0.accessibilityIdentifier == "HYOverlay.action.0" } as? UIButton)
        let cancel = try XCTUnwrap(views.first { $0.accessibilityIdentifier == "HYOverlay.action.1" } as? UIButton)
        submit.sendActions(for: .touchUpInside)
        let ring = try XCTUnwrap(submit.subviews.first { $0.accessibilityIdentifier == "HYAlert.loading" } as? UIImageView)
        XCTAssertEqual(ring.bounds.size, CGSize(width: 18, height: 18))
        XCTAssertEqual(ring.alpha, 1)
        XCTAssertFalse(option.isUserInteractionEnabled)
        XCTAssertFalse(cancel.isEnabled)
        XCTAssertFalse(card.accessibilityPerformEscape())
        await fulfillment(of: [failed], timeout: 2)
        XCTAssertEqual(ring.alpha, 0)
        XCTAssertTrue(option.isSelected)
        XCTAssertTrue(option.isUserInteractionEnabled)
        XCTAssertTrue(submit.isEnabled)
        XCTAssertTrue(cancel.isEnabled)
    }

    @MainActor
    func testFailureRestoresOnlyEnabledActions() async throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = host(in: window)
        let content = UILabel()
        content.text = "只读内容"
        content.isUserInteractionEnabled = false
        var submissions = 0
        let failed = expectation(description: "显示错误后允许重试")
        let card = try XCTUnwrap(HYAlert.show(from: host, content: content, actions: [
            HYAction("提交", role: .primary, behavior: .submit {
                submissions += 1
                failed.fulfill()
                return "请重试"
            }),
            HYAction("取消", role: .cancel)
        ]))
        card.setActionEnabled(false, at: 1)
        card.setActionEnabled(false, at: 100)
        let views = descendants(card.view)
        let submit = try XCTUnwrap(views.first { $0.accessibilityIdentifier == "HYOverlay.action.0" } as? UIButton)
        let cancel = try XCTUnwrap(views.first { $0.accessibilityIdentifier == "HYOverlay.action.1" } as? UIButton)
        XCTAssertFalse(card.accessibilityPerformEscape())
        submit.sendActions(for: .touchUpInside)
        submit.sendActions(for: .touchUpInside)
        XCTAssertFalse(submit.isEnabled)
        submit.layoutIfNeeded()
        let ring = try XCTUnwrap(submit.subviews.first { $0.accessibilityIdentifier == "HYAlert.loading" } as? UIImageView)
        XCTAssertEqual(ring.bounds.size, CGSize(width: 24, height: 24))
        XCTAssertEqual(ring.center, CGPoint(x: submit.bounds.midX, y: submit.bounds.midY))
        XCTAssertEqual(ring.image?.renderingMode, .alwaysTemplate)
        XCTAssertEqual(submit.titleLabel?.alpha, 0)
        XCTAssertEqual(submit.accessibilityLabel, "提交")
        XCTAssertEqual(submit.configuration?.showsActivityIndicator, false)
        if !UIAccessibility.isReduceMotionEnabled {
            XCTAssertEqual(ring.layer.animation(forKey: "HYAlert.rotation")?.duration, 1)
        }
        await fulfillment(of: [failed], timeout: 2)
        XCTAssertEqual(submissions, 1)
        XCTAssertTrue(submit.isEnabled)
        XCTAssertEqual(ring.alpha, 0)
        XCTAssertEqual(submit.titleLabel?.alpha, 1)
        XCTAssertFalse(content.isUserInteractionEnabled)
        XCTAssertFalse(cancel.isEnabled)
        XCTAssertTrue(views.contains { ($0 as? UILabel)?.text == "请重试" && !$0.isHidden })
        card.setActionEnabled(true, at: 1)
        XCTAssertTrue(cancel.isEnabled)
    }
}
