import UIKit
import XCTest
import HYUIButton

final class ButtonTests: XCTestCase {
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
