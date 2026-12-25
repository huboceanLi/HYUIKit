import UIKit
import XCTest
import HYUIBadge

final class BadgeTests: XCTestCase {
    @MainActor
    private func badgeView(in view: HYBadgeView) throws -> UIView {
        try XCTUnwrap(view.subviews.first { $0.accessibilityIdentifier == "HYBadgeView.bubble" })
    }

    @MainActor
    private func badgeLabel(in view: UIView, previous: Bool = false) throws -> UILabel {
        let id = previous ? "HYBadgeView.bubble.previous" : "HYBadgeView.bubble.current"
        return try XCTUnwrap(view.subviews.first { $0.accessibilityIdentifier == id } as? UILabel)
    }

    @MainActor
    func testBadgeRollAndInterruptedDismissal() throws {
        try XCTSkipIf(UIAccessibility.isReduceMotionEnabled || !UIView.areAnimationsEnabled)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        let badge = HYBadgeView(design: try HYDesign.defaults())
        badge.center = CGPoint(x: 70, y: 48)
        window.addSubview(badge)
        defer { withExtendedLifetime(window) { badge.removeFromSuperview() } }
        badge.badge = .count(9)
        badge.layoutIfNeeded()
        let bubble = try badgeView(in: badge)
        let current = try badgeLabel(in: bubble)
        let previous = try badgeLabel(in: bubble, previous: true)
        let appear = try XCTUnwrap(bubble.layer.animation(forKey: "transform.scale") as? CAKeyframeAnimation)
        XCTAssertEqual(appear.values as? [Double], [0, 1.2, 1])
        XCTAssertEqual(bubble.layer.animation(forKey: "opacity")?.duration, 0.1)
        for (old, new) in [(9, 10), (10, 3)] {
            badge.badge = .count(new)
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
        badge.badge = .count(0)
        XCTAssertNotNil(bubble.layer.animation(forKey: "transform.scale") as? CABasicAnimation)
        badge.badge = .count(4)
        XCTAssertNil(bubble.superview)
        let replacement = try badgeView(in: badge)
        XCTAssertEqual(try badgeLabel(in: replacement).text, "4")
        badge.isHidden = true
        XCTAssertNil(replacement.layer.animation(forKey: "transform.scale"))
        badge.badge = .count(8)
        badge.isHidden = false
        let restored = try badgeLabel(in: replacement)
        XCTAssertEqual(restored.text, "8")
        XCTAssertNil(restored.layer.animation(forKey: "transform.translation.y"))
    }

    @MainActor
    func testNoRollForSameDisplayOrDisabledAnimation() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        let context = HYDesignContext(localization: .init("en"))
        let badge = HYBadgeView(context: context)
        badge.center = CGPoint(x: 70, y: 48)
        window.addSubview(badge)
        defer { withExtendedLifetime(window) { badge.removeFromSuperview() } }
        badge.setBadge(.count(100), animated: false)
        let bubble = try badgeView(in: badge)
        let label = try badgeLabel(in: bubble)
        badge.badge = .count(120)
        XCTAssertEqual(label.text, "99+")
        XCTAssertEqual(badge.accessibilityLabel, "Unread 120")
        XCTAssertNil(bubble.layer.animation(forKey: "transform.scale"))
        XCTAssertNil(label.layer.animation(forKey: "transform.translation.y"))
        let still = try HYDesign.load(overrides: Data(#"{"animation":{"enabled":false}}"#.utf8))
        context.update { $0.theme = still }
        badge.badge = .count(5)
        XCTAssertEqual(label.text, "5")
        XCTAssertNil(label.layer.animation(forKey: "opacity"))
        badge.badge = .none
        XCTAssertNil(bubble.superview)
    }

    @MainActor
    func testStandaloneSizingClearingAndReuse() throws {
        let host = UIView()
        let view = HYBadgeView()
        host.addSubview(view)
        XCTAssertEqual(view.intrinsicContentSize, .zero)
        XCTAssertFalse(view.isUserInteractionEnabled)
        view.badge = .dot
        XCTAssertEqual(view.intrinsicContentSize, CGSize(width: 11, height: 11))
        view.badge = .count(1)
        XCTAssertEqual(view.intrinsicContentSize, CGSize(width: 20, height: 20))
        view.badge = .count(100)
        XCTAssertGreaterThan(view.intrinsicContentSize.width, 20)
        let bubble = try badgeView(in: view)
        XCTAssertEqual(try badgeLabel(in: bubble).text, "99+")
        view.badge = .count(-1)
        XCTAssertNil(bubble.superview)
        XCTAssertTrue(view.superview === host)
        XCTAssertEqual(view.intrinsicContentSize, .zero)
        XCTAssertFalse(view.isAccessibilityElement)
        view.badge = .count(7)
        XCTAssertEqual(view.bounds.size, .zero)
        view.frame = CGRect(x: 10, y: 10, width: 40, height: 40)
        view.badge = .count(999)
        XCTAssertEqual(view.frame, CGRect(x: 10, y: 10, width: 40, height: 40))
        XCTAssertTrue(view.isAccessibilityElement)
    }

    @MainActor
    func testContextInheritanceAndStackLayout() {
        let context = HYDesignContext(localization: .init("en"))
        let other = HYDesignContext(localization: .init("zh-Hans"))
        let count = HYBadgeView(.count(120))
        let dot = HYBadgeView(.dot, context: other)
        let stack = UIStackView(arrangedSubviews: [count, dot])
        stack.alignment = .center
        stack.hyDesignContext = context
        XCTAssertEqual(count.accessibilityLabel, "Unread 120")
        XCTAssertEqual(dot.accessibilityLabel, "未读")
        let size = stack.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        XCTAssertEqual(size.width, count.intrinsicContentSize.width + dot.intrinsicContentSize.width)
        context.update { $0.localization = .init("ar", strings: ["hy.status.unread": "غير مقروء"]) }
        XCTAssertEqual(count.accessibilityLabel, "غير مقروء 120")
        XCTAssertEqual(count.semanticContentAttribute, .forceRightToLeft)
        XCTAssertEqual(dot.accessibilityLabel, "未读")
        count.setBadge(.none, animated: false)
        XCTAssertEqual(stack.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width, 11)
    }
}
