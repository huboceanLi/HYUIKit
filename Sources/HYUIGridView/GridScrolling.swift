@_spi(Engine) import HYUIScrollCore
import UIKit

/// 滚动代理只观察系统滚动，拖动、减速与回弹由 UIScrollView 处理。
final class GridScrolling: NSObject, UIScrollViewDelegate {
    var refresh: ScrollRefreshCoordinator?
    var preloadDistance: CGFloat?
    var didMove: (() -> Void)?
    var event: ((HYGridScrollEvent) -> Void)?
    var updating = false
    private var previous: CGFloat = 0

    private func limit(_ scroll: UIScrollView) -> CGFloat {
        max(0, scroll.contentSize.height - scroll.bounds.height)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let offset = scrollView.contentOffset
        let delta = offset.y - previous
        previous = offset.y
        guard !updating else { return }
        let end = limit(scrollView)
        refresh?.scroll(
            offset: offset.y, limit: end, delta: delta,
            preloadDistance: preloadDistance, hasScrollableRows: end > 0)
        refresh?.updateLoadingLayout()
        didMove?()
        event?(.didScroll(contentOffset: offset, deltaY: delta))
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        refresh?.beginDrag(offset: scrollView.contentOffset.y, limit: limit(scrollView))
        event?(.willBeginDragging)
    }

    func scrollViewWillEndDragging(
        _ scrollView: UIScrollView, withVelocity velocity: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        if let y = refresh?.releaseTarget { targetContentOffset.pointee.y = y }
        event?(
            .willEndDragging(velocity: velocity, targetContentOffset: targetContentOffset.pointee))
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        let state = scrollView.panGestureRecognizer.state
        refresh?.endDrag(cancelled: state == .cancelled || state == .failed)
        if !decelerate {
            refresh?.stopGesture()
            refresh?.restoreLoadingPosition()
        }
        event?(.didEndDragging(willDecelerate: decelerate))
    }

    func scrollViewWillBeginDecelerating(_ scrollView: UIScrollView) {
        event?(.willBeginDecelerating)
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        refresh?.stopGesture()
        refresh?.restoreLoadingPosition()
        event?(.didEndDecelerating)
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        event?(.didEndScrollingAnimation)
    }
}

extension HYGridView {
    /// 下拉加载，默认关闭。刷新会取消正在进行的分页。
    public var pullToRefresh: HYGridRefresh? {
        get { scrolling.refresh?.configuration(for: .top) }
        set { configure(.top, with: newValue) }
    }

    /// 上拉加载，默认关闭。末页之后需要刷新成功或手动重置。
    public var loadMore: HYGridRefresh? {
        get { scrolling.refresh?.configuration(for: .bottom) }
        set { configure(.bottom, with: newValue) }
    }

    /// 距离底部多少点时提前请求下一页，nil 表示只在上拉松手时触发。
    public var loadMorePreloadDistance: CGFloat? {
        get { scrolling.preloadDistance }
        set { scrolling.preloadDistance = newValue }
    }

    /// 下拉请求是否仍然有效。
    public var isRefreshing: Bool { scrolling.refresh?.activeEdge == .top }
    /// 上拉请求是否仍然有效。
    public var isLoadingMore: Bool { scrolling.refresh?.activeEdge == .bottom }
    /// 是否已到末页。
    public var hasNoMoreData: Bool { scrolling.refresh?.noMoreData ?? false }

    /// 主动请求刷新，重复触发返回 false。
    @discardableResult
    public func beginRefreshing() -> Bool { scrolling.refresh?.begin(.top) ?? false }

    /// 主动请求下一页。加载中或末页返回 false。
    @discardableResult
    public func beginLoadingMore() -> Bool { scrolling.refresh?.begin(.bottom) ?? false }

    /// 取消当前请求，使其后续回调失效。
    public func cancelLoading() { scrolling.refresh?.cancel() }

    /// 清除末页状态并取消尚未完成的分页。
    public func resetLoadMore() { scrolling.refresh?.resetLoadMore() }

    private func configure(_ edge: ScrollRefreshEdge, with config: HYGridRefresh?) {
        if scrolling.refresh == nil, config != nil {
            scrolling.refresh = ScrollRefreshCoordinator(host: self, scroller: engine.scroll)
        }
        scrolling.refresh?.configure(edge, with: config)
        if scrolling.refresh?.isEnabled == false { scrolling.refresh = nil }
    }
}
