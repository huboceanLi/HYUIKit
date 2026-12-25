import UIKit

@_spi(Engine) public enum ScrollRefreshEdge {
    case top
    case bottom
}

/// 一张列表同时只提交一个请求。手势、代码调用和预加载共用同一个入口。
@MainActor
@_spi(Engine) public final class ScrollRefreshCoordinator {
    private weak var host: UIView?
    private weak var scroller: UIScrollView?
    private var top: ScrollRefreshPresentation?
    private var bottom: ScrollRefreshPresentation?
    private var topInset: CGFloat = 0
    private var loading: ScrollRefreshPresentation?
    private var followsEdge = false
    private var pulling: ScrollRefreshPresentation?
    private var ready = false
    private enum Gesture {
        case inactive
        case dragging
        case decelerating
    }
    private var gesture = Gesture.inactive
    private var allowsPagination = false
    private var initialTop: CGFloat = 0
    private var initialBottom: CGFloat = 0
    public private(set) var isCommitting = false
    private var cancelling = false

    public private(set) var current: HYScrollRefreshRequest?
    public private(set) var noMoreData = false
    public var activeEdge: ScrollRefreshEdge? { loading?.edge }
    public var isEnabled: Bool { top != nil || bottom != nil }

    public init(host: UIView, scroller: UIScrollView? = nil) {
        self.host = host
        self.scroller = scroller
    }

    deinit {
        // 未进入窗口就已开始加载的列表没有离窗回调。
        if let current {
            DispatchQueue.main.async { current.invalidate()?() }
        }
    }

    public func configuration(for edge: ScrollRefreshEdge) -> HYScrollRefresh? {
        presentation(for: edge)?.config
    }

    private func presentation(for edge: ScrollRefreshEdge) -> ScrollRefreshPresentation? {
        edge == .top ? top : bottom
    }

    public func configure(_ edge: ScrollRefreshEdge, with config: HYScrollRefresh?) {
        guard let host else { return }
        let previous = presentation(for: edge)
        let next = config.map { ScrollRefreshPresentation($0, edge: edge, host: host) }
        next?.layout(top: topInset)
        if edge == .top {
            top = next
        } else {
            bottom = next
            noMoreData = false
        }
        if activeEdge == edge { cancel() }
        stopGesture()
        previous?.detach()
    }

    public func layout(topInset: CGFloat) {
        self.topInset = topInset
        top?.layout(top: topInset)
        bottom?.layout(top: topInset)
    }

    // UIKit 在 didEndDragging 之前计算回弹终点，此时还不能提交业务请求。
    public var releaseTarget: CGFloat? {
        guard gesture == .dragging, ready, let pulling, let scroller else { return nil }
        return pulling.targetOffset(in: scroller)
    }

    public func updateLoadingLayout() {
        loading?.layout(top: topInset)
    }

    // 系统减速或窗口重排可能按旧边界定位。用户开始下一次滚动后不再修正。
    public func restoreLoadingPosition() {
        if followsEdge { loading?.alignToEdge() }
        updateLoadingLayout()
    }

    public func resetLoadMore() {
        noMoreData = false
        if activeEdge == .bottom { cancel() }
        stopGesture()
        bottom?.show(.idle)
    }

    public func cancel() {
        guard !cancelling else { return }
        cancelling = true
        defer { cancelling = false }
        stopGesture()
        let cancellation = current?.invalidate()
        current = nil
        followsEdge = false
        loading?.releaseSpace()
        loading = nil
        top?.show(.idle)
        bottom?.show(.idle)
        cancellation?()
    }

    @discardableResult
    public func begin(_ edge: ScrollRefreshEdge, trigger: Trigger = .programmatic) -> Bool {
        guard !cancelling, !isCommitting, let control = presentation(for: edge), activeEdge != edge
        else {
            return false
        }
        if edge == .bottom && (noMoreData || current != nil) { return false }

        // 刷新可取代分页。先保留新请求的位置，旧任务取消时即使同步回调也无法抢占。
        let cancellation = current?.invalidate()
        let request = HYScrollRefreshRequest(owner: self, timeout: control.config.timeout)
        current = request
        let previous = loading
        loading = control
        if pulling === control { pulling = nil }
        stopGesture()
        previous?.releaseSpace()
        presentation(for: edge == .top ? .bottom : .top)?.show(.idle)
        cancellation?()
        guard current === request else { return false }
        followsEdge = trigger == .pull
        if trigger != .programmatic, let scroller {
            control.reserveSpace(in: scroller, reveal: followsEdge)
        }
        guard current === request else { return false }
        control.show(.loading)
        guard current === request else { return false }
        control.config.action(request)
        return true
    }

    @discardableResult
    func complete(
        _ request: HYScrollRefreshRequest, result: HYScrollRefreshResult,
        timedOut: Bool = false, updates: () -> Void
    ) -> Bool {
        guard current === request, let control = loading else { return false }
        let cancellation = request.invalidate()
        current = nil
        loading = nil
        followsEdge = false
        if result == .noMoreData {
            noMoreData = true
        } else if result == .success && control.edge == .top {
            noMoreData = false
        }
        isCommitting = true
        control.releaseSpace()
        updates()
        isCommitting = false
        // updates 中可能已取消加载、切换分类或移除了对应配置。
        control.finishIfLoading(result)
        if timedOut { cancellation?() }
        return true
    }

    // MARK: - 一次纵向拖动和紧随其后的减速

    public enum Trigger {
        case programmatic
        case pull
        case preload
    }

    public func beginDrag(offset: CGFloat, limit: CGFloat) {
        beginNewScroll()
        guard activeEdge != .top else { return }
        gesture = .dragging
        allowsPagination = activeEdge == nil
        // 按住尚未回弹的列表时，旧手势留下的越界距离不算本次下拉。
        initialTop = max(0, -offset)
        initialBottom = max(0, offset - limit)
    }

    public func scroll(
        offset: CGFloat, limit: CGFloat, delta: CGFloat, preloadDistance: CGFloat?,
        hasScrollableRows: Bool
    ) {
        guard gesture != .inactive else { return }
        if allowsPagination, !noMoreData, let distance = preloadDistance, distance.isFinite,
            distance >= 0,
            bottom != nil, hasScrollableRows, delta > 0, offset > 0, limit - offset <= distance
        {
            begin(.bottom, trigger: .preload)
            return
        }
        guard gesture == .dragging else { return }
        initialTop = min(initialTop, max(0, -offset))
        initialBottom = min(initialBottom, max(0, offset - limit))
        let distance = max(-offset - initialTop, offset - limit - initialBottom)
        let candidate = offset < 0 ? top : bottom
        if pulling != nil && (distance <= 0 || pulling !== candidate) { clearPull() }
        guard distance > 0, let control = candidate, control !== loading else { return }
        if control.edge == .bottom && !allowsPagination { return }
        pulling = control
        if control.edge == .bottom && noMoreData {
            control.show(.finished(.noMoreData))
            return
        }
        ready = distance >= control.config.threshold
        control.show(ready ? .ready : .pulling(progress: distance / control.config.threshold))
    }

    public func endDrag(cancelled: Bool) {
        guard gesture == .dragging else { return }
        gesture = .decelerating
        if cancelled {
            stopGesture()
        } else if let pulling, ready {
            begin(pulling.edge, trigger: .pull)
        } else {
            clearPull()
        }
    }

    public func stopGesture() {
        gesture = .inactive
        clearPull()
    }

    public func beginNewScroll() {
        followsEdge = false
        stopGesture()
    }

    private func clearPull() {
        let previous = pulling
        pulling = nil
        ready = false
        previous?.show(.idle)
    }
}
