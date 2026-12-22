import UIKit
import XCTest
import HYUIButton

final class ButtonTests: XCTestCase {
    @MainActor
    private func badgeView(in button: HYButton) throws -> UIView {
        try XCTUnwrap(button.subviews.first { $0.accessibilityIdentifier == "HYButton.badge" })
    }

    @MainActor
    private func badgeLabel(in view: UIView, previous: Bool = false) throws -> UILabel {
        let id = previous ? "HYButton.badge.previous" : "HYButton.badge.current"
        return try XCTUnwrap(view.subviews.first { $0.accessibilityIdentifier == id } as? UILabel)
    }

    @MainActor
    func testBadgeRollAndInterruptedDismissal() throws {
        try XCTSkipIf(UIAccessibility.isReduceMotionEnabled || !UIView.areAnimationsEnabled)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        let button = HYButton("消息", design: try HYDesign.defaults()) {}
        button.frame = CGRect(x: 0, y: 20, width: 140, height: 48)
        window.addSubview(button)
        defer { withExtendedLifetime(window) { button.removeFromSuperview() } }
        button.badge = .count(9)
        button.layoutIfNeeded()
        let bubble = try badgeView(in: button)
        let current = try badgeLabel(in: bubble)
        let previous = try badgeLabel(in: bubble, previous: true)
        let appear = try XCTUnwrap(bubble.layer.animation(forKey: "transform.scale") as? CAKeyframeAnimation)
        XCTAssertEqual(appear.values as? [Double], [0, 1.2, 1])
        XCTAssertEqual(bubble.layer.animation(forKey: "opacity")?.duration, 0.1)
        for (old, new) in [(9, 10), (10, 3)] {
            button.badge = .count(new)
            XCTAssertEqual(previous.text, String(old))
            XCTAssertEqual(current.text, String(new))
            let bounce = try XCTUnwrap(bubble.layer.animation(forKey: "transform.scale") as? CAKeyframeAnimation)
            XCTAssertEqual(bounce.values as? [Double], [1, 1.1, 1])
            XCTAssertEqual(bounce.duration, 0.2)
            let enter = current.layer.animation(forKey: "transform.translation.y") as? CABasicAnimation
            let exit = previous.layer.animation(forKey: "transform.translation.y") as? CABasicAnimation
            XCTAssertEqual(enter?.fromValue as? CGFloat, 10)
            XCTAssertEqual(exit?.toValue as? CGFloat, -10)
            XCTAssertEqual(current.layer.animation(forKey: "opacity")?.duration, 0.2)
            XCTAssertEqual(previous.layer.animation(forKey: "opacity")?.duration, 0.2)
        }
        button.badge = .count(0)
        XCTAssertNotNil(bubble.layer.animation(forKey: "transform.scale") as? CABasicAnimation)
        button.badge = .count(4)
        XCTAssertNil(bubble.superview)
        let replacement = try badgeView(in: button)
        XCTAssertEqual(try badgeLabel(in: replacement).text, "4")
        button.loading = true
        XCTAssertNil(replacement.layer.animation(forKey: "transform.scale"))
        button.badge = .count(8)
        button.loading = false
        let restored = try badgeLabel(in: replacement)
        XCTAssertEqual(restored.text, "8")
        XCTAssertNil(restored.layer.animation(forKey: "transform.translation.y"))
    }

    @MainActor
    func testNoRollForSameDisplayOrDisabledAnimation() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        let context = HYDesignContext(localization: .init("en"))
        let button = HYButton("Messages", context: context) {}
        button.frame = CGRect(x: 0, y: 20, width: 140, height: 48)
        window.addSubview(button)
        defer { withExtendedLifetime(window) { button.removeFromSuperview() } }
        UIView.performWithoutAnimation { button.badge = .count(100) }
        let bubble = try badgeView(in: button)
        let label = try badgeLabel(in: bubble)
        button.badge = .count(120)
        XCTAssertEqual(label.text, "99+")
        XCTAssertEqual(button.accessibilityValue, "Unread 120")
        XCTAssertNil(bubble.layer.animation(forKey: "transform.scale"))
        XCTAssertNil(label.layer.animation(forKey: "transform.translation.y"))
        let still = try HYDesign.load(overrides: Data(#"{"animation":{"enabled":false}}"#.utf8))
        context.update { $0.theme = still }
        button.badge = .count(5)
        XCTAssertEqual(label.text, "5")
        XCTAssertNil(label.layer.animation(forKey: "opacity"))
        button.badge = .none
        XCTAssertNil(bubble.superview)
    }

    @MainActor
    func testBadgeVisibilityCountAndAccessibility() throws {
        let context = HYDesignContext(localization: .init("en"))
        var taps = 0
        let button = HYButton("Messages", context: context) { taps += 1 }
        button.frame = CGRect(x: 0, y: 0, width: 160, height: 48)
        button.accessibilityValue = "Work"
        let size = button.intrinsicContentSize
        func badges() -> [UIView] {
            button.subviews.filter { $0.accessibilityIdentifier == "HYButton.badge" }
        }
        XCTAssertEqual(button.badge, .none)
        XCTAssertTrue(badges().isEmpty)
        button.badge = .dot
        button.layoutIfNeeded()
        let bubble = try XCTUnwrap(badges().first)
        let label = try badgeLabel(in: bubble)
        XCTAssertNil(label.text)
        XCTAssertEqual(bubble.bounds.width, bubble.bounds.height)
        XCTAssertFalse(bubble.isUserInteractionEnabled)
        XCTAssertTrue(bubble.accessibilityElementsHidden)
        XCTAssertEqual(button.accessibilityLabel, "Messages")
        XCTAssertEqual(button.accessibilityValue, "Work, Unread")
        XCTAssertGreaterThan(bubble.center.x, button.bounds.midX)

        for count in [1, 9, 10, 99, 100, Int.max] {
            button.badge = .count(count)
            button.layoutIfNeeded()
            XCTAssertEqual(badges().count, 1)
            XCTAssertTrue(badges().first === bubble)
            XCTAssertEqual(label.text, count > 99 ? "99+" : String(count))
            XCTAssertGreaterThanOrEqual(label.bounds.width, label.intrinsicContentSize.width)
            XCTAssertEqual(button.accessibilityValue, "Work, Unread \(count)")
            XCTAssertEqual(button.intrinsicContentSize, size)
        }
        button.sendActions(for: .touchUpInside)
        XCTAssertEqual(taps, 1)
        XCTAssertEqual(button.badge, .count(Int.max))
        for hidden in [HYButton.Badge.count(0), .count(-1), .none] {
            button.badge = .dot
            button.badge = hidden
            XCTAssertTrue(badges().isEmpty)
            XCTAssertEqual(button.accessibilityValue, "Work")
        }
    }

    @MainActor
    func testBadgeInheritsDirectionAndRestoresLatestCountAfterLoading() throws {
        let context = HYDesignContext(localization: .init("en"))
        let parent = UIView()
        parent.hyDesignContext = context
        let button = HYButton(image: try XCTUnwrap(UIImage(systemName: "bell")), accessibilityLabel: "Bell") {}
        button.frame = CGRect(x: 0, y: 0, width: 48, height: 48)
        parent.addSubview(button)
        button.badge = .count(3)
        button.layoutIfNeeded()
        let bubble = try badgeView(in: button)
        let label = try badgeLabel(in: bubble)
        let inset = button.bounds.maxX - bubble.frame.maxX
        button.loading = true
        XCTAssertTrue(bubble.isHidden)
        button.badge = .count(128)
        let theme = try HYDesign.load(overrides: Data(##"{"colors":{"Error_1":{"light":"#A01234"}}}"##.utf8))
        context.update {
            $0.theme = theme
            $0.fontScale = 2
            $0.localization = .init("ar", strings: ["Bell": "جرس", "hy.status.unread": "غير مقروء"])
        }
        XCTAssertTrue(bubble.isHidden)
        XCTAssertNotEqual(button.accessibilityValue, "غير مقروء 128")
        button.loading = false
        button.bounds.size.width = 96
        button.layoutIfNeeded()
        XCTAssertFalse(bubble.isHidden)
        XCTAssertEqual(label.text, "99+")
        let light = UITraitCollection(userInterfaceStyle: .light)
        XCTAssertEqual(bubble.backgroundColor?.resolvedColor(with: light), theme.color(.destructive).resolvedColor(with: light))
        XCTAssertEqual(button.accessibilityLabel, "جرس")
        XCTAssertEqual(button.accessibilityValue, "غير مقروء 128")
        XCTAssertEqual(bubble.frame.minX, inset, accuracy: 0.5)
        button.loading = true
        button.badge = .none
        button.loading = false
        XCTAssertNil(bubble.superview)
    }

    @MainActor
    func testOriginalInitializerAndLoadingGate() {
        var taps = 0
        let button = HYButton("保存") { taps += 1 }
        button.sendActions(for: .touchUpInside)
        button.loading = true
        button.loading = true
        XCTAssertFalse(button.isEnabled)
        button.sendActions(for: .touchUpInside)
        button.isEnabled = true
        XCTAssertFalse(button.isEnabled)
        button.loading = false
        button.sendActions(for: .touchUpInside)
        XCTAssertEqual(taps, 2)
    }

    @MainActor
    func testLoadingRestoresMostRecentEnabledState() {
        let button = HYButton("继续", role: .secondary) {}
        button.isEnabled = false
        button.loading = true
        button.loading = false
        XCTAssertFalse(button.isEnabled)
        button.isEnabled = true
        button.loading = true
        button.isEnabled = false
        button.loading = false
        button.loading = false
        XCTAssertFalse(button.isEnabled)
        button.loading = true
        button.isEnabled = true
        button.loading = false
        XCTAssertTrue(button.isEnabled)
    }

    @MainActor
    func testLoadingReplacesContentWithoutChangingLayout() throws {
        let title = "确认并保存当前选中的所有内容"
        let button = HYButton(title, image: UIImage(systemName: "star"), position: .top) {}
        button.frame = CGRect(x: 0, y: 0, width: 200, height: 112)
        button.layoutIfNeeded()
        let size = button.intrinsicContentSize
        button.loading = true
        button.loading = true
        button.layoutIfNeeded()
        let indicators = button.subviews.filter { $0.accessibilityIdentifier == "HYButton.loading" }
        XCTAssertEqual(indicators.count, 1)
        let ring = try XCTUnwrap(indicators.first as? UIImageView)
        XCTAssertNotNil(ring.image)
        XCTAssertEqual(ring.bounds.size, CGSize(width: 24, height: 24))
        XCTAssertEqual(ring.center, CGPoint(x: 100, y: 56))
        XCTAssertEqual(button.intrinsicContentSize, size)
        XCTAssertEqual(button.titleLabel?.alpha, 0)
        XCTAssertEqual(button.imageView?.alpha, 0)
        XCTAssertEqual(button.accessibilityLabel, title)
        if !UIAccessibility.isReduceMotionEnabled && HYDesign.current.animation.enabled {
            XCTAssertEqual(ring.layer.animation(forKey: "HYButton.rotation")?.duration, 1)
        }
        button.bounds.size.width = 240
        button.layoutIfNeeded()
        XCTAssertEqual(ring.center.x, 120)
        button.loading = false
        XCTAssertNil(ring.superview)
        XCTAssertNil(ring.layer.animation(forKey: "HYButton.rotation"))
        XCTAssertEqual(button.titleLabel?.alpha, 1)
        XCTAssertEqual(button.imageView?.alpha, 1)
    }

    @MainActor
    func testImagePlacementSpacingAndIconOnlyLabel() throws {
        let image = try XCTUnwrap(UIImage(systemName: "star"))
        let button = HYButton("收藏", image: image, position: .trailing, spacing: 4) {}
        XCTAssertEqual(button.configuration?.imagePlacement, .trailing)
        XCTAssertEqual(button.configuration?.imagePadding, 4)
        button.setContentImage(image, position: .top, spacing: -1)
        XCTAssertEqual(button.configuration?.imagePlacement, .top)
        XCTAssertEqual(button.configuration?.imagePadding, 0)
        button.setContentImage(nil)
        XCTAssertNil(button.configuration?.image)
        XCTAssertEqual(button.configuration?.imagePadding, 0)
        let icon = HYButton(image: image, accessibilityLabel: "收藏") {}
        XCTAssertEqual(icon.accessibilityLabel, "收藏")
        XCTAssertEqual(icon.configuration?.imagePadding, 0)
        XCTAssertTrue(icon.constraints.contains { $0.firstAttribute == .width && $0.constant >= 44 })
    }

    @MainActor
    func testMaterialRefreshKeepsImageAndLoadingState() throws {
        let design = try HYDesign.load(overrides: Data(#"{"theme":{"material":"glass"}}"#.utf8))
        let image = try XCTUnwrap(UIImage(systemName: "star"))
        let button = HYButton("收藏", image: image, position: .trailing, spacing: 6, design: design) {}
        XCTAssertEqual(button.configuration?.cornerStyle, .capsule)
        #if compiler(>=6.2)
        if #available(iOS 26, *), !UIAccessibility.isReduceTransparencyEnabled {
            XCTAssertNil(button.configuration?.background.backgroundColorTransformer)
        }
        #endif
        button.loading = true
        XCTAssertFalse(button.automaticallyUpdatesConfiguration)
        let ring = try XCTUnwrap(button.subviews.first { $0.accessibilityIdentifier == "HYButton.loading" })
        NotificationCenter.default.post(name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)
        XCTAssertTrue(ring.superview === button)
        XCTAssertFalse(button.isEnabled)
        XCTAssertEqual(button.configuration?.imagePlacement, .trailing)
        XCTAssertEqual(button.configuration?.imagePadding, 6)
        XCTAssertEqual(button.configuration?.title, "收藏")
        button.loading = false
        XCTAssertTrue(button.automaticallyUpdatesConfiguration)
        XCTAssertTrue(button.isEnabled)
    }

    @MainActor
    func testLoadingTracksLiveMotionChangesWithoutReplacingIndicator() throws {
        let enabled = try HYDesign.load(overrides: Data(#"{"animation":{"enabled":true}}"#.utf8))
        let disabled = try HYDesign.load(overrides: Data(#"{"animation":{"enabled":false}}"#.utf8))
        let context = HYDesignContext(design: enabled)
        let button = HYButton("提交", context: context) {}
        button.loading = true
        let ring = try XCTUnwrap(
            button.subviews.first { $0.accessibilityIdentifier == "HYButton.loading" })
        let key = "HYButton.rotation"
        if !UIAccessibility.isReduceMotionEnabled {
            XCTAssertNotNil(ring.layer.animation(forKey: key))
        }
        context.update { $0.theme = disabled }
        XCTAssertNil(ring.layer.animation(forKey: key))
        XCTAssertFalse(button.isEnabled)
        context.update { $0.theme = nil }
        XCTAssertEqual(
            ring.layer.animation(forKey: key) != nil, !UIAccessibility.isReduceMotionEnabled)
        XCTAssertTrue(ring.superview === button)
        XCTAssertEqual(
            button.subviews.filter { $0.accessibilityIdentifier == "HYButton.loading" }.count, 1)
        button.loading = false
        XCTAssertNil(ring.layer.animation(forKey: key))
        XCTAssertTrue(button.isEnabled)
    }

    @MainActor
    func testThemeShapeHighlightAndStaticLoading() throws {
        let patch = Data(#"{"theme":{"material":"solid"},"components":{"button":{"cornerRadius":9,"height":56}},"animation":{"enabled":false}}"#.utf8)
        let button = HYButton("确认", design: try HYDesign.load(overrides: patch)) {}
        XCTAssertEqual(button.configuration?.cornerStyle, .fixed)
        XCTAssertEqual(button.configuration?.background.cornerRadius, 9)
        XCTAssertTrue(button.constraints.contains { $0.firstAttribute == .height && $0.constant == 56 })
        button.usesCapsuleShape = true
        XCTAssertEqual(button.configuration?.cornerStyle, .capsule)
        var states = [Bool]()
        button.onHighlight = { states.append($0) }
        button.isHighlighted = true
        button.isHighlighted = true
        button.isHighlighted = false
        XCTAssertEqual(states, [true, false])
        button.loading = true
        let ring = try XCTUnwrap(button.subviews.first { $0.accessibilityIdentifier == "HYButton.loading" })
        XCTAssertNil(ring.layer.animation(forKey: "HYButton.rotation"))
    }
}
