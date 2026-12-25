import Testing
import UIKit

@testable import HYUIListView

@MainActor
struct MixedListTests {
    private struct Item: Identifiable, Equatable {
        let id: Int
        var photo = false
    }

    private func makeList() -> HYListView<Item, UIView> {
        let text = HYListRow<Item>(
            makeView: { UILabel() },
            configure: { view, model in
                view.text = String(model.id)
            })
        let image = HYListRow<Item>(
            height: { _, _ in 72 }, makeView: { UIImageView() },
            configure: {
                view, model in
                view.accessibilityLabel = String(model.id)
            })
        return HYListView<Item, UIView>(
            isPinnedHeader: { $0.id == 0 },
            row: { $0.photo ? image : text })
    }

    @Test("同 ID 切换视图类型，退回后只归原注册复用，展示顺序和选择保持一致")
    func switchRegistration() async throws {
        let list = makeList()
        let size = CGRect(x: 0, y: 0, width: 280, height: 180)
        let window = UIWindow(frame: size)
        defer { withExtendedLifetime(window) {} }
        window.addSubview(list)
        list.frame = size
        let engine = try list.requireEngine()
        var events: [String] = []
        list.onWillDisplay = { view, _ in events.append(view is UILabel ? "+label" : "+image") }
        list.onDidEndDisplaying = { view, _ in events.append(view is UILabel ? "-label" : "-image")
        }
        list.selection = .single
        list.apply([Item(id: 1)])
        list.setSelectedIDs([1])
        list.layoutIfNeeded()
        await waitForListTransaction(engine)
        let first = try #require(
            (engine.itemNodeAtIndex(0) as? HostedNode<UIView>)?.content as? UILabel)
        #expect(first.text == "1")
        #expect(first.bounds.width == 236)
        list.apply([Item(id: 1, photo: true)])
        list.layoutIfNeeded()
        await waitForListTransaction(engine)
        let second = try #require((engine.itemNodeAtIndex(0) as? HostedNode<UIView>)?.content)
        #expect(second is UIImageView)
        #expect(second.bounds.height == 72)
        #expect(list.selectedIDs == [1])
        list.apply([Item(id: 1)])
        list.layoutIfNeeded()
        await waitForListTransaction(engine)
        let last = (engine.itemNodeAtIndex(0) as? HostedNode<UIView>)?.content
        #expect(first === last)
        #expect(events == ["+label", "-label", "+image", "-image", "+label"])
    }

    @Test("同种视图不同注册不混用，复用池总量受限，旧任务先清理")
    func poolLimit() async {
        var cleaned = 0
        let a = HYListRow<Item>(
            makeView: { UILabel() }, prepareForReuse: { _ in cleaned += 1 }, configure: { _, _ in })
        let b = HYListRow<Item>(makeView: { UILabel() }, configure: { _, _ in })
        let pool = ListRowPool<Item, UIView>(limit: 1)
        let first = pool.dequeue(a.content)
        pool.retire(first, registration: a.content, swipe: nil)
        await nextTurn()
        #expect(cleaned == 1)
        let second = pool.dequeue(b.content)
        #expect(first !== second)
        pool.retire(second, registration: b.content, swipe: nil)
        await nextTurn()
        let replacement = pool.dequeue(a.content)
        #expect(first !== replacement)
        let retained = pool.dequeue(b.content)
        #expect(second === retained)
    }

    private func nextTurn() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }

    @Test("切换选择不重绑业务视图，编辑模式保留读屏侧滑操作")
    func updateOnlySelection() async throws {
        var binds = 0
        let list = HYListView<Item, UILabel>(
            swipeActions: { _ in
                HYListSwipeActions(trailing: [HYListSwipeAction(title: "移除") {}])
            },
            makeView: { UILabel() },
            configure: { _, _ in binds += 1 })
        list.frame = CGRect(x: 0, y: 0, width: 320, height: 200)
        let engine = try list.requireEngine()
        list.selection = .single
        list.isEditing = true
        list.apply([Item(id: 1)])
        list.layoutIfNeeded()
        await waitForListTransaction(engine)
        let before = binds
        let node = try #require(engine.itemNodeAtIndex(0) as? HostedNode<UILabel>)
        let button = try #require(node.choice?.selectionButton)
        button.sendActions(for: .primaryActionTriggered)
        list.layoutIfNeeded()
        await waitForListTransaction(engine)
        #expect(list.selectedIDs == [1])
        #expect(button.isSelected)
        #expect(button.accessibilityCustomActions?.first?.name == "移除")
        #expect(binds == before)
    }

    @Test("编辑模式控制交互，回填可锁定禁用行，单选不替换锁定项")
    func editMode() {
        let list = makeList()
        list.apply([Item(id: 0), Item(id: 1), Item(id: 2), Item(id: 3)])
        var config = HYListSelection<Item>.multiple(maximumCount: 2)
        config.onlyWhileEditing = true
        config.canSelect = { $0.id != 2 }
        list.selection = config
        var events: [[Int]] = []
        list.onSelectionChange = { events.append($0) }
        #expect(!list.toggleSelection(id: 1))
        list.isEditing = true
        #expect(!list.toggleSelection(id: 0))
        #expect(!list.toggleSelection(id: 2))
        list.setSelectedIDs([0, 99, 2, 2, 1, 3])
        #expect(list.selectedIDs == [2, 1])
        #expect(!list.toggleSelection(id: 3))
        #expect(!list.toggleSelection(id: 2))
        #expect(list.toggleSelection(id: 1))
        #expect(list.toggleSelection(id: 3))
        var single = HYListSelection<Item>.single
        single.canSelect = config.canSelect
        list.selection = single
        #expect(!list.toggleSelection(id: 3))
        list.selection = nil
        #expect(events == [[2, 1], [2], [2, 3], [2], []])
    }

    @Test("多选跨筛选保留，重复 ID 快照不改变选择，跨分类复用清空")
    func filterAndReuse() {
        let list = makeList()
        var config = HYListSelection<Item>.multiple
        config.keepsMissingIDs = true
        list.selection = config
        list.apply([Item(id: 1), Item(id: 2)])
        list.setSelectedIDs([1, 2])
        list.apply([Item(id: 2)])
        #expect(list.selectedIDs == [1, 2])
        #expect(!list.apply([Item(id: 1), Item(id: 1)]))
        list.selection = .multiple
        #expect(list.selectedIDs == [2])
        list.replacePage(with: [Item(id: 2)], restoring: nil)
        #expect(list.selectedIDs.isEmpty)
    }

    @Test("外部约束缩放，右至左方向的选择区域与重测宽度保持一致")
    func constrainedList() async throws {
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 400, height: 200))
        let list = makeList()
        list.selection = .single
        list.semanticContentAttribute = .forceRightToLeft
        list.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(list)
        NSLayoutConstraint.activate([
            list.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            list.topAnchor.constraint(equalTo: host.topAnchor),
            list.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        let engine = try list.requireEngine()
        list.apply([Item(id: 1)])
        for width: CGFloat in [400, 240, 640] {
            host.frame.size.width = width
            host.layoutIfNeeded()
            list.layoutIfNeeded()
            await waitForListTransaction(engine)
            let node = try #require(engine.itemNodeAtIndex(0) as? HostedNode<UIView>)
            node.choice?.layoutIfNeeded()
            #expect(node.content?.frame.minX == 0)
            #expect(node.content?.bounds.width == width - 44)
            #expect(list.frame == host.bounds)
        }
        let node = try #require(engine.itemNodeAtIndex(0) as? HostedNode<UIView>)
        let original = try #require(node.content)
        for direction in [UISemanticContentAttribute.forceLeftToRight, .forceRightToLeft] {
            list.semanticContentAttribute = direction
            list.setNeedsLayout()
            list.layoutIfNeeded()
            node.choice?.layoutIfNeeded()
            #expect(node.content === original)
            #expect(original.frame.minX == (direction == .forceLeftToRight ? 44 : 0))
        }
    }

    @Test("万行异构列表反复跨屏定位，复用前清理、不串类型、不随数据量创建视图")
    func longListReuse() async throws {
        var created = 0
        var cleaned = 0
        var bindings = 0
        var reused = 0
        var stale = 0
        func registration(photo: Bool) -> HYListRow<Item> {
            HYListRow(
                makeView: { () -> UILabel in
                    created += 1
                    return UILabel()
                },
                prepareForReuse: { label in
                    cleaned += 1
                    label.text = nil
                },
                configure: { label, model in
                    bindings += 1
                    if label.tag != 0 && label.text == nil { reused += 1 }
                    if photo != model.photo || (label.text != nil && label.tag != model.id + 1) {
                        stale += 1
                    }
                    label.tag = model.id + 1
                    label.text = String(model.id)
                })
        }
        let photo = registration(photo: true)
        let text = registration(photo: false)
        let list = HYListView<Item, UIView>(reuseLimit: 32, row: { $0.photo ? photo : text })
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 640))
        defer { withExtendedLifetime(window) {} }
        window.addSubview(list)
        list.frame = window.bounds
        let rows = (0..<10_000).map { Item(id: $0, photo: $0.isMultiple(of: 2)) }
        list.apply(rows)
        list.layoutIfNeeded()
        try await list.waitForUpdates()
        let initial = created
        let engine = try list.requireEngine()
        for step in 1...32 {
            let id = step * 300
            list.scrollToItem(id: id, animated: false)
            list.layoutIfNeeded()
            try await list.waitForUpdates()
            await nextTurn()
            let node = try #require(engine.itemNodeAtIndex(id) as? HostedNode<UIView>)
            let label = try #require(node.content as? UILabel)
            #expect(label.text == String(id))
        }
        print(
            "HYListView 10000 rows, 32 jumps: initial=\(initial) created=\(created) "
                + "bindings=\(bindings) cleaned=\(cleaned) reused=\(reused) stale=\(stale)")
        #expect(initial > 0 && initial < 100)
        #expect(reused > 0 && reused <= cleaned)
        // 一个屏幕保留当前批次，另一个批次等待退回池。即使允许额外预加载也不应持续增长。
        #expect(created <= 3 * 32)
        #expect(reused > created)
        #expect(stale == 0)
    }
}
