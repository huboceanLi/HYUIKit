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
