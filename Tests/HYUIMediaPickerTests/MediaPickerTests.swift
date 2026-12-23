import XCTest
import UIKit
import HYUIDesign
@testable import HYUIMediaPicker

final class MediaPickerTests: XCTestCase {
    func testDefaultsAndSingleReplacement() {
        XCTAssertEqual(HYMediaPicker.Configuration().maximumCount, 9)
        let config = HYMediaPicker.Configuration(maximumCount: 0)
        XCTAssertEqual(config.maximumCount, 1)
        var selection = PickerSelection(limit: config.maximumCount)
        XCTAssertTrue(selection.set("a", selected: true))
        XCTAssertTrue(selection.set("b", selected: true))
        XCTAssertEqual(selection.ids, ["b"])
        XCTAssertTrue(selection.set("b", selected: false))
        XCTAssertTrue(selection.ids.isEmpty)
    }

    func testRestoreFiltersUnavailableBeforeApplyingLimit() {
        var selection = PickerSelection(limit: 2)
        selection.restore(["deleted", "c", "c", "a", "b"], accessible: ["a", "b", "c"])
        XCTAssertEqual(selection.ids, ["c", "a"])
        selection.restore(selection.ids, accessible: ["a"])
        XCTAssertEqual(selection.number("a"), 1)
        XCTAssertNil(selection.number("c"))
    }

    func testDragIsIdempotentAndDoesNotOverwriteAtLimit() {
        var selection = PickerSelection(limit: 2)
        for item in ["a", "b", "a", "b"] { XCTAssertTrue(selection.set(item, selected: true)) }
        XCTAssertFalse(selection.set("c", selected: true))
        XCTAssertEqual(selection.ids, ["a", "b"])
        XCTAssertTrue(selection.set("a", selected: false))
        XCTAssertTrue(selection.set("a", selected: false))
        XCTAssertEqual(selection.number("b"), 1)
        XCTAssertTrue(selection.set("a", selected: true))
        XCTAssertEqual(selection.ids, ["b", "a"])
    }

    func testZoomBoundariesAndOverview() {
        XCTAssertEqual(MediaGridLevel.allCases.map(\.columns), [1, 3, 5, 15, 31])
        XCTAssertEqual(MediaGridLevel.one.step(zoomIn: true), .one)
        XCTAssertEqual(MediaGridLevel.thirtyOne.step(zoomIn: false), .thirtyOne)
        XCTAssertEqual(MediaGridLevel.five.step(zoomIn: false), .fifteen)
        XCTAssertFalse(MediaGridLevel.fifteen.isInteractive)
        XCTAssertTrue(MediaGridLevel.three.isInteractive)
    }

    @MainActor
    func testDetachedPresenterDoesNotRequestAccess() {
        let host = UIViewController()
        var calls = 0
        HYMediaPicker.show(from: host) { result in
            calls += 1
            guard case .unavailable = result else { return XCTFail("Expected unavailable") }
        }
        XCTAssertEqual(calls, 1)
        XCTAssertNil(host.presentedViewController)
    }

    @MainActor
    func testEditingPresentationAndSelectionLimit() {
        var calls = 0
        HYMediaPicker.showEditing(from: UIViewController()) { result in
            calls += 1
            guard case .unavailable = result else { return XCTFail("Expected unavailable") }
        }
        XCTAssertEqual(calls, 1)
        let source = HYDesignContext()
        let edits = PickerEdits(previous: [], maximumPixelSize: 10000)
        XCTAssertEqual(edits.limit, 4096)
        let page = PickerController(configuration: .init(maximumCount: 2), source: source, edits: edits)
        page.loadViewIfNeeded()
        page.choose("one", selected: true)
        page.choose("two", selected: true)
        XCTAssertTrue(page.mayEdit("two"))
        XCTAssertFalse(page.mayEdit("three"))
        page.stop()
        XCTAssertFalse(page.mayEdit("one"))
        let plain = PickerController(configuration: .init(), source: source)
        XCTAssertFalse(plain.canEdit)
    }

    @MainActor
    func testDismissNotifiesOnce() {
        let navigation = PickerNavigation()
        var calls = 0
        navigation.completion = { result in
            calls += 1
            guard case .cancelled = result else { return XCTFail("Expected cancelled") }
        }
        navigation.viewDidDisappear(false)
        navigation.viewDidDisappear(false)
        XCTAssertEqual(calls, 1)
    }
}
