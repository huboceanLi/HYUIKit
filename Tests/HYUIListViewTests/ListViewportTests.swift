import Testing
import UIKit

@testable import HYUIListView

extension HYListView {
    /// 在宏外取出可选值，避免 Swift Testing 把闭包中的可选链错误地套在数组上。
    func requireEngine() throws -> HYListViewNode {
        // 吸顶页头启用时，滚动视图多一层裁切容器。
        let backing = (subviews + subviews.flatMap(\.subviews))
            .compactMap { $0 as? HYListViewBackingView }.first
        return try #require(backing?.target)
    }

    /// layoutIfNeeded 只提交布局事务。等前面的事务依次应用后，再断言可见行和位置。
    func waitForUpdates() async throws {
        let node = try requireEngine()
        await waitForListTransaction(node)
    }
}

@MainActor
func waitForListTransaction(_ node: HYListViewNode) async {
    await withCheckedContinuation { continuation in
        node.withTransaction { continuation.resume() }
    }
}

@MainActor
struct ListViewportTests {
    private struct Item: Identifiable, Equatable {
        let id: Int
        var version = 0
    }
    private typealias List = HYListView<Item, UILabel>
    private let rows = (0..<100).map { Item(id: $0) }

    private func makeList() -> List {
        let list = List(
            height: { _, _ in 50 }, makeView: { UILabel() },
            configure: { view, item in view.text = String(item.id) })
        list.frame = CGRect(x: 0, y: 0, width: 320, height: 200)
        return list
    }

    @Test("可见与预取各自去重，离窗释放，关闭观察后不再触发")
    func viewportLifecycle() async throws {
        let list = makeList()
        let node = try list.requireEngine()
        let window = UIWindow(frame: list.frame)
        defer { withExtendedLifetime(window) {} }
        var active = Set<Int>()
        var starts = [Int]()
        var ends = [Int]()
        var prefetched = Set<Int>()
        var cancellations = [Int]()
        list.onWillDisplay = { label, item in
            #expect(label.text == String(item.id))
            active.insert(item.id)
            starts.append(item.id)
        }
        list.onDidEndDisplaying = { _, item in
            active.remove(item.id)
            ends.append(item.id)
        }
        list.prefetch = .init(
            rows: 2,
            start: { batch in
                for item in batch {
                    let inserted = prefetched.insert(item.id).inserted
                    #expect(inserted)
                }
            },
            cancel: { batch in
                for item in batch {
                    let removed = prefetched.remove(item.id)
                    #expect(removed != nil)
                    cancellations.append(item.id)
                }
            })
        window.addSubview(list)
        list.apply(rows)
        list.layoutIfNeeded()
        await waitForListTransaction(node)
        #expect(active == [0, 1, 2, 3])
        #expect(prefetched == [4, 5])
        node.scroller.contentOffset.y = 50
        #expect(active == [1, 2, 3, 4])
        #expect(ends == [0])
        #expect(prefetched == [0, 5, 6])
        #expect(cancellations == [4])
        list.reconfigure(ids: [2])
        list.layoutIfNeeded()
        await waitForListTransaction(node)
        #expect(starts.count == 5)
        list.prefetch = nil
        #expect(prefetched.isEmpty)
        list.removeFromSuperview()
        #expect(active.isEmpty)
        #expect(ends.sorted() == starts.sorted())
    }

    @Test("同 ID 资源版本改变时先取消旧预取，隐藏列表不保留请求")
    func replacePrefetchedModel() async throws {
        let list = makeList()
        let node = try list.requireEngine()
        let window = UIWindow(frame: list.frame)
        defer { withExtendedLifetime(window) {} }
        var changes = [String]()
        list.prefetch = .init(
            rows: 1,
            start: { for item in $0 { changes.append("+\(item.id).\(item.version)") } },
            cancel: { for item in $0 { changes.append("-\(item.id).\(item.version)") } })
        window.addSubview(list)
        list.apply(rows)
        list.layoutIfNeeded()
        var next = rows
        next[4].version += 1
        list.apply(next)
        list.layoutIfNeeded()
        await waitForListTransaction(node)
        list.isHidden = true
        #expect(changes == ["+4.0", "-4.0", "+4.1", "-4.1"])
    }

    @Test("局部刷新合并重复 ID、跳过不存在的行，同轮插入后仍更新正确的节点")
    func localUpdates() async throws {
        var bound = [Int]()
        var tall = false
        let list = List(
            height: { item, _ in item.id == 1 && tall ? 70 : 50 },
            makeView: { UILabel() }, configure: { _, item in bound.append(item.id) })
        list.frame = CGRect(x: 0, y: 0, width: 360, height: 200)
        let node = try list.requireEngine()
        list.apply(rows)
        list.layoutIfNeeded()
        await waitForListTransaction(node)
        bound.removeAll()
        tall = true
        list.reconfigure(ids: [1, 1, 999])
        list.layoutIfNeeded()
        await waitForListTransaction(node)
        #expect(bound == [1])
        #expect(node.itemNodeAtIndex(1)?.apparentFrame.height == 70)
        bound.removeAll()
        list.reconfigure(ids: [2])
        list.apply([Item(id: -1)] + rows)
        list.layoutIfNeeded()
        await waitForListTransaction(node)
        #expect(bound.filter { $0 == 2 }.count == 1)
        #expect(list.items[3].id == 2)
    }

    @Test("上下锚点保留部分可见行的偏移，删除锚点时选取下一个存续行")
    func anchors() async throws {
        let list = makeList()
        let node = try list.requireEngine()
        list.apply(rows)
        list.layoutIfNeeded()
        await waitForListTransaction(node)
        node.scroller.contentOffset.y = 75
        let top = try #require(list.captureAnchor())
        let bottom = try #require(list.captureAnchor(at: .bottom))
        #expect(top == HYListAnchor(id: 1, offset: -25))
        #expect(bottom == HYListAnchor(id: 5, edge: .bottom, offset: 25))
        list.apply([Item(id: -1)] + rows, preserving: .top)
        list.layoutIfNeeded()
        await waitForListTransaction(node)
        #expect(list.captureAnchor() == top)
        list.apply(rows.filter { $0.id != 1 }, preserving: .top)
        list.layoutIfNeeded()
        await waitForListTransaction(node)
        #expect(!list.restoreAnchor(top))
        #expect(node.itemNodeAtIndex(1)?.apparentFrame.minY == 25)
        #expect(list.restoreAnchor(bottom))
        list.layoutIfNeeded()
        await waitForListTransaction(node)
        #expect(list.captureAnchor(at: .bottom) == bottom)
    }

    @Test("索引过滤失效项，支持读屏定位、窗口缩放、RTL 和外部约束")
    func sectionIndex() async throws {
        let list = makeList()
        let host = UIView(frame: list.frame)
        host.addSubview(list)
        list.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            list.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            list.topAnchor.constraint(equalTo: host.topAnchor),
            list.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        let node = try list.requireEngine()
        list.sectionIndex = [.init("A", id: 0), .init("?", id: 200), .init("C", id: 40)]
        list.apply(rows)
        host.layoutIfNeeded()
        list.layoutIfNeeded()
        let bar = try #require(list.subviews.compactMap { $0 as? ListSectionIndex }.first)
        #expect(bar.titles == ["A", "C"])
        #expect(bar.frame.maxX == host.bounds.width)
        bar.accessibilityIncrement()
        list.layoutIfNeeded()
        await waitForListTransaction(node)
        #expect(list.captureAnchor()?.id == 40)
        list.semanticContentAttribute = .forceRightToLeft
        host.frame.size = CGSize(width: 650, height: 300)
        host.layoutIfNeeded()
        list.layoutIfNeeded()
        #expect(list.frame == host.bounds)
        #expect(bar.frame.minX == 0)
        list.sectionIndex = []
        list.layoutIfNeeded()
        #expect(bar.superview == nil)
    }

    @Test("分段列表只展示可见分类，复用同 ID 的行时清除旧分类的回调和索引")
    func segmentReuse() async throws {
        let pages = HYListSegmentedView<Item, Item, UILabel>(
            title: { String($0.id) }, items: { _ in self.rows }, makeList: { self.makeList() })
        var active = [Int: Set<Int>]()
        var fetching = [Int: Set<Int>]()
        pages.onPageBind = { segment, list in
            let id = segment.id
            list.onWillDisplay = { _, row in active[id, default: []].insert(row.id) }
            list.onDidEndDisplaying = { _, row in active[id]?.remove(row.id) }
            if id == 0 {
                list.sectionIndex = [.init("A", id: 0)]
                list.prefetch = .init(
                    start: { fetching[id, default: []].formUnion($0.map(\.id)) },
                    cancel: { fetching[id]?.subtract($0.map(\.id)) })
            }
        }
        pages.frame = CGRect(x: 0, y: 0, width: 320, height: 320)
        let window = UIWindow(frame: pages.frame)
        defer { withExtendedLifetime(window) {} }
        window.addSubview(pages)
        pages.apply(Array(rows.prefix(4)))
        pages.layoutIfNeeded()
        let first = try #require(pages.selectedList)
        try await first.waitForUpdates()
        #expect(active[0]?.isEmpty == false)
        #expect(fetching[0]?.isEmpty == false)
        for id in 1...3 {
            pages.select(id: id, animated: false)
            pages.layoutIfNeeded()
            let current = try #require(pages.selectedList)
            try await current.waitForUpdates()
            #expect(active[id - 1]?.isEmpty == true)
            #expect(active[id]?.isEmpty == false)
            #expect(fetching[0]?.isEmpty == true)
        }
        #expect(pages.selectedList === first)
        #expect(first.sectionIndex.isEmpty)
        #expect(first.prefetch == nil)
    }

    @Test("滚动事件保留原生顺序和刷新留位，不替换内部代理")
    func scrollEvents() throws {
        let list = makeList()
        let node = try list.requireEngine()
        let scroll = node.scroller
        var events: [String] = []
        list.pullToRefresh = .init { _ in }
        list.onScroll = { event in
            switch event {
            case .willBeginDragging: events.append("begin")
            case .didScroll(_, let deltaY): if deltaY < 0 { events.append("scroll") }
            case .willEndDragging(_, let target): events.append("target \(Int(target.y))")
            case .didEndDragging(let decelerate): events.append("drag \(decelerate)")
            case .willBeginDecelerating: events.append("coast")
            case .didEndDecelerating: events.append("stop")
            case .didEndScrollingAnimation: events.append("animation")
            }
        }
        list.apply(rows)
        list.layoutIfNeeded()
        events.removeAll()
        node.scrollViewWillBeginDragging(scroll)
        scroll.contentOffset.y = -70
        var target = CGPoint.zero
        node.scrollViewWillEndDragging(scroll, withVelocity: .zero, targetContentOffset: &target)
        node.scrollViewDidEndDragging(scroll, willDecelerate: true)
        node.scrollViewWillBeginDecelerating(scroll)
        node.scrollViewDidEndDecelerating(scroll)
        node.scrollViewDidEndScrollingAnimation(scroll)
        #expect(
            events == ["begin", "scroll", "target -52", "drag true", "coast", "stop", "animation"])
        #expect(scroll.delegate === node)
        #expect(list.isRefreshing)
        list.cancelLoading()
    }

    @Test("连续往返滚动只更新视口与预取边界，离窗后清空并释放列表")
    func scrollingAndRelease() async throws {
        var visible = Set<Int>()
        var prefetched = Set<Int>()
        var appeared = 0
        var unbalanced = 0
        var peak = 0
        weak var released: List?
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 200))
        do {
            let list = makeList()
            released = list
            list.onWillDisplay = { label, item in
                appeared += 1
                if !visible.insert(item.id).inserted || label.text != String(item.id) {
                    unbalanced += 1
                }
            }
            list.onDidEndDisplaying = { _, item in
                if visible.remove(item.id) == nil { unbalanced += 1 }
            }
            list.prefetch = .init(
                rows: 4,
                start: { items in
                    for item in items where !prefetched.insert(item.id).inserted {
                        unbalanced += 1
                    }
                    peak = max(peak, prefetched.count)
                },
                cancel: { items in
                    for item in items where prefetched.remove(item.id) == nil {
                        unbalanced += 1
                    }
                })
            window.addSubview(list)
            let node = try list.requireEngine()
            list.apply(rows)
            list.layoutIfNeeded()
            await waitForListTransaction(node)
            // 每行高 50 点，每步 10 点。滚动期间只允许一行处于部分可见状态。
            for step in 1...240 {
                let y = min(step, 240 - step) * 10
                // 引擎会在首行离开加载窗口时重置虚拟坐标，手势始终在当前偏移上增减。
                node.scroller.contentOffset.y += step <= 120 ? 10 : -10
                await waitForListTransaction(node)
                let expected = Set((y / 50)...((y + 199) / 50))
                #expect(visible == expected, "step \(step)")
                #expect(prefetched.isDisjoint(with: visible))
            }
            print("HYListView 240 steps: appearances=\(appeared) prefetchPeak=\(peak)")
            #expect(appeared == 52)
            #expect(peak == 8)
            list.removeFromSuperview()
            #expect(visible.isEmpty)
            #expect(prefetched.isEmpty)
            #expect(unbalanced == 0)
        }
        await Task.yield()
        #expect(released == nil)
    }
}
