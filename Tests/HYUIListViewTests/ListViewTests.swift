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
    func refreshPresentation() {
        var height: CGFloat = 48
        var lastHeight: CGFloat = 0
        let list = HYListView<Row, UILabel>(height: { _, _ in height }, makeView: { UILabel() },
                                             configure: { view, _ in lastHeight = view.bounds.height })
        list.frame = CGRect(x: 0, y: 0, width: 320, height: 120)
        let rows = [Row(id: 1)]
        list.apply(rows)
        list.layoutIfNeeded()
        #expect(lastHeight == 48)
        height = 80
        list.invalidatePresentation()
        list.layoutIfNeeded()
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
    func binding() throws {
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
        #expect(button.accessibilityCustomActions?.map(\.name) == ["收藏", "未读"])
        #expect(row.gestureRecognizers?.count == 1)
        rows[3].title = ""
        list.apply(rows)
        list.layoutIfNeeded()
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
