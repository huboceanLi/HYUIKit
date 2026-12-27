import HYUIDesign
import HYUIHUD
import HYUIImage
import HYUILayout
import HYUIProgress
import HYUIRichText
import HYUISearchBar
import UIKit
import XCTest

@testable import HYUIContextMenu

@MainActor
final class ComponentTests: XCTestCase {
    func testMixedLineHeightPreservesOriginalParagraphAndLinks() throws {
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = 20
        paragraph.maximumLineHeight = 20
        paragraph.paragraphSpacing = 7
        let url = try XCTUnwrap(URL(string: "sample://mixed"))
        let value = NSAttributedString(string: "中文 g សួស្តី العربية 👋", attributes: [
            .paragraphStyle: paragraph, .link: url, .font: UIFont.systemFont(ofSize: 16)
        ])
        let adjusted = value.hyAllowNaturalLineHeight()
        let style = try XCTUnwrap(adjusted.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
        XCTAssertEqual(style.minimumLineHeight, 20)
        XCTAssertEqual(style.maximumLineHeight, 0)
        XCTAssertEqual(style.paragraphSpacing, 7)
        XCTAssertEqual(adjusted.attribute(.link, at: 0, effectiveRange: nil) as? URL, url)
        XCTAssertEqual(paragraph.maximumLineHeight, 20)
        XCTAssertEqual(adjusted.string, value.string)
        XCTAssertTrue(adjusted.hyAllowNaturalLineHeight() === adjusted)
    }

    func testAdaptiveLabelRecoversAfterResizeReuseAndOptOut() {
        let plain = UILabel()
        let label = HYAdaptiveLabel()
        let other = HYDesign.current.label("中文", HYFont.f17.regular)
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = 20
        paragraph.maximumLineHeight = 20
        let value = NSAttributedString(string: "Good morning\nខ្ញុំស្រឡាញ់ភាសាខ្មែរ • 你好\nمرحبا English", attributes: [
            .font: UIFont.systemFont(ofSize: 32), .paragraphStyle: paragraph
        ])
        for view in [plain, label] {
            view.numberOfLines = 0
            view.attributedText = value
        }
        let wide = CGSize(width: 520, height: CGFloat.greatestFiniteMagnitude)
        let narrow = CGSize(width: 130, height: CGFloat.greatestFiniteMagnitude)
        XCTAssertTrue(label.adjustsLineHeightForContent)
        let expanded = label.sizeThatFits(wide).height
        XCTAssertGreaterThan(expanded, plain.sizeThatFits(wide).height)
        XCTAssertGreaterThan(label.sizeThatFits(narrow).height, expanded)
        XCTAssertEqual(label.sizeThatFits(wide).height, expanded)
        label.adjustsLineHeightForContent = false
        XCTAssertEqual(label.sizeThatFits(wide), plain.sizeThatFits(wide))
        XCTAssertTrue(other.adjustsLineHeightForContent)
        label.adjustsLineHeightForContent = true
        label.text = ""
        XCTAssertEqual(label.sizeThatFits(wide).height, 0)
        label.attributedText = value
        XCTAssertEqual(label.sizeThatFits(wide).height, expanded)
    }

    func testVisibleSingleLineUsesOnlyTheUntruncatedContent() {
        let font = UIFont.systemFont(ofSize: 16)
        XCTAssertEqual(HYTextLineMetrics.height(for: "", font: font, minimum: 20), 20)
        XCTAssertEqual(HYTextLineMetrics.height(for: "Hello", font: font, minimum: 44), 44)
        XCTAssertGreaterThan(HYTextLineMetrics.height(for: "ខ្ញុំ g", font: font, minimum: 6), 6)
        let label = HYAdaptiveLabel()
        label.font = font
        label.lineBreakMode = .byTruncatingTail
        let text = NSMutableAttributedString(string: "English 中文  ", attributes: [.font: font])
        text.append(NSAttributedString(string: "ខ្ញុំ", attributes: [.font: font.withSize(64)]))
        label.attributedText = text
        XCTAssertEqual(label.lineHeight(minimum: 24, width: 50), 24)
        XCTAssertGreaterThan(label.lineHeight(minimum: 24, width: 600), 24)
        label.adjustsLineHeightForContent = false
        XCTAssertEqual(label.lineHeight(minimum: 24, width: 600), 24)
    }

    func testRichTextTogglePreservesSelectionAndFolding() throws {
        let rich = HYRichLabel(text: String(repeating: "中文 ខ្ញុំ English 👋\n", count: 8))
        rich.maximumNumberOfLines = 2
        rich.isExpandable = true
        let limit = CGSize(width: 180, height: CGFloat.greatestFiniteMagnitude)
        let collapsed = rich.sizeThatFits(limit).height
        rich.isExpanded = true
        let body = try XCTUnwrap(rich.subviews.compactMap { $0 as? UITextView }.first)
        let selection = NSRange(location: 0, length: 2)
        body.selectedRange = selection
        for enabled in [false, true] {
            rich.adjustsLineHeightForContent = enabled
            XCTAssertEqual(body.layoutManager.delegate === HYTextLineLayoutDelegate.shared, enabled)
            XCTAssertEqual(body.selectedRange, selection)
            XCTAssertTrue(rich.isExpanded)
            XCTAssertGreaterThan(rich.sizeThatFits(limit).height, collapsed)
        }
        rich.isExpanded = false
        XCTAssertEqual(rich.sizeThatFits(limit).height, collapsed)
    }

    func testLayoutMirrorsAndClampsWithNonzeroOrigin() {
        var area = HYLayout(
            CGRect(x: 5, y: 10, width: 100, height: 54),
            insets: .init(top: 2, leading: 4, bottom: 2, trailing: 6), direction: .rightToLeft)
        XCTAssertEqual(area.takeLeading(20), CGRect(x: 81, y: 12, width: 20, height: 50))
        let columns = area.columns(2, spacing: 10)
        XCTAssertEqual(columns[0], CGRect(x: 51, y: 12, width: 30, height: 50))
        XCTAssertEqual(columns[1].minX, 11)
        XCTAssertEqual(area.takeTop(-5).height, 0)
        XCTAssertEqual(area.takeBottom(100).height, 50)
        XCTAssertEqual(area.remaining.height, 0)
        XCTAssertEqual(area.takeTrailing(.nan).width, 0)
    }

    func testSubmitAndCancelInvalidatePendingSearch() {
        let search = HYSearchBar()
        search.debounceInterval = 60
        var queries: [String] = []
        var changes: [String] = []
        var cancellations = 0
        search.onSearch = { queries.append($0) }
        search.onTextChange = { changes.append($0) }
        search.onCancel = { cancellations += 1 }
        for text in ["a", "ab"] {
            search.textField.text = text
            search.textField.sendActions(for: .editingChanged)
        }
        XCTAssertTrue(queries.isEmpty)
        search.submit()
        search.cancel()
        XCTAssertEqual(changes, ["a", "ab"])
        XCTAssertEqual(queries, ["ab"])
        XCTAssertEqual(cancellations, 1)
        XCTAssertEqual(search.text, "")
        search.debounceInterval = 0
        search.textField.text = "new"
        search.textField.sendActions(for: .editingChanged)
        XCTAssertEqual(queries, ["ab", "new"])
    }

    func testSubmitFromTextChangeDoesNotRepeatSearch() {
        let search = HYSearchBar()
        search.debounceInterval = 0
        var queries: [String] = []
        search.onSearch = { queries.append($0) }
        search.onTextChange = { [weak search] _ in search?.submit() }
        search.textField.text = "分组"
        search.textField.sendActions(for: .editingChanged)
        XCTAssertEqual(queries, ["分组"])
    }

    func testDismissWhileNextHUDIsWaitingRestoresIndicatorWhenReady() {
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 450))
        let first = HYHUD.show(in: host)
        let waiting = HYHUD.show(in: host, configuration: .init(delay: 60))
        first.dismiss()
        XCTAssertEqual(host.subviews.first?.isHidden, true)
        let next = HYHUD.show(in: host)
        let indicators = host.subviews.flatMap { $0.subviews }.flatMap { $0.subviews }
            .compactMap { $0 as? UIActivityIndicatorView }
        XCTAssertEqual(indicators.count, 1)
        XCTAssertTrue(indicators.first?.isAnimating == true)
        waiting.dismiss()
        next.dismiss()
        XCTAssertTrue(host.subviews.isEmpty)
    }

    func testHUDDoesNotDismissNewerRequestOrOtherHost() {
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 450))
        let other = UIView(frame: host.frame)
        let first = HYHUD.show(in: host)
        let custom = UIView(frame: CGRect(x: 0, y: 0, width: 48, height: 48))
        let next = HYHUD.show(
            in: host, configuration: .init(blocksInteraction: false), content: custom)
        let separate = HYHUD.show(in: other)
        XCTAssertTrue(custom.isDescendant(of: host))
        XCTAssertTrue(host.subviews.first?.isUserInteractionEnabled == true)
        first.dismiss()
        first.dismiss()
        XCTAssertTrue(custom.isDescendant(of: host))
        XCTAssertFalse(host.subviews.first?.isUserInteractionEnabled == true)
        next.dismiss()
        XCTAssertTrue(host.subviews.isEmpty)
        XCTAssertEqual(other.subviews.count, 1)
        separate.dismiss()
        let fast = HYHUD.show(in: host, configuration: .init(delay: 10))
        XCTAssertTrue(host.subviews.first?.isHidden == true)
        fast.dismiss()
        XCTAssertTrue(host.subviews.isEmpty)
    }

    func testProgressAndCenterViewReplacement() {
        let progress = HYProgressView(style: .circular)
        let first = UIButton(type: .system)
        progress.centerView = first
        progress.isIndeterminate = true
        progress.setProgress(1.5, animated: true)
        XCTAssertFalse(progress.isIndeterminate)
        XCTAssertEqual(progress.progress, 1)
        progress.progress = .nan
        XCTAssertEqual(progress.progress, 0)
        progress.centerView = nil
        XCTAssertNil(first.superview)
        XCTAssertTrue(progress.isAccessibilityElement)
        progress.style = .linear
        progress.thickness = 6
        XCTAssertEqual(progress.intrinsicContentSize.height, 6)
    }

    func testRichTextUsesUTF16AndRemeasuresAfterFolding() throws {
        let title = "👍🏽"
        let view = HYRichLabel(text: title + String(repeating: " line\n", count: 15))
        let url = try XCTUnwrap(URL(string: "sample://detail"))
        XCTAssertFalse(view.setLink(url, range: NSRange(location: 0, length: 2)))
        XCTAssertFalse(view.setLink(url, range: NSRange(location: NSNotFound, length: 1)))
        XCTAssertTrue(view.setLink(url, range: NSRange(location: 0, length: title.utf16.count)))
        XCTAssertEqual(
            view.attributedText.attribute(.link, at: 0, effectiveRange: nil) as? URL, url)
        view.isExpandable = true
        view.maximumNumberOfLines = 2
        let limit = CGSize(width: 240, height: 800)
        let collapsed = view.sizeThatFits(limit)
        view.expansionButton.sendActions(for: .primaryActionTriggered)
        XCTAssertTrue(view.isExpanded)
        XCTAssertGreaterThan(view.sizeThatFits(limit).height, collapsed.height)
        view.text = ""
        XCTAssertFalse(view.isExpanded)
        XCTAssertEqual(view.sizeThatFits(limit).height, 0)
    }

    func testExpandedTextHidesRedundantActionWhenWindowWidens() {
        let label = HYRichLabel(text: "one two three four")
        label.font = .systemFont(ofSize: 16)
        label.isExpandable = true
        label.maximumNumberOfLines = 1
        label.isExpanded = true
        for width: CGFloat in [60, 500, 60] {
            label.frame = CGRect(x: 0, y: 0, width: width, height: 300)
            label.layoutIfNeeded()
            XCTAssertEqual(label.expansionButton.isHidden, width == 500)
            XCTAssertTrue(label.isExpanded)
        }
    }

    func testContentAreaRemovesObserverWhenDetached() {
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 400, height: 600))
        let expected = HYViewport.resolve(in: host).frame
        let original = host.subviews
        let area = HYContentArea(in: host)
        var received: CGRect?
        area.onLayout = { received = $0 }
        host.layoutIfNeeded()
        XCTAssertEqual(received, expected)
        area.removeFromSuperview()
        XCTAssertEqual(host.subviews, original)
    }

    func testContextMenuRebindingAndValidity() {
        let source = UIView()
        let first = HYContextMenu.attach(to: source, actions: [.init("a") {}])
        let second = HYContextMenu.attach(to: source, actions: [.init("b") {}])
        XCTAssertNil(first.resolvedMenu())
        XCTAssertEqual(second.resolvedMenu()?.children.first?.title, "b")
        first.detach()
        XCTAssertEqual(source.interactions.compactMap { $0 as? UIContextMenuInteraction }.count, 1)
        second.isValid = { false }
        XCTAssertNil(second.resolvedMenu())
        second.detach()
        XCTAssertTrue(source.interactions.compactMap { $0 as? UIContextMenuInteraction }.isEmpty)
    }

    func testFrameAndConstraintHostsPreserveExternallyAssignedSize() {
        let size = CGSize(width: 260, height: 64)
        let host = UIView(frame: CGRect(origin: .zero, size: size))
        for view in [HYImageView(), HYProgressView(), HYRichLabel(text: "Hello"), HYSearchBar()]
            as [UIView]
        {
            host.addSubview(view)
            view.frame = host.bounds
            view.layoutIfNeeded()
            XCTAssertEqual(view.frame, host.bounds)
            view.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: host.leadingAnchor),
                view.topAnchor.constraint(equalTo: host.topAnchor),
                view.trailingAnchor.constraint(equalTo: host.trailingAnchor),
                view.bottomAnchor.constraint(equalTo: host.bottomAnchor),
            ])
            for width: CGFloat in [260, 96, 660] {
                host.bounds.size.width = width
                host.layoutIfNeeded()
                XCTAssertEqual(view.frame, host.bounds)
                XCTAssertFalse(view.translatesAutoresizingMaskIntoConstraints)
            }
            view.removeFromSuperview()
            host.bounds.size = size
        }
    }
}
