import UIKit
import XCTest

@testable import HYUIGridView

@MainActor
final class GridTests: XCTestCase {
    private struct Item: Identifiable, Equatable {
        let id: Int
        var variant = false
    }

    private func models(_ count: Int) -> [Item] { (0..<count).map { Item(id: $0) } }

    private func makeGrid() -> HYGridView<Item, UILabel> {
        let grid = HYGridView<Item, UILabel>(
            columns: 3, makeView: { UILabel() },
            configure: {
                $0.text = String($1.id)
            })
        grid.frame = CGRect(x: 0, y: 0, width: 300, height: 200)
        grid.layoutIfNeeded()
        return grid
    }

    func testLargeJumpsReuseAndSelection() {
        let grid = makeGrid()
        var entered = 0
        var left = 0
        var views = Set<ObjectIdentifier>()
        grid.onWillDisplay = { label, model in
            XCTAssertEqual(label.text, String(model.id))
            views.insert(ObjectIdentifier(label))
            entered += 1
        }
        grid.onDidEndDisplaying = { label, model in
            XCTAssertEqual(label.text, String(model.id))
            left += 1
        }
        let items = models(100_000)
        XCTAssertTrue(grid.apply(items))
        XCTAssertFalse(grid.apply([items[0], items[0]]))
        XCTAssertEqual(grid.items.count, items.count)
        var policy = HYGridSelection<Item>.multiple(maximumCount: 2)
        policy.canSelect = { $0.id != 3 }
        grid.selection = policy
        XCTAssertTrue(grid.toggleSelection(id: 2))
        XCTAssertFalse(grid.toggleSelection(id: 3))
        XCTAssertTrue(grid.toggleSelection(id: 4))
        XCTAssertFalse(grid.toggleSelection(id: 5))
        for i in 1...50 {
            let start = i * 1800
            grid.scrollToItem(id: start, animated: false)
            XCTAssertEqual(grid.visibleIDs, Array(start..<(start + 6)))
        }
        XCTAssertEqual(entered, 306)
        XCTAssertEqual(left, 300)
        XCTAssertEqual(views.count, 6)
        XCTAssertEqual(grid.selectedIDs, [2, 4])
        grid.apply([])
        XCTAssertEqual(entered, left)
        XCTAssertTrue(grid.selectedIDs.isEmpty)
    }

    func testAnchorAndExternalConstraintHost() throws {
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
        let grid = makeGrid()
        grid.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: host.topAnchor),
            grid.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            grid.bottomAnchor.constraint(equalTo: host.bottomAnchor),
            grid.trailingAnchor.constraint(equalTo: host.trailingAnchor),
        ])
        let data = models(200)
        grid.layout = .adaptive(minimumWidth: 100)
        grid.apply(data)
        host.layoutIfNeeded()
        grid.setContentOffset(y: 415)
        let anchor = try XCTUnwrap(grid.captureAnchor())
        XCTAssertEqual(anchor.id, 12)
        XCTAssertEqual(anchor.offset, -15)
        grid.apply([Item(id: -1)] + data, preserving: .top)
        XCTAssertTrue(grid.visibleIDs.contains(12))
        for width: CGFloat in [600, 320, 0, 300] {
            host.frame.size.width = width
            host.layoutIfNeeded()
            XCTAssertEqual(grid.frame, host.bounds)
            if width > 0 { XCTAssertFalse(grid.visibleIDs.isEmpty) }
        }
        grid.semanticContentAttribute = .forceRightToLeft
        grid.setNeedsLayout()
        grid.layoutIfNeeded()
        XCTAssertTrue(grid.restoreAnchor(anchor))
        XCTAssertEqual(grid.contentOffset.y, 415)
        let tile = try XCTUnwrap(grid.engine.displayed[11])
        XCTAssertEqual(tile.node.frame.minX, 200)
    }

    func testRegistrationAndReentrantApply() {
        var clean = 0
        var binds = 0
        let a = HYGridItem<Item>(
            makeView: { UILabel() }, prepareForReuse: { _ in clean += 1 },
            configure: {
                _, _ in binds += 1
            })
        let b = HYGridItem<Item>(makeView: { UIButton() }, configure: { _, _ in binds += 1 })
        let grid = HYGridView<Item, UIView>(item: { $0.variant ? b : a })
        grid.frame = CGRect(x: 0, y: 0, width: 300, height: 200)
        grid.onWillDisplay = { [weak grid] view, item in
            if view is UILabel { grid?.apply([Item(id: item.id, variant: true)]) }
        }
        grid.apply([Item(id: 1)])
        XCTAssertTrue(grid.engine.displayed[1]?.content is UIButton)
        grid.apply([Item(id: 1, variant: true)])
        XCTAssertEqual(binds, 2)
        grid.reconfigure(ids: [1, 20])
        XCTAssertEqual(binds, 3)
        XCTAssertEqual(clean, 1)
    }

    func testGroupsPrefetchAndLateResponse() {
        let grid = makeGrid()
        let title = UILabel()
        grid.pinsSectionHeaders = true
        var requested = Set<Int>()
        grid.prefetch = .init(
            rows: 1, start: { requested.formUnion($0.map(\.id)) },
            cancel: { requested.subtract($0.map(\.id)) })
        grid.apply(sections: [
            .init(items: models(12), header: .init(height: 40) { title }),
            .init(items: [Item(id: 12)], footer: .init(height: 36) { UILabel() }),
        ])
        XCTAssertEqual(requested, [6, 7, 8])
        grid.setContentOffset(y: 100)
        XCTAssertEqual(title.frame.minY, 100)
        XCTAssertEqual(requested, [0, 1, 2, 9, 10, 11])
        var page: HYGridRefreshRequest?
        grid.loadMore = .init { page = $0 }
        grid.pullToRefresh = .init { $0.finish(.noMoreData) }
        XCTAssertTrue(grid.beginLoadingMore())
        XCTAssertFalse(grid.beginLoadingMore())
        XCTAssertTrue(grid.beginRefreshing())
        XCTAssertEqual(page?.finish { XCTFail("过期请求") }, false)
        XCTAssertTrue(grid.hasNoMoreData)
        grid.resetLoadMore()
        XCTAssertTrue(grid.beginLoadingMore())
        grid.apply(models(30))
        XCTAssertEqual(page?.finish { XCTFail("切换数据后不应再写入") }, false)
        grid.emptyView = UIView()
        grid.apply([])
        XCTAssertTrue(requested.isEmpty)
        XCTAssertTrue(grid.emptyView?.superview === grid)
        XCTAssertNil(title.superview)
    }

    func testPinnedAnchorSurvivorAndHiddenPrefetch() throws {
        let grid = makeGrid()
        var requests = Set<Int>()
        grid.prefetch = .init(
            rows: 2, start: { requests.formUnion($0.map(\.id)) },
            cancel: { requests.subtract($0.map(\.id)) })
        let rows = models(100)
        grid.apply(rows)
        grid.setContentOffset(y: 205)
        let old = try XCTUnwrap(grid.engine.displayed[6])
        XCTAssertTrue(grid.isDisplaying(rows[6], in: old.content))
        grid.apply(Array(rows.dropFirst(7)), preserving: .top)
        XCTAssertEqual(grid.visibleIDs.first, 7)
        XCTAssertEqual(grid.contentOffset.y, 5)
        XCTAssertFalse(grid.isDisplaying(rows[6], in: old.content))
        XCTAssertFalse(requests.isEmpty)
        grid.isHidden = true
        XCTAssertTrue(requests.isEmpty)
        XCTAssertTrue(grid.visibleIDs.isEmpty)
        grid.isHidden = false
        XCTAssertFalse(requests.isEmpty)
        XCTAssertEqual(grid.visibleIDs.first, 7)
    }

    func testNestedButtonEditingAndActivationAfterReuse() throws {
        let grid = HYGridView<Item, UIButton>(
            columns: 1, makeView: { UIButton() },
            configure: {
                $0.setTitle(String($1.id), for: .normal)
            })
        grid.frame = CGRect(x: 0, y: 0, width: 100, height: 100)
        grid.apply(models(5))
        grid.layoutIfNeeded()
        let tile = try XCTUnwrap(grid.engine.displayed[0])
        XCTAssertNil(tile.control.button)
        grid.selection = .single
        tile.control.layoutIfNeeded()
        let button = try XCTUnwrap(tile.control.button)
        let center = CGPoint(x: 50, y: 50)
        XCTAssertTrue(tile.control.hitTest(center, with: nil) === tile.content)
        grid.isEditing = true
        XCTAssertTrue(tile.control.hitTest(center, with: nil) === button)
        var changes = [[Int]]()
        grid.onSelectionChange = { changes.append($0) }
        button.sendActions(for: .primaryActionTriggered)
        grid.scrollToItem(id: 3, animated: false)
        button.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(changes, [[0], [3]])
        XCTAssertTrue(grid.engine.displayed[3] === tile)
        XCTAssertTrue(button.isSelected)
    }

    func testAdaptiveLargeWindowReuseAndPoolBound() {
        var created = 0
        let grid = HYGridView<Item, UILabel>(
            columns: 12, reuseLimit: 8,
            makeView: {
                created += 1
                return UILabel()
            }, configure: { $0.text = String($1.id) })
        grid.frame = CGRect(x: 0, y: 0, width: 1080, height: 900)
        grid.apply(models(10_000))
        XCTAssertEqual(created, 120)
        for id in stride(from: 240, through: 9600, by: 240) {
            grid.scrollToItem(id: id, animated: false)
        }
        XCTAssertEqual(created, 120)
        grid.apply([])
        XCTAssertEqual(grid.engine.scroll.subviews.compactMap { $0 as? GridControl }.count, 8)
    }
}
