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
