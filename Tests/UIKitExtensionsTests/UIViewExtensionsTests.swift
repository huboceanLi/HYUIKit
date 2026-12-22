import UIKit
import UIKitExtensions
import XCTest

final class UIViewExtensionsTests: XCTestCase {
    @MainActor
    func testPositionAndSizeUpdateIndependently() {
        let view = UIView()
        view.origin = CGPoint(x: -12, y: 18)
        view.size = CGSize(width: 28, height: 36)
        XCTAssertEqual(view.frame, CGRect(x: -12, y: 18, width: 28, height: 36))

        view.x = 10
        view.height = 24
        XCTAssertEqual(view.origin, CGPoint(x: 10, y: 18))
        XCTAssertEqual(view.size, CGSize(width: 28, height: 24))
        view.y = 6
        view.width = 32
        XCTAssertEqual(view.frame, CGRect(x: 10, y: 6, width: 32, height: 24))
    }

    @MainActor
    func testEdgesMoveWithoutResizingInRightToLeftLayout() {
        let view = UIView(frame: CGRect(x: 0, y: 0, width: 40, height: 20))
        view.semanticContentAttribute = .forceRightToLeft
        view.left = 12
        view.top = 8
        XCTAssertEqual(view.right, 52)
        XCTAssertEqual(view.bottom, 28)
        view.right = 30
        view.bottom = 48
        XCTAssertEqual(view.left, -10)
        XCTAssertEqual(view.top, 28)
        XCTAssertEqual(view.size, CGSize(width: 40, height: 20))
    }

    @MainActor
    func testCenterPreservesOtherAxisAndSize() {
        let view = UIView(frame: CGRect(x: 10, y: 12, width: 24, height: 20))
        view.centerX = 50
        XCTAssertEqual(view.centerY, 22)
        view.centerY = 40
        XCTAssertEqual(view.centerX, 50)
        XCTAssertEqual(view.frame, CGRect(x: 38, y: 30, width: 24, height: 20))
    }

    @MainActor
    func testLocalSafeAreaUsesCurrentView() {
        let view = InsetView(frame: CGRect(x: 12, y: 20, width: 180, height: 120))
        view.layoutIfNeeded()
        XCTAssertEqual(view.safeAreaTop, 11)
        XCTAssertEqual(view.safeAreaLeft, 5)
        XCTAssertEqual(view.safeAreaBottom, 9)
        XCTAssertEqual(view.safeAreaRight, 7)
        let safe = view.safeAreaLayoutGuide.layoutFrame
        XCTAssertEqual(view.safeAreaFrame, safe)
        XCTAssertEqual(view.safeAreaWidth, safe.width)
        XCTAssertEqual(view.safeAreaHeight, safe.height)
        XCTAssertEqual(view.windowSafeAreaInsets, .zero)
    }

    @MainActor
    func testWindowMetricsFollowViewBetweenWindows() {
        let first = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        let second = UIWindow(frame: CGRect(x: 0, y: 0, width: 640, height: 480))
        let view = InsetView()
        for window in [first, second] {
            window.addSubview(view)
            XCTAssertEqual(view.windowSize, window.bounds.size)
            XCTAssertEqual(window.windowSize, window.bounds.size)
            XCTAssertEqual(view.windowSafeAreaInsets, window.safeAreaInsets)
            XCTAssertEqual(view.statusBarHeight, window.statusBarFrame.height)
        }
        view.removeFromSuperview()
        XCTAssertEqual(view.windowSize, .zero)
        XCTAssertEqual(view.windowSafeAreaInsets, .zero)
        XCTAssertEqual(view.statusBarHeight, 0)
    }

    @MainActor
    func testWindowMetricsUseSceneWhenAvailable() throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        XCTAssertEqual(window.statusBarFrame, scene.statusBarManager?.statusBarFrame ?? .zero)
        XCTAssertEqual(window.statusBarHeight, window.statusBarFrame.height)
        XCTAssertEqual(window.screenSize, scene.screen.bounds.size)
        XCTAssertEqual(window.screenScale, scene.screen.scale)
        XCTAssertEqual(window.pixel, 1 / scene.screen.scale)

        window.windowScene = nil
        XCTAssertEqual(window.statusBarFrame, .zero)
        XCTAssertEqual(window.screenSize, .zero)
        XCTAssertGreaterThan(window.screenScale, 0)
        XCTAssertEqual(window.pixel, 1 / window.screenScale)
    }
}

private final class InsetView: UIView {
    override var safeAreaInsets: UIEdgeInsets {
        UIEdgeInsets(top: 11, left: 5, bottom: 9, right: 7)
    }
}
