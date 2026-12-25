import Testing
import UIKit

@_spi(Engine) @testable import HYUIScrollCore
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

    private func scroller(in view: UIView) -> HYListViewScroller? {
        if let scroll = view as? HYListViewScroller { return scroll }
        for child in view.subviews {
            if let scroll = scroller(in: child) { return scroll }
        }
        return nil
    }

    private func skeleton(in view: UIView) -> ListSkeletonView? {
        if let skeleton = view as? ListSkeletonView { return skeleton }
        for child in view.subviews {
            if let skeleton = skeleton(in: child) { return skeleton }
        }
        return nil
    }

    @Test("骨架不创建业务行，重复显示和非法快照均保留原视图，真实行到达后移除")
    func skeletonSnapshots() async throws {
        var created = 0
        let list = HYListView<Row, UILabel>(
            makeView: {
                created += 1
                return UILabel()
            }, configure: { _, _ in })
        list.frame = CGRect(x: 0, y: 0, width: 320, height: 240)
        list.showSkeleton()
        #expect(!list.isShowingSkeleton)
        list.skeleton = .avatarAndText()
        list.showSkeleton()
        list.layoutIfNeeded()
        try await list.waitForUpdates()
        let first = try #require(skeleton(in: list))
        #expect(!first.isUserInteractionEnabled)
        #expect(first.accessibilityElementsHidden)
        list.showSkeleton()
        list.skeleton = .thumbnailAndText()
        #expect(!list.apply([Row(id: 1), Row(id: 1)]))
        list.layoutIfNeeded()
        try await list.waitForUpdates()
        #expect(skeleton(in: list) === first)
        #expect(list.isShowingSkeleton)
        #expect(list.items.isEmpty)
        #expect(created == 0)
        #expect(list.apply([Row(id: 1)]))
        #expect(!list.isShowingSkeleton)
        list.layoutIfNeeded()
        try await list.waitForUpdates()
        #expect(first.superview == nil)
        #expect(created > 0)
        list.showSkeleton()
        #expect(!list.isShowingSkeleton)
        #expect(list.items == [Row(id: 1)])
    }

    @Test("未提交快照时隐藏骨架保持空白，空快照和取消加载恢复空页面")
    func skeletonEmptyState() throws {
        let list = makeList()
        let empty = UIButton(type: .system)
        list.emptyView = empty
        list.skeleton = .text()
        list.showSkeleton()
        list.layoutIfNeeded()
        list.hideSkeleton()
        list.layoutIfNeeded()
        #expect(empty.superview == nil)
        #expect(skeleton(in: list) == nil)
        list.showSkeleton()
        list.layoutIfNeeded()
        list.apply([])
        list.layoutIfNeeded()
        #expect(empty.isDescendant(of: list))
        #expect(skeleton(in: list) == nil)
        list.showSkeleton()
        list.layoutIfNeeded()
        #expect(empty.superview == nil)
        let scroll = try #require(scroller(in: list))
        var calls = 0
        list.pullToRefresh = .init { _ in calls += 1 }
        list.loadMore = .init { _ in calls += 1 }
        #expect(!list.beginRefreshing())
        #expect(!list.beginLoadingMore())
        _ = release(scroll, at: -90)
        _ = release(scroll, at: 90)
        #expect(calls == 0)
        list.skeleton = nil
        list.layoutIfNeeded()
        #expect(empty.isDescendant(of: list))
        #expect(list.beginRefreshing())
        list.skeleton = .text()
        list.showSkeleton()
        #expect(!list.isShowingSkeleton)
        #expect(calls == 1)
        list.cancelLoading()
    }

    @Test("自定义骨架铺满页头以下区域，跟随折叠，布局不变时不重复计算")
    func skeletonHeaderAndLayout() throws {
        let list = makeList()
        list.setHeader(UIView(), height: 100, pinnedHeight: 40)
        var indices: [Int] = []
        list.skeleton = .custom(rowHeight: 60) { context in
            indices.append(context.index)
            return [.roundedRect(CGRect(x: 8, y: 4, width: 80, height: 10), cornerRadius: 5)]
        }
        list.showSkeleton()
        list.layoutIfNeeded()
        let view = try #require(skeleton(in: list))
        indices.removeAll()
        list.invalidatePresentation()
        list.layoutIfNeeded()
        view.layoutIfNeeded()
        #expect(indices == [0, 1, 2])
        #expect(view.convert(view.bounds, to: list).minY == 100)
        #expect(view.bounds.height == 140)
        view.setNeedsLayout()
        view.layoutIfNeeded()
        #expect(indices.count == 3)
        let scroll = try #require(scroller(in: list))
        scroll.contentOffset.y = 60
        #expect(view.convert(view.bounds, to: list).minY == 40)
        #expect(view.bounds.height == 200)
        view.layoutIfNeeded()
        #expect(indices.last == 3)
    }

    @Test("骨架模板镜像布局，扫光仅在窗口内运行，关闭动画后保留遮罩")
    func skeletonDrawing() throws {
        let template = HYListSkeleton.avatarAndText(rowHeight: 76)
        let size = CGSize(width: 320, height: 76)
        let traits = UITraitCollection()
        let left = template.path(size: size, direction: .leftToRight, traits: traits)
        let right = template.path(size: size, direction: .rightToLeft, traits: traits)
        #expect(left.contains(CGPoint(x: 40, y: 38)))
        #expect(!left.contains(CGPoint(x: 280, y: 38)))
        #expect(right.contains(CGPoint(x: 280, y: 38)))
        #expect(!right.contains(CGPoint(x: 40, y: 38)))
        let view = ListSkeletonView(template)
        view.frame = CGRect(origin: .zero, size: size)
        view.layoutIfNeeded()
        let band = try #require(view.layer.sublayers?.first as? CAGradientLayer)
        #expect(band.animation(forKey: "sweep") == nil)
        let window = UIWindow(frame: view.frame)
        window.addSubview(view)
        view.layoutIfNeeded()
        let animating = band.animation(forKey: "sweep") != nil
        #expect(animating == !UIAccessibility.isReduceMotionEnabled)
        if animating {
            let start = try #require(band.animation(forKey: "sweep")?.beginTime)
            view.frame.size.width = 640
            view.layoutIfNeeded()
            #expect(band.animation(forKey: "sweep")?.beginTime == start)
        }
        view.removeFromSuperview()
        #expect(band.animation(forKey: "sweep") == nil)
        window.addSubview(view)
        view.configuration.animation = .pulse()
        view.layoutIfNeeded()
        let pulsing = view.layer.mask?.animation(forKey: "pulse") != nil
        #expect(pulsing == !UIAccessibility.isReduceMotionEnabled)
        view.configuration.animation = .none
        view.layoutIfNeeded()
        #expect(band.animation(forKey: "sweep") == nil)
        #expect(view.layer.mask?.animation(forKey: "pulse") == nil)
        #expect((view.layer.mask as? CAShapeLayer)?.path?.isEmpty == false)
    }

    @Test("骨架在 Frame 和外部约束宿主中随窗口缩放，零尺寸后可以恢复")
    func skeletonHostLayout() throws {
        let host = UIView()
        let framed = makeList()
        let constrained = makeList()
        host.addSubview(constrained)
        constrained.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            constrained.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            constrained.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            constrained.topAnchor.constraint(equalTo: host.topAnchor),
            constrained.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        for list in [framed, constrained] {
            list.skeleton = .thumbnailAndText()
            list.showSkeleton()
        }
        for width: CGFloat in [720, 250, 0, 1024, 320] {
            host.frame = CGRect(x: 0, y: 0, width: width, height: 480)
            framed.frame = host.bounds
            framed.layoutIfNeeded()
            host.layoutIfNeeded()
            let first = try #require(skeleton(in: framed))
            let second = try #require(skeleton(in: constrained))
            #expect(constrained.frame == host.bounds)
            #expect(!constrained.translatesAutoresizingMaskIntoConstraints)
            #expect(first.bounds.size == second.bounds.size)
            #expect(first.bounds.size == (width == 0 ? CGSize.zero : host.bounds.size))
            if width > 0 {
                #expect(first.frame == framed.bounds)
                #expect(second.frame == constrained.bounds)
            }
        }
    }

    @Test("分段列表跨分类复用时移除旧骨架并恢复公共模板")
    func skeletonPageReuse() throws {
        let pages = HYListSegmentedView<Row, Row, UILabel>(
            title: { String($0.id) }, items: { _ in [] },
            makeList: {
                let list = self.makeList()
                list.skeleton = .text()
                return list
            })
        pages.onPageBind = { segment, list in
            if segment.id == 0 {
                list.skeleton = .avatarAndText()
                list.skeleton?.fillColor = .red
                list.showSkeleton()
            }
        }
        pages.apply((0..<4).map { Row(id: $0) })
        pages.frame = CGRect(x: 0, y: 0, width: 320, height: 320)
        pages.layoutIfNeeded()
        let first = try #require(pages.selectedList)
        let original = try #require(skeleton(in: first))
        for id in 1...3 { pages.select(id: id, animated: false) }
        #expect(first === pages.selectedList)
        #expect(!first.isShowingSkeleton)
        #expect(original.superview == nil)
        #expect(first.skeleton?.fillColor == UIColor.tertiarySystemFill)
    }

    // 模拟松手前后的代理回调，同时检查系统回弹目标和没有减速时的实际落点。
    private func release(_ scroll: UIScrollView, at offset: CGFloat) -> CGFloat {
        scroll.delegate?.scrollViewWillBeginDragging?(scroll)
        scroll.contentOffset.y = offset
        var target = CGPoint.zero
        scroll.delegate?.scrollViewWillEndDragging?(
            scroll, withVelocity: .zero, targetContentOffset: &target)
        scroll.delegate?.scrollViewDidEndDragging?(scroll, willDecelerate: false)
        return target.y
    }

    @Test("只按已接受的快照显示空页面，支持替换、关闭和复用")
    func emptySnapshots() async throws {
        let list = makeList()
        list.layoutIfNeeded()
        try await list.waitForUpdates()
        let placeholder = try #require(list.emptyView)
        #expect(placeholder.superview == nil)
        list.apply([])
        list.layoutIfNeeded()
        try await list.waitForUpdates()
        #expect(placeholder.isDescendant(of: list))
        #expect(placeholder.frame == list.bounds)
        let custom = UIButton(type: .system)
        list.emptyView = custom
        list.layoutIfNeeded()
        try await list.waitForUpdates()
        #expect(placeholder.superview == nil)
        #expect(list.hitTest(CGPoint(x: 160, y: 120), with: nil) === custom)
        #expect(!list.apply([Row(id: 1), Row(id: 1)]))
        list.layoutIfNeeded()
        try await list.waitForUpdates()
        #expect(custom.isDescendant(of: list))
        list.apply((0..<100).map { Row(id: $0) })
        list.layoutIfNeeded()
        try await list.waitForUpdates()
        #expect(custom.superview == nil)
        let scroll = try #require(scroller(in: list))
        scroll.contentOffset.y = 90
        list.apply([])
        list.layoutIfNeeded()
        try await list.waitForUpdates()
        #expect(custom.frame == list.bounds)
        #expect(custom.isDescendant(of: list))
        list.emptyView = nil
        list.layoutIfNeeded()
        try await list.waitForUpdates()
        #expect(custom.superview == nil)
        #expect(list.emptyView == nil)
    }

    @Test("空页面复用滚动手势，跟随和固定两种模式均可上下拉")
    func emptyPulls() throws {
        let list = makeList()
        let custom = UIView()
        list.emptyView = custom
        list.apply([])
        list.layoutIfNeeded()
        let scroll = try #require(scroller(in: list))
        let panHost = try #require(scroll.panGestureRecognizer.view)
        #expect(custom.isDescendant(of: panHost))
        scroll.contentOffset.y = -20
        #expect(custom.frame.minY == 20)
        list.emptyViewFollowsPull = false
        #expect(custom.frame == list.bounds)
        scroll.contentOffset.y = 0
        var issued: HYListRefreshRequest?
        list.pullToRefresh = .init { issued = $0 }
        list.loadMore = .init(height: 48) { issued = $0 }
        for follows in [true, false] {
            list.emptyViewFollowsPull = follows
            #expect(release(scroll, at: -70) == -52)
            let first = try #require(issued)
            #expect(list.isRefreshing)
            #expect(custom.frame.minY == (follows ? 52 : 0))
            first.finish { list.apply([]) }
            list.layoutIfNeeded()
            #expect(custom.frame == list.bounds)
            #expect(release(scroll, at: 80) == 48)
            #expect(list.isLoadingMore)
            #expect(custom.frame.minY == (follows ? -48 : 0))
            list.cancelLoading()
            #expect(custom.frame == list.bounds)
        }
        list.pullToRefresh = nil
        list.loadMore = nil
        list.emptyViewFollowsPull = true
        scroll.contentOffset.y = 12
        #expect(custom.frame.minY == -12)
    }

    @Test("空列表保留折叠页头，页头占位不算业务数据")
    func emptyHeader() throws {
        let list = makeList()
        let custom = UIView()
        list.emptyView = custom
        list.setHeader(UIView(), height: 100, pinnedHeight: 40)
        list.apply([])
        list.layoutIfNeeded()
        let scroll = try #require(scroller(in: list))
        #expect(custom.convert(custom.bounds, to: list).minY == 100)
        #expect(custom.bounds.height == 140)
        scroll.contentOffset.y = 60
        #expect(custom.convert(custom.bounds, to: list).minY == 40)
        #expect(custom.bounds.height == 200)
        scroll.contentOffset.y = 80
        #expect(custom.convert(custom.bounds, to: list).minY == 20)
        list.emptyViewFollowsPull = false
        #expect(custom.convert(custom.bounds, to: list).minY == 40)
    }

    @Test("下拉按指示器高度停留，滚走再返回仍可见，回调不打断阅读")
    func refreshHold() throws {
        var rows: [Int: UILabel] = [:]
        let list = HYListView<Row, UILabel>(
            makeView: { UILabel() }, configure: { rows[$1.id] = $0 })
        list.frame = CGRect(x: 0, y: 0, width: 320, height: 240)
        let indicator = Indicator()
        var issued: HYListRefreshRequest?
        list.pullToRefresh = .init(
            threshold: 32, height: 64, makeIndicator: { indicator }, action: { issued = $0 })
        list.apply((0..<6).map { Row(id: $0) })
        list.layoutIfNeeded()
        let scroll = try #require(scroller(in: list))
        let first = try #require(rows[0])
        #expect(release(scroll, at: -40) == -64)
        let request = try #require(issued)
        #expect(scroll.contentInset.top == 64)
        #expect(scroll.contentOffset.y == -64)
        #expect(first.convert(first.bounds, to: list).minY == 64)
        #expect(!list.beginRefreshing())
        scroll.delegate?.scrollViewWillBeginDragging?(scroll)
        scroll.contentOffset.y = 24
        #expect(indicator.superview?.bounds.height == 0)
        scroll.contentOffset.y = -64
        #expect(indicator.superview?.bounds.height == 64)
        scroll.contentOffset.y = 24
        scroll.delegate?.scrollViewDidEndDragging?(scroll, willDecelerate: true)
        scroll.delegate?.scrollViewDidEndDecelerating?(scroll)
        #expect(scroll.contentOffset.y == 24)
        #expect(request.finish())
        #expect(scroll.contentInset == .zero)
        #expect(scroll.contentOffset.y == 24)
        #expect(indicator.superview?.isHidden == true)
    }

    @Test("上拉占位只补足末行下方的空间，取消和晚到回调不会干扰下一轮")
    func paginationHold() async throws {
        let list = makeList()
        var issued: HYListRefreshRequest?
        list.loadMore = .init(threshold: 44, height: 48) { issued = $0 }
        list.pullToRefresh = .init { issued = $0 }
        list.apply((0..<5).map { Row(id: $0) })
        list.layoutIfNeeded()
        try await list.waitForUpdates()
        let scroll = try #require(scroller(in: list))
        let limit = scroll.contentSize.height - scroll.bounds.height
        #expect(release(scroll, at: limit + 70) == limit + 48)
        let page = try #require(issued)
        #expect(scroll.contentOffset.y == limit + 48)
        #expect(scroll.contentInset.bottom == 48)
        #expect(!list.beginLoadingMore())
        list.frame.size = CGSize(width: 520, height: 220)
        list.layoutIfNeeded()
        try await list.waitForUpdates()
        #expect(scroll.contentOffset.y == scroll.contentSize.height - 220 + 48)
        #expect(release(scroll, at: -80) == -52)
        let refresh = try #require(issued)
        #expect(!page.finish(.noMoreData))
        #expect(scroll.contentInset.bottom == 0)
        #expect(scroll.contentInset.top == 52)
        #expect(refresh.finish(.failure))
        #expect(scroll.contentInset == .zero)
        #expect(scroll.contentOffset.y == 0)

        list.apply([Row(id: 0)])
        list.layoutIfNeeded()
        try await list.waitForUpdates()
        #expect(release(scroll, at: 70) == 0)
        #expect(list.isLoadingMore)
        #expect(scroll.contentOffset.y == 0)
        list.loadMore = nil
        #expect(scroll.contentInset == .zero)
        #expect(!list.isLoadingMore)
    }

    @Test("预加载不把列表拉到底，超时后恢复边界，主动加载不移动列表")
    func preloadHold() throws {
        let scroll = UIScrollView(frame: CGRect(x: 0, y: 0, width: 320, height: 240))
        scroll.contentSize = CGSize(width: 320, height: 740)
        scroll.contentOffset.y = 460
        let coordinator = ListRefreshCoordinator(host: scroll, scroller: scroll)
        coordinator.configure(.bottom, with: .init(height: 48) { _ in })
        coordinator.beginDrag(offset: 440, limit: 500)
        coordinator.scroll(
            offset: 460, limit: 500, delta: 20, preloadDistance: 50, hasScrollableRows: true)
        let request = try #require(coordinator.current)
        #expect(scroll.contentOffset.y == 460)
        #expect(scroll.contentInset.bottom == 48)
        scroll.contentOffset.y = 548
        coordinator.complete(request, result: .failure, timedOut: true, updates: {})
        #expect(scroll.contentOffset.y == 500)
        #expect(scroll.contentInset == .zero)
        #expect(coordinator.begin(.bottom))
        #expect(scroll.contentOffset.y == 500)
        #expect(scroll.contentInset == .zero)
        coordinator.cancel()
    }

    @Test("宿主直接设 Frame 或使用外部约束时，连续缩放后的加载指示器布局一致")
    func hostLayoutCompatibility() {
        let host = UIView()
        let framed = makeList()
        let constrained = makeList()
        let first = Indicator()
        let second = Indicator()
        let framedEmpty = UIView()
        let constrainedEmpty = UIView()
        framed.emptyView = framedEmpty
        constrained.emptyView = constrainedEmpty
        framed.apply([])
        constrained.apply([])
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
            #expect(framedEmpty.frame == framed.bounds)
            #expect(constrainedEmpty.frame == framedEmpty.frame)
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
        let firstEmpty = UIView()
        let pages = HYListSegmentedView<Row, Row, UILabel>(
            title: { String($0.id) }, items: { [$0] }, makeList: { self.makeList() })
        var issued: HYListRefreshRequest?
        pages.onPageBind = { segment, list in
            if segment.id == 0 {
                list.emptyView = firstEmpty
                list.emptyViewFollowsPull = false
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
        #expect(first.emptyView !== firstEmpty)
        #expect(first.emptyViewFollowsPull)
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
