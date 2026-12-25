import Testing
import UIKit

@testable import HYUIListView

struct ListViewTests {
    private struct Row: Identifiable, Equatable {
        let id: Int
        var title = ""
    }

    @Test("删除和插入分别使用旧、新坐标，移动行不会重复更新")
    func mixedChanges() {
        let old = [Row(id: 1), Row(id: 2), Row(id: 3)]
        let new = [Row(id: 2, title: "更新"), Row(id: 4), Row(id: 1)]
        let changes = ListChanges(from: old, to: new)
        #expect(changes.removed == [0, 2])
        #expect(changes.inserted == [1, 2])
        #expect(changes.updated.map(\.old) == [1])
        #expect(changes.updated.map(\.new) == [0])
        #expect(ListChanges(from: new, to: new).isEmpty)
        #expect(ListChanges(from: new, to: []).removed == [0, 1, 2])
    }

    @Test("万行快照末行置顶仅删插一行，保留其他行及其更新坐标")
    func moveLastRowToTop() {
        let rows = (0..<10_000).map { Row(id: $0) }
        var reordered = rows
        let last = reordered.removeLast()
        reordered.insert(last, at: 0)
        reordered[500].title = "更新"
        let changes = ListChanges(from: rows, to: reordered)
        #expect(changes.removed == [9999])
        #expect(changes.inserted == [0])
        #expect(changes.updated.map(\.old) == [499])
        #expect(changes.updated.map(\.new) == [500])
    }

    @MainActor
    @Test("重复 ID 不覆盖已接受的快照，布局前的多次更新只绑定最后一份")
    func snapshotValidation() {
        var titles = [String]()
        let list = HYListView<Row, UILabel>(
            makeView: { UILabel() },
            configure: { label, row in
                label.text = row.title
                titles.append(row.title)
            })
        let row = Row(id: 1, title: "最后一份")
        #expect(list.apply([Row(id: 1)]))
        #expect(list.apply([row]))
        #expect(!list.apply([row, row]))
        #expect(list.items == [row])
        #expect(titles.isEmpty)
        list.frame = CGRect(x: 0, y: 0, width: 320, height: 100)
        list.layoutIfNeeded()
        #expect(titles == [row.title])
    }

    @MainActor
    @Test("展示配置更新时，相同模型也会重新绑定和测量")
    func refreshPresentation() async throws {
        var height: CGFloat = 48
        var lastHeight: CGFloat = 0
        let list = HYListView<Row, UILabel>(height: { _, _ in height }, makeView: { UILabel() },
                                             configure: { view, _ in lastHeight = view.bounds.height })
        list.frame = CGRect(x: 0, y: 0, width: 320, height: 120)
        let rows = [Row(id: 1)]
        list.apply(rows)
        list.layoutIfNeeded()
        try await list.waitForUpdates()
        #expect(lastHeight == 48)
        height = 80
        list.invalidatePresentation()
        list.layoutIfNeeded()
        try await list.waitForUpdates()
        #expect(lastHeight == 80)
        #expect(list.items == rows)
    }

    @MainActor
    @Test("首屏按需创建视图，非有限行高回退到默认值")
    func visibleRowsOnly() {
        var sizes = [CGSize]()
        let list = HYListView<Row, UILabel>(
            height: { _, _ in .nan }, makeView: { UILabel() },
            configure: {
                label, _ in sizes.append(label.bounds.size)
            })
        list.frame = CGRect(x: 0, y: 0, width: 320, height: 100)
        list.apply((0..<120).map { Row(id: $0) })
        list.layoutIfNeeded()
        #expect(!sizes.isEmpty && sizes.count < 120)
        #expect(sizes.allSatisfy { $0 == CGSize(width: 320, height: 52) })
    }

    @MainActor
    @Test("定位到组内时为吸顶组头留出空间，关闭时组头随行滚走", arguments: [true, false])
    func pinnedHeaderPosition(enabled: Bool) throws {
        var buttons: [Int: UIButton] = [:]
        let list = HYListView<Row, UIButton>(
            height: { row, _ in row.id.isMultiple(of: 6) ? 48 : 60 },
            isPinnedHeader: { enabled && $0.id.isMultiple(of: 6) },
            makeView: { UIButton(type: .system) },
            configure: { button, row in buttons[row.id] = button }
        )
        list.frame = CGRect(x: 0, y: 0, width: 320, height: 180)
        list.apply((0..<18).map { Row(id: $0) })
        list.scrollToItem(id: 8, animated: false)
        list.layoutIfNeeded()

        let target = try #require(buttons[8])
        let targetFrame = target.convert(target.bounds, to: list)
        #expect(targetFrame.minY == (enabled ? 48 : 0))
        let header = try #require(buttons[6])
        let headerFrame = header.convert(header.bounds, to: list)
        if enabled {
            #expect(headerFrame == CGRect(x: 0, y: 0, width: 320, height: 48))
            #expect(list.hitTest(CGPoint(x: 20, y: 20), with: nil) === header)
        } else {
            #expect(headerFrame.maxY <= 0)
        }
    }
}

@MainActor
struct ListSwipeTests {
    private final class ProgressView: UIView, HYListSwipeActionContent {
        var values: [CGFloat] = []

        func updateRevealProgress(_ progress: CGFloat) {
            values.append(progress)
        }
    }

    @Test("默认禁用全滑，慢拖看距离，快拖看方向，取消优先于执行")
    func settling() {
        let actions = [HYListSwipeAction(title: "切换") {}]
        let basic = ListSwipeMotion(rowWidth: 320, actions: actions, allowsFullSwipe: false)
        #expect(basic.destination(distance: 39, velocity: 0, cancelled: false) == .closed)
        #expect(basic.destination(distance: 40, velocity: 0, cancelled: false) == .open)
        #expect(basic.destination(distance: 15, velocity: 400, cancelled: false) == .open)
        #expect(basic.destination(distance: 310, velocity: 0, cancelled: false) == .open)
        let full = ListSwipeMotion(rowWidth: 320, actions: actions, allowsFullSwipe: true)
        #expect(full.destination(distance: 240, velocity: 0, cancelled: false) == .perform)
        #expect(full.destination(distance: 240, velocity: -400, cancelled: false) == .closed)
        #expect(full.destination(distance: 240, velocity: 400, cancelled: true) == .closed)
        let narrow = ListSwipeMotion(rowWidth: 44, actions: actions, allowsFullSwipe: true)
        #expect(narrow.destination(distance: 100, velocity: 400, cancelled: false) == .closed)
    }

    @Test("空操作和吸顶组头不装行手势，重新绑定保留业务辅助操作")
    func binding() async throws {
        var buttons: [Int: UIButton] = [:]
        let list = HYListView<ListViewRow, UIButton>(
            isPinnedHeader: { $0.id == 0 },
            swipeActions: { row in
                if row.id == 1 { return nil }
                if row.title.isEmpty { return HYListSwipeActions() }
                return HYListSwipeActions(leading: [HYListSwipeAction(title: row.title) {}])
            },
            makeView: {
                let button = UIButton(type: .system)
                button.accessibilityCustomActions = [
                    UIAccessibilityCustomAction(name: "收藏") { _ in true }
                ]
                return button
            },
            configure: { button, row in buttons[row.id] = button })
        list.frame = CGRect(x: 0, y: 0, width: 320, height: 300)
        var rows = (0...3).map { ListViewRow(id: $0, title: $0 == 2 ? "" : "已读") }
        list.apply(rows)
        list.layoutIfNeeded()
        try await list.waitForUpdates()
        for id in 0...2 {
            let button = try #require(buttons[id])
            #expect(button.accessibilityCustomActions?.map(\.name) == ["收藏"])
            #expect(!(button.superview?.superview is ListSwipeRow))
        }
        let button = try #require(buttons[3])
        let row = try #require(button.superview?.superview as? ListSwipeRow)
        rows[3].title = "未读"
        list.apply(rows)
        list.layoutIfNeeded()
        try await list.waitForUpdates()
        #expect(button.accessibilityCustomActions?.map(\.name) == ["收藏", "未读"])
        #expect(row.gestureRecognizers?.count == 1)
        rows[3].title = ""
        list.apply(rows)
        list.layoutIfNeeded()
        try await list.waitForUpdates()
        #expect(button.accessibilityCustomActions?.map(\.name) == ["收藏"])
        #expect(row.superview == nil)
    }

    private struct ListViewRow: Identifiable, Equatable {
        let id: Int
        var title: String
    }

    @Test("只创建滑出侧的自定义视图，关闭重置进度，旧按钮不能操作下一次绑定")
    func customContent() throws {
        var views: [ProgressView] = []
        var taps = 0
        let action = HYListSwipeAction(
            title: "静音",
            makeContentView: {
                let view = ProgressView()
                views.append(view)
                return view
            },
            handler: { taps += 1 })
        let row = makeRow(coordinator: ListSwipeCoordinator())
        row.bind(HYListSwipeActions(trailing: [action]))
        row.beginDrag(towardRight: true)
        #expect(views.isEmpty)
        row.beginDrag(towardRight: false)
        row.updateDrag(translation: -40)
        row.updateDrag(translation: -80)
        row.endDrag(velocity: 0, cancelled: false)
        let view = try #require(views.first)
        let button = try #require(view.superview as? UIButton)
        #expect(views.count == 1)
        #expect(view.values == [0, 0.5, 1])
        button.sendActions(for: .primaryActionTriggered)
        row.unbind()
        #expect(view.values.last == 0)
        #expect(taps == 1)
        row.bind(HYListSwipeActions(trailing: [action]))
        row.beginDrag(towardRight: false)
        row.updateDrag(translation: -80)
        row.endDrag(velocity: 0, cancelled: false)
        button.sendActions(for: .primaryActionTriggered)
        #expect(taps == 1)
        row.close(animated: false)
    }

    @Test("同一行触点范围与多行并发互相独立，切换规则清除拖动状态")
    func simultaneousRows() throws {
        let coordinator = ListSwipeCoordinator()
        let first = makeRow(coordinator: coordinator)
        let second = makeRow(coordinator: coordinator)
        let actions = HYListSwipeActions(leading: [HYListSwipeAction(title: "已读") {}])
        first.bind(actions)
        second.bind(actions)
        let pan = try #require(first.gestureRecognizers?.first as? UIPanGestureRecognizer)
        #expect(pan.minimumNumberOfTouches == 1 && pan.maximumNumberOfTouches == 1)
        first.beginDrag(towardRight: true)
        second.beginDrag(towardRight: true)
        #expect(first.isDragging && !second.isDragging)
        first.updateDrag(translation: 80)
        first.endDrag(velocity: 0, cancelled: false)
        #expect(first.isRevealed)
        second.beginDrag(towardRight: true)
        #expect(!first.isRevealed && second.isDragging)
        coordinator.policy = HYListSwipeTouchPolicy(
            touchesPerRow: 2...2, allowsSimultaneousRows: true)
        #expect(!second.isDragging)
        #expect(pan.minimumNumberOfTouches == 2 && pan.maximumNumberOfTouches == 2)
        first.beginDrag(towardRight: true)
        second.beginDrag(towardRight: true)
        #expect(first.isDragging && second.isDragging)
        coordinator.closeAll(animated: false)
        #expect(!first.isDragging && !second.isDragging)
    }

    @Test("从右到左布局镜像首尾方向，取消不触发回调，全滑只执行最外侧一次")
    func mirroredActions() {
        let row = makeRow(coordinator: ListSwipeCoordinator())
        row.semanticContentAttribute = .forceRightToLeft
        var performed: [String] = []
        row.bind(
            HYListSwipeActions(
                leading: [
                    HYListSwipeAction(title: "已读") { performed.append("已读") },
                    HYListSwipeAction(title: "删除") { performed.append("删除") },
                ],
                trailing: [HYListSwipeAction(title: "静音") { performed.append("静音") }],
                allowsFullSwipe: true))
        for cancelled in [true, false] {
            row.beginDrag(towardRight: false)
            row.updateDrag(translation: -260)
            row.endDrag(velocity: -400, cancelled: cancelled)
            row.close(animated: false)
        }
        #expect(performed == ["已读"])
    }

    private func makeRow(coordinator: ListSwipeCoordinator) -> ListSwipeRow {
        let row = ListSwipeRow(content: UIButton(type: .system), coordinator: coordinator)
        row.frame = CGRect(x: 0, y: 0, width: 320, height: 60)
        row.semanticContentAttribute = .forceLeftToRight
        return row
    }
}

@MainActor
struct SegmentedListTests {
    private struct Channel: Identifiable, Equatable {
        let id: Int
        var name: String { "频道 \(id)" }
    }

    private struct Story: Identifiable, Equatable {
        let id: Int
        let channel: Int
    }

    private typealias Segments = HYListSegmentedView<Channel, Story, UILabel>

    @Test("首屏只绑定选中分类，跨页跳转不加载中间页，反复切换最多创建三个列表")
    func boundedReuse() throws {
        var created = 0
        var loaded = [Int]()
        var changes = [Int]()
        let view = Segments(
            title: { $0.name },
            items: { channel in
                loaded.append(channel.id)
                return [Story(id: 0, channel: channel.id)]
            },
            makeList: {
                created += 1
                return HYListView(
                    makeView: { UILabel() },
                    configure: { label, row in
                        label.text = String(row.channel)
                    })
            })
        let channels = (0..<100).map { Channel(id: $0) }
        view.onSelectionChange = { changes.append($0) }
        #expect(view.apply(channels, selectedID: 2))
        #expect(loaded.isEmpty)
        view.frame = CGRect(x: 0, y: 0, width: 320, height: 320)
        view.layoutIfNeeded()
        let first = try #require(view.selectedList)
        #expect(loaded == [2])
        view.select(id: 99, animated: false)
        view.select(id: 99, animated: false)
        #expect(loaded == [2, 99])
        #expect(changes == [99])
        view.select(id: 17, animated: false)
        view.select(id: 33, animated: false)
        #expect(view.selectedList === first)
        #expect(first.items.first?.channel == 33)
        for id in 0..<100 { view.select(id: id, animated: false) }
        #expect(created == 3)
        #expect(view.selectedID == 99)
    }

    @Test("相同快照、重排与尺寸变化保留实例，重复分类和无效选择不覆盖当前页")
    func stableSelection() throws {
        var requests = [Int]()
        let view = Segments(
            title: { $0.name },
            items: { channel in
                requests.append(channel.id)
                return []
            },
            makeList: { HYListView(makeView: { UILabel() }, configure: { _, _ in }) })
        let a = Channel(id: 1)
        let b = Channel(id: 2)
        let c = Channel(id: 3)
        view.frame = CGRect(x: 0, y: 0, width: 700, height: 300)
        view.apply([a, b, c], selectedID: 2)
        view.layoutIfNeeded()
        let original = try #require(view.selectedList)
        view.apply([a, b, c])
        view.apply([b, c, a])
        view.indicator = .capsule
        view.frame.size.width = 260
        view.layoutIfNeeded()
        #expect(view.selectedList === original)
        #expect(!view.apply([a, a]))
        #expect(!view.apply([a, c], selectedID: 2))
        #expect(!view.select(id: 42))
        #expect(view.selectedID == 2)
        view.reload(id: 1)
        #expect(requests == [2])
        view.reload(id: 2)
        #expect(requests == [2, 2])
        view.apply([c, a])
        view.layoutIfNeeded()
        #expect(view.selectedID == 3)
        view.apply([])
        view.layoutIfNeeded()
        #expect(view.selectedID == nil)
        #expect(view.selectedList == nil)
    }

    @Test("回收后按首行 ID 恢复阅读位置，其他分类使用相同行 ID 时从顶部开始")
    func readingPosition() async throws {
        let view = Segments(
            title: { $0.name },
            items: { channel in (0..<120).map { Story(id: $0, channel: channel.id) } },
            makeList: { HYListView(makeView: { UILabel() }, configure: { _, _ in }) })
        view.frame = CGRect(x: 0, y: 0, width: 320, height: 300)
        view.apply((0...4).map { Channel(id: $0) })
        view.layoutIfNeeded()
        let first = try #require(view.selectedList)
        first.scrollToItem(id: 40, animated: false)
        first.layoutIfNeeded()
        try await first.waitForUpdates()
        let anchor = try #require(first.readingPosition)
        #expect(anchor.id == 40)
        for id in 1...3 { view.select(id: id, animated: false) }
        try await first.waitForUpdates()
        #expect(view.selectedList === first)
        #expect(first.readingPosition?.id == 0)
        view.select(id: 0, animated: false)
        try await view.selectedList?.waitForUpdates()
        #expect(view.selectedList?.readingPosition?.id == anchor.id)
        #expect(view.selectedList?.readingPosition?.top == anchor.top)
        // 新快照已经移除了阅读锚点，回退到当前数据的第一行。
        first.replacePage(with: [Story(id: 7, channel: 4)], restoring: anchor)
        first.layoutIfNeeded()
        try await first.waitForUpdates()
        #expect(first.readingPosition?.id == 7)
    }

    @Test("滑动中不提前回调，取消和多次结束不重复通知，RTL 使用镜像页码", arguments: [false, true])
    func interactiveSelection(rtl: Bool) throws {
        let view = Segments(
            title: { $0.name }, items: { _ in [] },
            makeList: { HYListView(makeView: { UILabel() }, configure: { _, _ in }) })
        view.semanticContentAttribute = rtl ? .forceRightToLeft : .forceLeftToRight
        view.frame = CGRect(x: 0, y: 0, width: 320, height: 300)
        view.apply([Channel(id: 1), Channel(id: 2)])
        var changes: [Int] = []
        view.onSelectionChange = { changes.append($0) }
        view.layoutIfNeeded()
        let pager = try #require(view.subviews.compactMap { $0 as? ListSegmentPager }.first)
        let start: CGFloat = rtl ? 320 : 0
        #expect(pager.contentOffset.x == start)
        pager.contentOffset.x = 160
        #expect(changes.isEmpty)
        pager.contentOffset.x = start
        pager.scrollViewDidEndDragging(pager, willDecelerate: false)
        #expect(changes.isEmpty)
        pager.contentOffset.x = 320 - start
        pager.scrollViewDidEndDecelerating(pager)
        pager.scrollViewDidEndScrollingAnimation(pager)
        #expect(changes == [2])
    }

    @Test("宽窗等分，窄窗使用自然宽度，指示器在不等宽分类之间插值")
    func titleMetrics() {
        let wide = ListSegmentMetrics(widths: [60, 100], size: CGSize(width: 300, height: 48))
        #expect(wide.frames.map(\.width) == [150, 150])
        let narrow = ListSegmentMetrics(widths: [60, 100], size: CGSize(width: 120, height: 48))
        #expect(narrow.frames.map(\.width) == [60, 100])
        #expect(narrow.frame(at: 0.5) == CGRect(x: 30, y: 0, width: 80, height: 48))
        #expect(narrow.frame(at: 10) == narrow.frames.last)
    }
}

@MainActor
struct ListHeaderTests {
    private struct Item: Identifiable, Equatable { let id: Int }
    private typealias Page = HYListView<Item, UILabel>

    private final class Indicator: UIView, HYListSegmentIndicatorContent {
        var context: HYListSegmentIndicatorContext?
        func updateIndicator(_ context: HYListSegmentIndicatorContext) {
            self.context = context
        }
    }

    private func scroller(in view: UIView) -> HYListViewScroller? {
        if let result = view as? HYListViewScroller { return result }
        for child in view.subviews {
            if let result = scroller(in: child) { return result }
        }
        return nil
    }

    @Test("页头兼容业务内部约束和按宽度手动测量，重排时不写入宿主约束")
    func headerMeasurement() {
        final class ManualHeader: UIView {
            override func sizeThatFits(_ size: CGSize) -> CGSize {
                CGSize(width: size.width, height: size.width < 400 ? 120 : 80)
            }
        }
        let list = Page(makeView: { UILabel() }, configure: { _, _ in })
        let manual = ManualHeader()
        list.headerView = manual
        for width: CGFloat in [640, 320, 640] {
            list.frame = CGRect(x: 0, y: 0, width: width, height: 500)
            list.layoutIfNeeded()
            #expect(manual.bounds.height == (width < 400 ? 120 : 80))
        }
        let custom = UIView()
        let height = custom.heightAnchor.constraint(equalToConstant: 96)
        height.isActive = true
        list.headerView = custom
        list.layoutIfNeeded()
        #expect(custom.bounds.height == 96)
        height.constant = 128
        list.invalidateHeaderLayout()
        list.layoutIfNeeded()
        #expect(custom.bounds.height == 128)
        #expect(height.isActive)
        // 系统可能生成宿主自身的尺寸约束，组件不得为传入的页头安装位置约束。
        #expect(!list.constraints.contains { $0.firstItem === custom || $0.secondItem === custom })
    }

    @Test("滚过吸顶点后剩余位移继续移动正文，反向滑动复用同一个纵向手势")
    func continuousScroll() throws {
        var labels: [Int: UILabel] = [:]
        let list = Page(makeView: { UILabel() }, configure: { labels[$1.id] = $0 })
        let profile = UIView()
        list.setHeader(profile, height: 160, pinnedHeight: 40)
        list.frame = CGRect(x: 0, y: 0, width: 320, height: 500)
        list.apply((0..<100).map { Item(id: $0) })
        list.layoutIfNeeded()
        let scroll = try #require(scroller(in: list))
        let pan = scroll.panGestureRecognizer
        let first = try #require(labels[0])
        var progress: [CGFloat] = []
        list.onHeaderProgressChange = { progress.append($0) }
        for y: CGFloat in [60, 120, 144, 120, 60, 0] {
            scroll.contentOffset.y = y
            #expect(first.convert(first.bounds, to: list).minY == 160 - y)
            #expect(profile.frame.minY == -min(120, y))
            #expect(scroll.panGestureRecognizer === pan)
            #expect(pan.view === list)
        }
        #expect(progress == [0.5, 1, 0.5, 0])
        #expect(list.items.count == 100)
    }

    @Test("空列表和短列表也有完整的折叠行程，移除页头不保留额外滚动范围", arguments: [0, 2])
    func shortContent(count: Int) async throws {
        let list = Page(makeView: { UILabel() }, configure: { _, _ in })
        list.frame = CGRect(x: 0, y: 0, width: 320, height: 480)
        let header = UIView()
        list.setHeader(header, height: 180, pinnedHeight: 60)
        list.apply((0..<count).map { Item(id: $0) })
        list.layoutIfNeeded()
        try await list.waitForUpdates()
        let scroll = try #require(scroller(in: list))
        #expect(scroll.contentSize.height == 540)
        scroll.contentOffset.y = 120
        #expect(header.frame.minY == -120)
        list.headerView = nil
        list.layoutIfNeeded()
        try await list.waitForUpdates()
        #expect(header.superview == nil)
        #expect(scroll.contentSize.height <= 480)
        #expect(list.items.count == count)
    }

    @Test("共享单份页头，翻页同步半收起进度，停稳后只允许当前页更新页头")
    func sharedHeader() throws {
        let pages = HYListSegmentedView<Item, Item, UILabel>(
            title: { String($0.id) },
            items: { section in section.id == 1 ? [] : (0..<60).map { Item(id: $0) } },
            makeList: { Page(makeView: { UILabel() }, configure: { _, _ in }) })
        let profile = UIView()
        pages.setHeader(profile, height: 200)
        pages.frame = CGRect(x: 0, y: 0, width: 320, height: 560)
        pages.apply((0..<6).map { Item(id: $0) })
        pages.layoutIfNeeded()
        let first = try #require(pages.selectedList)
        let original = try #require(scroller(in: first))
        original.contentOffset.y = 100
        let bar = try #require(pages.subviews.compactMap { $0 as? ListSegmentBar }.first)
        #expect(bar.frame.minY == 100)
        pages.select(id: 1, animated: false)
        let empty = try #require(pages.selectedList)
        let active = try #require(scroller(in: empty))
        #expect(active.panGestureRecognizer.view === pages)
        #expect(original.panGestureRecognizer.view !== pages)
        #expect(empty.collapsedDistance == 100)
        original.contentOffset.y = 40
        #expect(bar.frame.minY == 100)
        active.contentOffset.y = 200
        #expect(bar.frame.minY == 0)
        pages.select(id: 4, animated: false)
        #expect(pages.headerView === profile)
        #expect(pages.selectedList?.collapsedDistance == 200)
    }

    @Test("翻页预览取消后，再次吸顶进入该分类仍能恢复原来的阅读行")
    func cancelledPreview() async throws {
        let pages = HYListSegmentedView<Item, Item, UILabel>(
            title: { String($0.id) },
            items: { _ in (0..<100).map { Item(id: $0) } },
            makeList: { Page(makeView: { UILabel() }, configure: { _, _ in }) })
        pages.semanticContentAttribute = .forceLeftToRight
        pages.setHeader(UIView(), height: 200)
        pages.frame = CGRect(x: 0, y: 0, width: 320, height: 600)
        pages.apply([Item(id: 0), Item(id: 1)])
        pages.layoutIfNeeded()
        let first = try #require(pages.selectedList)
        let scroll = try #require(scroller(in: first))
        scroll.contentOffset.y = 200
        try await first.waitForUpdates()
        pages.select(id: 1, animated: false)
        try await pages.selectedList?.waitForUpdates()
        let second = try #require(pages.selectedList)
        second.scrollToItem(id: 30, animated: false)
        second.layoutIfNeeded()
        try await second.waitForUpdates()
        pages.select(id: 0, animated: false)
        scroll.contentOffset.y = 100
        let pager = try #require(pages.subviews.compactMap { $0 as? ListSegmentPager }.first)
        pager.contentOffset.x = 90
        try await second.waitForUpdates()
        #expect(second.collapsedDistance == 100)
        pager.contentOffset.x = 0
        pager.scrollViewDidEndDragging(pager, willDecelerate: false)
        scroll.contentOffset.y = 200
        try await first.waitForUpdates()
        pages.select(id: 1, animated: false)
        try await pages.selectedList?.waitForUpdates()
        #expect(second.readingPosition?.id == 30)
    }

    @Test("自定义指示器复用同一视图，逆向回拖、RTL、换样式和隐藏均使用当前状态")
    func customIndicator() throws {
        let bar = ListSegmentBar(frame: CGRect(x: 0, y: 0, width: 300, height: 48))
        let view = Indicator()
        bar.indicator = .custom(view)
        bar.setTitles(["甲", "乙", "丙"], traits: bar.traitCollection)
        bar.layoutIfNeeded()
        let host = try #require(view.superview)
        bar.show(0.75)
        #expect(view.context?.progress == 0.75)
        #expect(host.frame.minX == 75)
        bar.show(0.25)
        #expect(view.context?.progress == 0.25)
        #expect(view.superview === host)
        bar.rightToLeft = true
        bar.show(2)
        bar.show(1.5)
        #expect(view.context?.fromIndex == 0)
        #expect(view.context?.toIndex == 1)
        #expect(view.context?.fromFrame.minX == 200)
        #expect(view.context?.toFrame.minX == 100)
        bar.indicator = .underline(width: 20, height: 4, bottomInset: 2)
        #expect(view.superview == nil)
        #expect(host.frame == CGRect(x: 190, y: 42, width: 20, height: 4))
        bar.indicator = .none
        #expect(host.isHidden)
    }
}
