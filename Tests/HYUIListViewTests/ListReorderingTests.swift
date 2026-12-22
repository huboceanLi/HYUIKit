import Testing
import UIKit

@testable import HYUIListView

struct ListReorderingTests {
    private struct Row: Identifiable, Equatable {
        let id: Int
    }

    @MainActor
    @Test("默认不排序，配置重复赋值不叠加手势，真实换位才回调一次")
    func optIn() {
        let list = HYListView<Row, UILabel>(makeView: { UILabel() }, configure: { _, _ in })
        list.frame = CGRect(x: 0, y: 0, width: 320, height: 240)
        list.apply((0..<4).map { Row(id: $0) })
        list.layoutIfNeeded()
        #expect(!list.moveItem(from: 0, to: 1))
        let original = list.subviews.first?.gestureRecognizers?.count ?? 0
        var orders: [[Int]] = []
        for _ in 0..<2 {
            list.reordering = .init(onMove: { orders.append($0.map(\.id)) })
        }
        #expect(list.subviews.first?.gestureRecognizers?.count == original + 1)
        #expect(!list.moveItem(from: -1, to: 0))
        #expect(!list.moveItem(from: 0, to: 4))
        #expect(!list.moveItem(from: 2, to: 2))
        #expect(list.moveItem(from: 0, to: 3))
        #expect(list.items.map(\.id) == [1, 2, 3, 0])
        list.reordering = nil
        #expect(list.subviews.first?.gestureRecognizers?.count == original)
        #expect(!list.moveItem(from: 3, to: 0))
        #expect(orders == [[1, 2, 3, 0]])
    }

    @MainActor
    @Test("折叠页头不占业务索引，组头和锁定行不能被拖动或跨越")
    func fixedRows() {
        let list = HYListView<Row, UILabel>(
            isPinnedHeader: { $0.id == 3 }, makeView: { UILabel() }, configure: { _, _ in })
        list.frame = CGRect(x: 0, y: 0, width: 320, height: 480)
        list.setHeader(UIView(), height: 90, pinnedHeight: 30)
        var orders: [[Int]] = []
        list.reordering = .init(
            canMove: { $0.id != 1 }, hapticsEnabled: false,
            onMove: { orders.append($0.map(\.id)) })
        list.apply((0..<7).map { Row(id: $0) })
        #expect(!list.moveItem(from: 6, to: 4))
        list.layoutIfNeeded()
        #expect(!list.moveItem(from: 1, to: 0))
        #expect(!list.moveItem(from: 2, to: 1))
        #expect(!list.moveItem(from: 0, to: 2))
        #expect(!list.moveItem(from: 3, to: 4))
        #expect(!list.moveItem(from: 4, to: 2))
        #expect(list.moveItem(from: 6, to: 4))
        #expect(orders == [[0, 1, 2, 3, 6, 4, 5]])
        list.apply([Row(id: 10), Row(id: 11)])
        #expect(!list.moveItem(from: 0, to: 1))
        #expect(list.items.map(\.id) == [10, 11])
    }

    @Test("跨多行拖动不能跳过锁定行，反向回到原位后清空所有偏移")
    func gapStopsAtLocks() {
        var gap = ListReorderGap(source: 3, height: 50)
        func frame(_ index: Int) -> CGRect? {
            CGRect(x: 0, y: CGFloat(index) * 50, width: 320, height: 50)
        }
        func canMove(_ index: Int) -> Bool { (1...5).contains(index) }
        gap.update(center: 600, frame: frame, canMove: canMove)
        #expect(gap.destination == 5)
        #expect((0...6).map { gap.offset(at: $0) } == [0, 0, 0, 0, -50, -50, 0])
        gap.update(center: -100, frame: frame, canMove: canMove)
        #expect(gap.destination == 1)
        #expect((0...6).map { gap.offset(at: $0) } == [0, 50, 50, 0, 0, 0, 0])
        gap.update(center: 175, frame: frame, canMove: canMove)
        #expect(gap.destination == 3)
        #expect((0...6).allSatisfy { gap.offset(at: $0) == 0 })
    }

    @Test("不同高度按相邻行中线换位，临界点轻微抖动不重复触发")
    func variableHeights() {
        var gap = ListReorderGap(source: 0, height: 80)
        let neighbor = CGRect(x: 0, y: 80, width: 320, height: 40)
        func update(_ center: CGFloat) {
            gap.update(center: center, frame: { $0 == 1 ? neighbor : nil }, canMove: { _ in true })
        }
        update(60)
        #expect(gap.destination == 0)
        update(64)
        #expect(gap.destination == 1)
        #expect(gap.top(in: neighbor) == 40)
        update(59)
        #expect(gap.destination == 1)
        update(55)
        #expect(gap.destination == 0)
    }
}

extension ListReorderingTests {
    @Test("悬浮行上下对称限位，贴边后手指继续改变滚动速度")
    func previewEdges() {
        let viewport = ListReorderViewport(height: 480, rowHeight: 60)
        let top = viewport.center(for: -100)
        let bottom = viewport.center(for: 600)
        #expect(top >= 30)
        #expect(bottom <= 450)
        #expect(top + bottom == 480)
        #expect(viewport.center(for: 210) == 210)
        #expect(viewport.center(for: 20) == top)
        #expect(viewport.center(for: 460) == bottom)
        #expect(viewport.speed(at: 0) < viewport.speed(at: 20))
        #expect(viewport.speed(at: 20) < 0)
        #expect(viewport.speed(at: 460) == -viewport.speed(at: 20))
        #expect(viewport.speed(at: 480) > viewport.speed(at: 460))
        #expect(viewport.speed(at: 240) == 0)
        #expect(viewport.speed(at: -200) == viewport.speed(at: 0))
        let tall = ListReorderViewport(height: 120, rowHeight: 240)
        #expect(tall.center(for: -20) == 60)
        #expect(tall.center(for: 200) == 60)
        #expect(tall.scale == 0.5)
    }

    @MainActor
    @Test("跨组向上追加、向下插入空组，吸顶组头与折叠页头不计入行号", arguments: [true, false])
    func groupedMoves(pinned: Bool) {
        let list = HYListView<Row, UILabel>(
            isPinnedHeader: { pinned && $0.id < 0 },
            makeView: { UILabel() }, configure: { label, row in label.text = String(row.id) })
        list.frame = CGRect(x: 0, y: 0, width: 320, height: 480)
        list.setHeader(UIView(), height: 80, pinnedHeight: 20)
        var moves: [[IndexPath]] = []
        list.reordering = .grouped(
            isHeader: { $0.id < 0 },
            onMove: { moves.append([$0, $1]) })
        list.apply([-1, 10, 11, -2, 20, -3].map { Row(id: $0) })
        list.layoutIfNeeded()
        let second = IndexPath(row: 0, section: 1)
        let lastInFirst = IndexPath(row: 2, section: 0)
        let third = IndexPath(row: 0, section: 2)
        // 经过第二组组头，落在它的上方。
        #expect(list.moveItem(from: 4, to: 3))
        #expect(list.items.map(\.id) == [-1, 10, 11, 20, -2, -3])
        #expect(list.moveItem(from: lastInFirst, to: third))
        #expect(list.items.map(\.id) == [-1, 10, 11, -2, -3, 20])
        #expect(list.moveItem(from: third, to: second))
        #expect(list.items.map(\.id) == [-1, 10, 11, -2, 20, -3])
        #expect(moves == [[second, lastInFirst], [lastInFirst, third], [third, second]])
    }

    @MainActor
    @Test("分组排序拒绝组头、越界和锁定行，向下插入已有分组不偏移")
    func groupedBoundaries() {
        let list = HYListView<Row, UILabel>(makeView: { UILabel() }, configure: { _, _ in })
        list.frame = CGRect(x: 0, y: 0, width: 320, height: 480)
        var moves: [[IndexPath]] = []
        list.reordering = .grouped(
            isHeader: { $0.id < 0 }, canMove: { $0.id != 11 },
            onMove: { moves.append([$0, $1]) })
        list.apply([-1, 10, 11, 12, -2, 20, 21].map { Row(id: $0) })
        list.layoutIfNeeded()
        let first = IndexPath(row: 0, section: 0)
        let second = IndexPath(row: 0, section: 1)
        #expect(!list.moveItem(from: 4, to: 3))
        #expect(!list.moveItem(from: 1, to: 0))
        #expect(!list.moveItem(from: first, to: second))
        #expect(!list.moveItem(from: second, to: IndexPath(row: 2, section: 1)))
        #expect(!list.moveItem(from: second, to: IndexPath(row: 0, section: 2)))
        #expect(!list.moveItem(from: second, to: IndexPath()))
        #expect(!list.moveItem(from: second, to: second))
        let source = IndexPath(row: 2, section: 0)
        #expect(list.moveItem(from: source, to: second))
        #expect(list.items.map(\.id) == [-1, 10, 11, -2, 12, 20, 21])
        #expect(moves == [[source, second]])
    }
}
