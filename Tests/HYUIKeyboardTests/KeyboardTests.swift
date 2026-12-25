import UIKit
import XCTest
import HYUIKeyboard

final class KeyboardTests: XCTestCase {
    @MainActor
    func testBothRegionsDismissAndAllowDraggingAnEnabledButton() throws {
        let page = UIViewController()
        let form = UIScrollView()
        let button = UIButton()
        HYKeyboard.attach(to: page, scrollView: form, bottomView: button, dismissOnTap: true)
        let bar = try XCTUnwrap(button.superview as? UIScrollView)
        for scroll in [form, bar] {
            XCTAssertEqual(scroll.keyboardDismissMode, .interactive)
            XCTAssertTrue(scroll.alwaysBounceVertical)
            XCTAssertEqual(scroll.contentInsetAdjustmentBehavior, .never)
            let tap = try XCTUnwrap(scroll.gestureRecognizers?.compactMap { $0 as? UITapGestureRecognizer }.first)
            XCTAssertFalse(tap.cancelsTouchesInView)
        }
        XCTAssertTrue(bar.touchesShouldCancel(in: button))
        button.isEnabled = false
        XCTAssertTrue(bar.touchesShouldCancel(in: button))
    }

    @MainActor
    func testLayoutFollowsAvailableAreaAndKeepsButtonPinned() throws {
        let page = UIViewController()
        let form = UIScrollView()
        let button = UIButton()
        button.heightAnchor.constraint(equalToConstant: 50).isActive = true
        HYKeyboard.attach(to: page, scrollView: form, bottomView: button, spacing: 24,
                          horizontalInset: 24, maximumWidth: 382)
        let bar = try XCTUnwrap(button.superview as? UIScrollView)
        for width: CGFloat in [390, 820] {
            page.view.frame = CGRect(x: 0, y: 0, width: width, height: 840)
            page.view.layoutIfNeeded()
            let rect = button.convert(button.bounds, to: page.view)
            XCTAssertEqual(rect.width, min(width - 48, 382), accuracy: 0.5)
            XCTAssertEqual(rect.midX, width / 2, accuracy: 0.5)
            let safeBottom = page.view.bounds.maxY - page.view.safeAreaInsets.bottom
            XCTAssertEqual(rect.maxY, safeBottom - 24, accuracy: 0.5)
            XCTAssertEqual(form.frame.maxY, rect.minY, accuracy: 0.5)
            bar.contentOffset.y = -15
            page.view.layoutIfNeeded()
            XCTAssertEqual(button.convert(button.bounds, to: page.view).minY, rect.minY, accuracy: 0.5)
            bar.contentOffset = .zero
        }
    }

    @MainActor
    func testInteractiveDismissalCanBeDisabledWithoutChangingFormBounce() throws {
        let page = UIViewController()
        let form = UIScrollView()
        form.alwaysBounceVertical = true
        let button = UIButton()
        HYKeyboard.attach(to: page, scrollView: form, bottomView: button, interactive: false)
        let bar = try XCTUnwrap(button.superview as? UIScrollView)
        XCTAssertEqual(form.keyboardDismissMode, .none)
        XCTAssertEqual(bar.keyboardDismissMode, .none)
        XCTAssertTrue(form.alwaysBounceVertical)
    }
}
