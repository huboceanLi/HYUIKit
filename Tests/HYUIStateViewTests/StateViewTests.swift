import HYUIDesign
import HYUIStateView
import UIKit
import XCTest

@MainActor
final class StateViewTests: XCTestCase {
    func testUpdatingAnActionReplacesItsHandler() throws {
        let page = HYStateView(title: "empty", message: "message")
        var events: [Int] = []
        page.setAction("try") { events.append(1) }
        page.setAction("retry") { events.append(2) }
        let scroll = try XCTUnwrap(page.subviews.compactMap { $0 as? UIScrollView }.first)
        let buttons = scroll.subviews.compactMap { $0 as? UIButton }
        let primary = try XCTUnwrap(buttons.first { !$0.isHidden })
        primary.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(events, [2])
        page.setSecondaryAction("more") { events.append(3) }
        page.setAction(nil)
        XCTAssertTrue(primary.isHidden)
        primary.sendActions(for: .primaryActionTriggered)
        let secondary = try XCTUnwrap(buttons.first { !$0.isHidden })
        secondary.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(events, [2, 3])
    }

    func testRestoringIllustrationAndWindowLanguage() throws {
        let context = HYDesignContext(localization: .init(strings: ["title": "A"]))
        let page = HYStateView(title: "title")
        page.hyDesignContext = context
        let animation = UIActivityIndicatorView(style: .large)
        animation.startAnimating()
        page.illustrationView = animation
        let custom = UILabel()
        custom.text = "custom"
        page.contentView = custom
        XCTAssertNil(animation.superview)
        context.update { $0.localization = .init(strings: ["title": "B"]) }
        page.contentView = nil
        XCTAssertNil(custom.superview)
        let host = try XCTUnwrap(animation.superview)
        XCTAssertTrue(
            host.subviews.compactMap { $0 as? UILabel }.contains { !$0.isHidden && $0.text == "B" })
    }

    func testViewportChangesAndExternalConstraints() throws {
        let host = UIView()
        let direct = HYStateView(title: "empty", message: String(repeating: "read ", count: 30))
        let constrained = HYStateView(title: direct.title, message: direct.message)
        host.addSubview(direct)
        host.addSubview(constrained)
        constrained.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            constrained.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            constrained.topAnchor.constraint(equalTo: host.topAnchor),
            constrained.widthAnchor.constraint(equalTo: host.widthAnchor),
            constrained.heightAnchor.constraint(equalTo: host.heightAnchor),
        ])
        for size in [
            CGSize(width: 720, height: 900), CGSize(width: 240, height: 100),
            CGSize(width: 720, height: 900),
        ] {
            host.frame = CGRect(origin: .zero, size: size)
            direct.frame = host.bounds
            host.layoutIfNeeded()
            for page in [constrained, direct] {
                let scroll = try XCTUnwrap(page.subviews.compactMap { $0 as? UIScrollView }.first)
                let fit = page.sizeThatFits(size)
                XCTAssertEqual(scroll.contentSize.height, max(size.height, fit.height))
                XCTAssertEqual(scroll.isScrollEnabled, fit.height > size.height)
                XCTAssertEqual(page.frame, host.bounds)
            }
        }
        XCTAssertFalse(constrained.translatesAutoresizingMaskIntoConstraints)
        XCTAssertTrue(direct.translatesAutoresizingMaskIntoConstraints)
    }
}
