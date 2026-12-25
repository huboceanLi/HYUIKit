#if DEBUG && canImport(HYUIListView)
    import HYUIDesign
    import HYUIPager
    import HYUISearchBar
    import HYUIStateView
    import UIKit
    import XCTest

    @testable import HYGallery

    @MainActor
    final class GalleryFrameTests: XCTestCase {
        func testListPagesKeepTheirContentWhenResized() throws {
            let design = try HYDesign.defaults()
            var style = ReadingStyle()
            style.layout = .grouped
            let pages: [(UIViewController, String)] = [
                (ListViewGallery(design: design), "list.articles"),
                (
                    ListStyleController(style: style, design: design, onChange: { _ in }),
                    "list.styles"
                ),
                (MixedListGallery(), "list.mixed"),
                (ReorderListGallery(), "list.reorder"),
                (GroupedReorderListGallery(design: design), "list.groupedReorder"),
                (SegmentedListGallery(design: design), "list.segments"),
                (ProfileListGallery(design: design), "list.profile"),
                (RefreshListGallery(), "list.refresh"),
            ]
            for (page, identifier) in pages {
                page.loadViewIfNeeded()
                let list = try XCTUnwrap(
                    page.view.subviews.first { $0.accessibilityIdentifier == identifier })
                for size in [
                    CGSize(width: 1024, height: 700), CGSize(width: 320, height: 540),
                    CGSize(width: 650, height: 320), CGSize(width: 1024, height: 700),
                ] {
                    page.view.frame = CGRect(origin: .zero, size: size)
                    page.view.setNeedsLayout()
                    page.view.layoutIfNeeded()
                    XCTAssertTrue(list.superview === page.view, identifier)
                    XCTAssertTrue(list.translatesAutoresizingMaskIntoConstraints, identifier)
                    XCTAssertGreaterThan(list.bounds.height, 0, identifier)
                    XCTAssertGreaterThan(list.bounds.width, 0, identifier)
                    XCTAssertTrue(page.view.bounds.contains(list.frame), identifier)
                    XCTAssertEqual(list.center.x, page.view.bounds.midX, accuracy: 0.5, identifier)
                }
            }
        }

        func testShowcaseRetainsSearchWhilePagingAndResizing() throws {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let scene = try XCTUnwrap(scenes.first)
            let settings = try GallerySettings(session: scene.session)
            let page = ComponentShowcase(settings: settings)
            page.loadViewIfNeeded()
            page.view.frame = CGRect(x: 0, y: 0, width: 390, height: 700)
            page.view.setNeedsLayout()
            page.view.layoutIfNeeded()
            let pager = try XCTUnwrap(page.children.first as? HYPager<String>)
            pager.view.layoutIfNeeded()
            let reading = try XCTUnwrap(pager.children.first as? GalleryPage)
            let search = try XCTUnwrap(descendant(HYSearchBar.self, in: reading.view))
            let empty = try XCTUnwrap(descendant(HYStateView.self, in: reading.view))
            search.text = "no-such-entry"
            search.submit()
            XCTAssertFalse(empty.isHidden)
            for id in ["tasks", "saved", "library"] {
                XCTAssertTrue(pager.select(id: id, animated: false))
                XCTAssertEqual(pager.selectedID, id)
            }
            page.view.frame.size = CGSize(width: 960, height: 480)
            page.view.layoutIfNeeded()
            XCTAssertTrue(search.isDescendant(of: page.view))
            XCTAssertEqual(search.text, "no-such-entry")
            search.cancel()
            XCTAssertTrue(empty.isHidden)
        }

        private func descendant<T: UIView>(_ type: T.Type, in view: UIView) -> T? {
            if let match = view as? T { return match }
            for child in view.subviews {
                if let match = descendant(type, in: child) { return match }
            }
            return nil
        }

        func testGalleryColumnReflowsWithoutRecreatingControls() {
            let toggle = UISwitch()
            let label = UILabel()
            label.text = "Toggle"
            let trailing = GalleryPair(label, trailing: toggle)
            let other = GallerySlot(UIView(), height: 45)
            let column = GalleryColumn([trailing, other], spacing: 12, splitWidth: 500)
            for width: CGFloat in [720, 250, 720] {
                column.semanticContentAttribute = .forceRightToLeft
                let fit = column.sizeThatFits(CGSize(width: width, height: 900))
                column.frame = CGRect(origin: .zero, size: fit)
                column.layoutIfNeeded()
                XCTAssertTrue(toggle.superview === trailing)
                XCTAssertFalse(trailing.frame.intersects(other.frame))
                XCTAssertTrue(column.bounds.contains(trailing.frame))
                XCTAssertTrue(column.bounds.contains(other.frame))
                if width == 250
                    || column.traitCollection.preferredContentSizeCategory.isAccessibilityCategory
                {
                    XCTAssertLessThan(trailing.frame.maxY, other.frame.minY)
                } else {
                    XCTAssertGreaterThan(trailing.frame.minX, other.frame.maxX)
                }
            }
        }

        func testActionRowWrapsAndRestoresReadingDirection() {
            let left = UIButton(type: .system)
            let right = UIButton(type: .system)
            left.setTitle("Start playback", for: .normal)
            right.setTitle("Close player", for: .normal)
            let row = GalleryActionRow([left, right])
            for width: CGFloat in [600, 120, 600] {
                row.semanticContentAttribute = .forceRightToLeft
                let size = row.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
                row.frame = CGRect(origin: .zero, size: size)
                row.layoutIfNeeded()
                XCTAssertTrue(row.bounds.contains(left.frame))
                XCTAssertTrue(row.bounds.contains(right.frame))
                XCTAssertFalse(left.frame.intersects(right.frame))
                if width == 120
                    || row.traitCollection.preferredContentSizeCategory.isAccessibilityCategory
                {
                    XCTAssertLessThan(left.frame.maxY, right.frame.minY)
                } else {
                    XCTAssertGreaterThan(left.frame.minX, right.frame.maxX)
                }
            }
        }

        #if canImport(TransitionKit)
            func testManualTransitionKeepsProgressWhenWindowNarrows() throws {
                let page = TransitionGallery()
                page.view.frame = CGRect(x: 0, y: 0, width: 960, height: 640)
                page.view.layoutIfNeeded()
                let scroll = try XCTUnwrap(
                    page.view.subviews.compactMap { $0 as? UIScrollView }.first)
                let pickers = scroll.subviews.compactMap { $0 as? UIScrollView }.flatMap {
                    $0.subviews
                }
                let picker = try XCTUnwrap(
                    pickers.first { $0.accessibilityIdentifier == "scenePicker" }
                        as? UISegmentedControl)
                let slider = try XCTUnwrap(scroll.subviews.compactMap { $0 as? UISlider }.first)
                picker.selectedSegmentIndex = 3
                picker.sendActions(for: .valueChanged)
                slider.value = 0.42
                slider.sendActions(for: .valueChanged)
                page.view.frame.size = CGSize(width: 320, height: 460)
                page.view.layoutIfNeeded()
                XCTAssertEqual(slider.value, 0.42, accuracy: 0.001)
                XCTAssertFalse(slider.isHidden)
                XCTAssertGreaterThan(scroll.contentSize.height, scroll.bounds.height)
                XCTAssertEqual(scroll.contentSize.width, scroll.bounds.width)
            }
        #endif
    }
#endif
