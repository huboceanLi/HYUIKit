import HYUIDesign
import HYUIRow
import UIKit
import XCTest

@MainActor
final class RowTests: XCTestCase {
    func testRowSwitchOnlyAffectsBuiltInText() {
        let row = HYRow(title: "សួស្តី · 你好", subtitle: "English العربية")
        let custom = HYAdaptiveLabel()
        let labels = row.subviews.compactMap { $0 as? HYAdaptiveLabel }
        XCTAssertEqual(labels.count, 2)
        XCTAssertTrue(labels.allSatisfy { $0.adjustsLineHeightForContent })
        row.contentView = custom
        row.adjustsLineHeightForContent = false
        XCTAssertTrue(custom.adjustsLineHeightForContent)
        XCTAssertTrue(labels.allSatisfy { !$0.adjustsLineHeightForContent })
        row.contentView = nil
        row.adjustsLineHeightForContent = true
        XCTAssertTrue(labels.allSatisfy { $0.adjustsLineHeightForContent })
    }

    func testCustomSlotsRestoreLatestModelAndSingleActivation() {
        let row = HYRow(title: "A", subtitle: "detail")
        let custom = UILabel()
        custom.text = "custom"
        row.contentView = custom
        row.title = "B"
        row.subtitle = nil
        row.contentView = nil
        XCTAssertNil(custom.superview)
        XCTAssertEqual(row.accessibilityLabel, "B")
        var actions = 0
        row.addAction(UIAction { _ in actions += 1 }, for: .primaryActionTriggered)
        row.sendActions(for: .touchUpInside)
        XCTAssertEqual(actions, 1)
        row.isEnabled = false
        XCTAssertFalse(row.accessibilityActivate())
        row.isEnabled = true
        XCTAssertTrue(row.accessibilityActivate())
        XCTAssertEqual(actions, 2)
    }

    func testDirectionAndControlPriority() throws {
        let row = HYRow(title: "title")
        let start = UILabel()
        start.text = "A"
        let end = UISwitch()
        row.leadingView = start
        row.trailingView = end
        row.showsDisclosureIndicator = true
        row.frame = CGRect(x: 0, y: 0, width: 340, height: 80)
        for rtl in [false, true] {
            row.semanticContentAttribute = rtl ? .forceRightToLeft : .forceLeftToRight
            row.setNeedsLayout()
            row.layoutIfNeeded()
            XCTAssertEqual(start.frame.midX > end.frame.midX, rtl)
            XCTAssertTrue(row.bounds.contains(end.frame))
            XCTAssertFalse(row.isAccessibilityElement)
        }
        row.trailingView = nil
        row.layoutIfNeeded()
        XCTAssertNil(end.superview)
        let arrow = try XCTUnwrap(row.subviews.compactMap { $0 as? UIImageView }.first)
        XCTAssertFalse(arrow.isHidden)
        XCTAssertTrue(row.isAccessibilityElement)
    }

    func testNaturalHeightMatchesBothHostsAndThemeChanges() {
        let host = UIView()
        let context = HYDesignContext(localization: .init(strings: ["key": "short"]))
        host.hyDesignContext = context
        let direct = HYRow(title: "key", subtitle: "detail")
        let constrained = HYRow(title: "key", subtitle: "detail")
        host.addSubview(direct)
        host.addSubview(constrained)
        constrained.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            constrained.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            constrained.topAnchor.constraint(equalTo: host.topAnchor),
            constrained.widthAnchor.constraint(equalTo: host.widthAnchor),
        ])
        let short = direct.sizeThatFits(CGSize(width: 220, height: 900))
        context.update {
            $0.localization = .init(strings: ["key": String(repeating: "long ", count: 12)])
        }
        XCTAssertGreaterThan(
            direct.sizeThatFits(CGSize(width: 220, height: 900)).height, short.height)
        for width: CGFloat in [220, 800, 220] {
            host.frame = CGRect(x: 0, y: 0, width: width, height: 900)
            direct.frame = CGRect(origin: .zero, size: direct.sizeThatFits(host.bounds.size))
            host.layoutIfNeeded()
            host.layoutIfNeeded()
            XCTAssertEqual(constrained.bounds.size, direct.bounds.size)
            XCTAssertFalse(constrained.translatesAutoresizingMaskIntoConstraints)
            XCTAssertTrue(direct.translatesAutoresizingMaskIntoConstraints)
        }
    }
}
