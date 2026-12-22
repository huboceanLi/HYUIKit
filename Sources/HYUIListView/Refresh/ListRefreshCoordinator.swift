import UIKit

enum ListRefreshEdge {
    case top
    case bottom
}

/// 一张列表同时只提交一个请求。手势、代码调用和预加载共用同一个入口。
@MainActor
final class ListRefreshCoordinator {
    private weak var host: UIView?
    private var top: ListRefreshPresentation?
    private var bottom: ListRefreshPresentation?
    private var topInset: CGFloat = 0
    private var loading: ListRefreshPresentation?
    private var pulling: ListRefreshPresentation?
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
    private(set) var isCommitting = false
    private var cancelling = false

    private(set) var current: HYListRefreshRequest?
    private(set) var noMoreData = false
    var activeEdge: ListRefreshEdge? { loading?.edge }
    var isEnabled: Bool { top != nil || bottom != nil }

    init(host: UIView) { self.host = host }

    deinit {
        // 未进入窗口就已开始加载的列表没有离窗回调。
        if let current {
            DispatchQueue.main.async { current.invalidate()?() }
        }
    }

    func configuration(for edge: ListRefreshEdge) -> HYListRefresh? {
        presentation(for: edge)?.config
    }

    private func presentation(for edge: ListRefreshEdge) -> ListRefreshPresentation? {
        edge == .top ? top : bottom
    }

    func configure(_ edge: ListRefreshEdge, with config: HYListRefresh?) {
        guard let host else { return }
        let previous = presentation(for: edge)
        let next = config.map { ListRefreshPresentation($0, edge: edge, host: host) }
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

    func layout(topInset: CGFloat) {
        self.topInset = topInset
        top?.layout(top: topInset)
        bottom?.layout(top: topInset)
    }

    func resetLoadMore() {
        noMoreData = false
        if activeEdge == .bottom { cancel() }
        stopGesture()
        bottom?.show(.idle)
    }

    func cancel() {
        guard !cancelling else { return }
        cancelling = true
        defer { cancelling = false }
        stopGesture()
        let cancellation = current?.invalidate()
        current = nil
        loading = nil
        top?.show(.idle)
        bottom?.show(.idle)
        cancellation?()
    }

    @discardableResult
    func begin(_ edge: ListRefreshEdge) -> Bool {
        guard !cancelling, !isCommitting, let control = presentation(for: edge), activeEdge != edge
        else {
            return false
        }
        if edge == .bottom && (noMoreData || current != nil) { return false }

        // 刷新可取代分页。先保留新请求的位置，旧任务取消时即使同步回调也无法抢占。
        let cancellation = current?.invalidate()
        let request = HYListRefreshRequest(owner: self, timeout: control.config.timeout)
        current = request
        loading = control
        if pulling === control { pulling = nil }
        stopGesture()
        presentation(for: edge == .top ? .bottom : .top)?.show(.idle)
        cancellation?()
        guard current === request else { return false }
        control.show(.loading)
        guard current === request else { return false }
        control.config.action(request)
        return true
    }

    @discardableResult
    func complete(
        _ request: HYListRefreshRequest, result: HYListRefreshResult,
        timedOut: Bool = false, updates: () -> Void
    ) -> Bool {
        guard current === request, let control = loading else { return false }
        let cancellation = request.invalidate()
        current = nil
        loading = nil
        if result == .noMoreData {
            noMoreData = true
        } else if result == .success && control.edge == .top {
            noMoreData = false
        }
        isCommitting = true
        updates()
        isCommitting = false
        // updates 中可能已取消加载、切换分类或移除了对应配置。
        control.finishIfLoading(result)
        if timedOut { cancellation?() }
        return true
    }

    // MARK: - 一次纵向拖动和紧随其后的减速

    func beginDrag(offset: CGFloat, limit: CGFloat) {
        stopGesture()
        guard activeEdge != .top else { return }
        gesture = .dragging
        allowsPagination = activeEdge == nil
        // 按住尚未回弹的列表时，旧手势留下的越界距离不算本次下拉。
        initialTop = max(0, -offset)
        initialBottom = max(0, offset - limit)
    }

    func scroll(
        offset: CGFloat, limit: CGFloat, delta: CGFloat, preloadDistance: CGFloat?,
        hasScrollableRows: Bool
    ) {
        guard gesture != .inactive else { return }
        if allowsPagination, !noMoreData, let distance = preloadDistance, distance.isFinite,
            distance >= 0,
            bottom != nil, hasScrollableRows, delta > 0, offset > 0, limit - offset <= distance
        {
            begin(.bottom)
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

    func endDrag(cancelled: Bool) {
        guard gesture == .dragging else { return }
        gesture = .decelerating
        if cancelled {
            stopGesture()
        } else if let pulling, ready {
            begin(pulling.edge)
        } else {
            clearPull()
        }
    }

    func stopGesture() {
        gesture = .inactive
        clearPull()
    }

    private func clearPull() {
        let previous = pulling
        pulling = nil
        ready = false
        previous?.show(.idle)
    }
}
