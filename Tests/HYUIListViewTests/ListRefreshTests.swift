import Testing
import UIKit

@testable import HYUIListView

@MainActor
struct ListRefreshTests {
    private struct Row: Identifiable, Equatable {
        let id: Int
    }

    private final class Indicator: UIView, HYListRefreshIndicator {
        var states: [HYListRefreshState] = []
        func update(_ state: HYListRefreshState) { states.append(state) }
    }

    private func makeList() -> HYListView<Row, UILabel> {
        let list = HYListView<Row, UILabel>(makeView: { UILabel() }, configure: { _, _ in })
        list.frame = CGRect(x: 0, y: 0, width: 320, height: 240)
        return list
    }

    @Test("宿主直接设 Frame 或使用外部约束时，连续缩放后的加载指示器布局一致")
    func hostLayoutCompatibility() {
        let host = UIView()
        let framed = makeList()
        let constrained = makeList()
        let first = Indicator()
        let second = Indicator()
        framed.loadMore = .init(makeIndicator: { first }, action: { _ in })
        constrained.loadMore = .init(makeIndicator: { second }, action: { _ in })
        host.addSubview(constrained)
        constrained.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            constrained.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            constrained.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            constrained.topAnchor.constraint(equalTo: host.topAnchor),
            constrained.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        #expect(framed.beginLoadingMore())
        #expect(constrained.beginLoadingMore())
        for width: CGFloat in [720, 320, 1024, 720] {
            host.frame = CGRect(x: 0, y: 0, width: width, height: 480)
            framed.frame = host.bounds
            framed.layoutIfNeeded()
            host.layoutIfNeeded()
            #expect(constrained.frame == host.bounds)
            #expect(!constrained.translatesAutoresizingMaskIntoConstraints)
            #expect(first.frame == second.frame)
            #expect(second.frame.width == width)
            #expect(second.frame.maxY == host.bounds.maxY)
        }
    }

    @Test("默认关闭，主动入口和重复回调都不会产生重复写入")
    func singleCommit() throws {
        let list = makeList()
        #expect(!list.beginRefreshing())
        #expect(!list.beginLoadingMore())
        var requests: [HYListRefreshRequest] = []
        list.pullToRefresh = .init { requests.append($0) }
        list.loadMore = .init { requests.append($0) }
        #expect(list.beginRefreshing())
        #expect(!list.beginRefreshing())
        #expect(!list.beginLoadingMore())
        #expect(requests.count == 1)
        let first = try #require(requests.first)
        var writes = 0
        let accepted = first.finish {
            writes += 1
            #expect(!first.isActive)
            #expect(!first.finish())
            #expect(!list.beginRefreshing())
            list.apply([Row(id: 1)])
        }
        #expect(accepted)
        #expect(list.beginRefreshing())
        let duplicate = first.finish(.noMoreData) { writes += 1 }
        #expect(!duplicate)
        #expect(writes == 1)
        #expect(!list.hasNoMoreData)
        #expect(list.isRefreshing)
        first.cancel()
        #expect(list.isRefreshing)
        list.pullToRefresh = nil
        #expect(!list.isRefreshing)
    }

    @Test("下拉优先于分页，即使取消函数同步回调或旧请求晚到也不会改写新数据")
    func refreshSupersedesPage() throws {
        let list = makeList()
        var page: HYListRefreshRequest?
        var refresh: HYListRefreshRequest?
        var cancellations = 0
        list.loadMore = .init { page = $0 }
        list.pullToRefresh = .init { refresh = $0 }
        #expect(list.beginLoadingMore())
        #expect(!list.beginLoadingMore())
        let old = try #require(page)
        old.onCancel {
            cancellations += 1
            #expect(!old.finish())
            #expect(!list.beginLoadingMore())
        }
        #expect(list.beginRefreshing())
        #expect(cancellations == 1)
        #expect(!list.isLoadingMore)
        let current = try #require(refresh)
        current.finish { list.apply([Row(id: 2)]) }
        let late = old.finish(.noMoreData) { list.apply([Row(id: 1)]) }
        #expect(!late)
        #expect(list.items == [Row(id: 2)])
        #expect(!list.hasNoMoreData)
        list.cancelLoading()
        #expect(cancellations == 1)
    }

    @Test("末页阻止分页，刷新失败保留末页，成功和手动重置都可解除")
    func exhaustion() {
        let list = makeList()
        var result = HYListRefreshResult.failure
        list.pullToRefresh = .init { $0.finish(result) }
        list.loadMore = .init { $0.finish(.noMoreData) }
        #expect(list.beginLoadingMore())
        #expect(list.hasNoMoreData)
        #expect(!list.beginLoadingMore())
        #expect(list.beginRefreshing())
        #expect(list.hasNoMoreData)
        result = .success
        #expect(list.beginRefreshing())
        #expect(!list.hasNoMoreData)
        #expect(list.beginLoadingMore())
        list.resetLoadMore()
        #expect(list.beginLoadingMore())
        #expect(list.hasNoMoreData)
    }

    @Test("更新数据源、复用分段页和重新配置都使旧请求失效")
    func replacement() throws {
        let list = makeList()
        var issued: HYListRefreshRequest?
        list.loadMore = .init { issued = $0 }
        #expect(list.beginLoadingMore())
        let first = try #require(issued)
        #expect(!list.apply([Row(id: 1), Row(id: 1)]))
        #expect(first.isActive)
        list.apply([Row(id: 3)])
        #expect(!first.finish())
        #expect(list.beginLoadingMore())
        let second = try #require(issued)
        list.replacePage(with: [Row(id: 3)], restoring: nil)
        #expect(!second.finish(.noMoreData))
        #expect(!list.hasNoMoreData)
        #expect(list.beginLoadingMore())
        let third = try #require(issued)
        list.loadMore = .init { $0.finish() }
        #expect(!third.finish())
        #expect(list.beginLoadingMore())
        #expect(!list.isLoadingMore)
    }

    @Test("第四个分类复用首个列表时，旧请求和加载配置不会带到新分类")
    func segmentReuse() throws {
        let pages = HYListSegmentedView<Row, Row, UILabel>(
            title: { String($0.id) }, items: { [$0] }, makeList: { self.makeList() })
        var issued: HYListRefreshRequest?
        pages.onPageBind = { segment, list in
            if segment.id == 0 {
                list.loadMorePreloadDistance = 80
                list.loadMore = .init { issued = $0 }
            }
        }
        pages.apply((0..<4).map { Row(id: $0) })
        pages.frame = CGRect(x: 0, y: 0, width: 320, height: 320)
        pages.layoutIfNeeded()
        let first = try #require(pages.selectedList)
        #expect(first.beginLoadingMore())
        let old = try #require(issued)
        for id in 1...3 { pages.select(id: id, animated: false) }
        #expect(first === pages.selectedList)
        #expect(first.loadMorePreloadDistance == nil)
        #expect(!first.beginLoadingMore())
        let accepted = old.finish { first.apply([]) }
        #expect(!accepted)
        #expect(first.items == [Row(id: 3)])
    }

    @Test("指示器按方向复用，窗口变化重新定位，重新配置只移除对应视图")
    func independentIndicators() {
        let list = makeList()
        let top = Indicator()
        let bottom = Indicator()
        list.pullToRefresh = .init(makeIndicator: { top }, action: { _ in })
        list.loadMore = .init(height: 36, makeIndicator: { bottom }, action: { _ in })
        #expect(list.beginLoadingMore())
        #expect(bottom.frame == CGRect(x: 0, y: 204, width: 320, height: 36))
        list.frame.size = CGSize(width: 520, height: 300)
        list.layoutIfNeeded()
        #expect(bottom.frame == CGRect(x: 0, y: 264, width: 520, height: 36))
        #expect(list.beginRefreshing())
        #expect(bottom.isHidden)
        #expect(top.states == [.loading])
        list.loadMore = nil
        #expect(bottom.superview == nil)
        #expect(list.isRefreshing)
        list.cancelLoading()
        #expect(top.states == [.loading, .idle])
    }

    @Test("回拉撤销、手势取消、残余回弹不触发，达到阈值只在松手时触发")
    func releaseThreshold() {
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 240))
        defer { withExtendedLifetime(host) {} }
        let coordinator = ListRefreshCoordinator(host: host)
        let indicator = Indicator()
        var creations = 0
        var requests = 0
        coordinator.configure(
            .top,
            with: .init(
                threshold: 50, height: 40,
                makeIndicator: {
                    creations += 1
                    return indicator
                }
            ) { request in
                requests += 1
                request.finish()
            })
        func pull(_ distance: CGFloat) {
            coordinator.scroll(
                offset: -distance, limit: 0, delta: -1, preloadDistance: nil,
                hasScrollableRows: false)
        }
        pull(80)
        #expect(creations == 0)
        coordinator.beginDrag(offset: 0, limit: 0)
        pull(25)
        pull(50)
        pull(25)
        coordinator.endDrag(cancelled: false)
        #expect(
            indicator.states == [.pulling(progress: 0.5), .ready, .pulling(progress: 0.5), .idle])
        coordinator.beginDrag(offset: 0, limit: 0)
        pull(60)
        coordinator.endDrag(cancelled: true)
        coordinator.beginDrag(offset: -55, limit: 0)
        pull(60)
        coordinator.endDrag(cancelled: false)
        #expect(requests == 0)
        coordinator.beginDrag(offset: 0, limit: 0)
        pull(50)
        pull(80)
        #expect(requests == 0)
        coordinator.endDrag(cancelled: false)
        coordinator.endDrag(cancelled: false)
        #expect(requests == 1)
        #expect(creations == 1)
        #expect(indicator.frame == CGRect(x: 0, y: 0, width: 320, height: 40))
        #expect(!indicator.isUserInteractionEnabled)
        #expect(indicator.states.suffix(2).elementsEqual([.loading, .finished(.success)]))
        coordinator.configure(.top, with: nil)
        #expect(indicator.superview == nil)
    }

    @Test("短列表需主动上拉，长列表预加载涵盖减速，同一手势即使同步失败也只触发一次")
    func paginationGesture() {
        let host = UIView()
        defer { withExtendedLifetime(host) {} }
        let coordinator = ListRefreshCoordinator(host: host)
        var count = 0
        coordinator.configure(
            .bottom,
            with: .init { request in
                count += 1
                request.finish(.failure)
            })
        func scroll(_ offset: CGFloat, limit: CGFloat, delta: CGFloat = 1) {
            coordinator.scroll(
                offset: offset, limit: limit, delta: delta, preloadDistance: 100,
                hasScrollableRows: limit > 0)
        }
        coordinator.beginDrag(offset: 0, limit: 0)
        scroll(70, limit: 0)
        #expect(count == 0)
        coordinator.endDrag(cancelled: false)
        #expect(count == 1)
        coordinator.beginDrag(offset: 400, limit: 500)
        scroll(410, limit: 500, delta: -10)
        scroll(380, limit: 500)
        coordinator.endDrag(cancelled: false)
        #expect(count == 1)
        scroll(410, limit: 500)
        scroll(510, limit: 500)
        #expect(count == 2)
        coordinator.beginDrag(offset: 400, limit: 500)
        scroll(420, limit: 500)
        scroll(600, limit: 500)
        coordinator.endDrag(cancelled: false)
        #expect(count == 3)
    }

    @Test("超时取消底层工作，超时后的结果和旧计时器都不影响重试")
    func timeout() throws {
        let list = makeList()
        var issued: HYListRefreshRequest?
        var cancellations = 0
        list.loadMore = .init { issued = $0 }
        #expect(list.beginLoadingMore())
        let first = try #require(issued)
        first.onCancel { cancellations += 1 }
        let host = UIView()
        defer { withExtendedLifetime(host) {} }
        let coordinator = ListRefreshCoordinator(host: host)
        coordinator.configure(.bottom, with: .init { issued = $0 })
        #expect(coordinator.begin(.bottom))
        let expired = try #require(issued)
        expired.onCancel { cancellations += 1 }
        coordinator.complete(expired, result: .failure, timedOut: true, updates: {})
        #expect(cancellations == 1)
        #expect(coordinator.begin(.bottom))
        #expect(!expired.finish(.noMoreData))
        #expect(!coordinator.complete(expired, result: .failure, timedOut: true, updates: {}))
        #expect(coordinator.activeEdge == .bottom)
        first.cancel()
        first.cancel()
        #expect(cancellations == 2)
    }
}
