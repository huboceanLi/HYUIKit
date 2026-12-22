import HYAsyncDisplayKit
import UIKit

/// 保存每个列表自己的配置。普通非空列表无需创建占位视图。
@MainActor
private struct ListPlaceholders {
    var skeleton: HYListSkeleton?
    var followsPull = true
    lazy var view: UIView? = {
        let image = UIImageView(image: UIImage(systemName: "tray"))
        image.preferredSymbolConfiguration = .init(textStyle: .largeTitle)
        image.contentMode = .center
        image.tintColor = .tertiaryLabel
        image.isAccessibilityElement = true
        return image
    }()
}

/// 使用稳定标识更新的纵向列表。只为可见区域及预加载范围内的行创建内容视图。
///
/// 在主线程调用。模型宜用值类型，等值比较应覆盖所有影响内容和高度的字段。
/// 行内交互使用 UIKit 控件。需要自定义异步节点或精确事务时使用 `HYListViewNode`。
public final class HYListView<Model: Identifiable & Equatable, Content: UIView>: UIView {
    // 组头被删除或替换后，即使文章内容相同，也要更新该行所属的分组。
    private enum Entry: Identifiable, Equatable {
        case row(Model, HostedListHeader<Model, Content>?)
        case space(ListHeaderSpace)

        // nil 专用于顶部占位，即使业务标识本身是 Optional，也有独立的 .some 包装。
        var id: Model.ID? {
            if case .row(let model, _) = self { return .some(model.id) }
            return nil
        }
    }

    private var header: ListCollapsingHeader?
    private var listHost: UIView?
    private var headerTravel: CGFloat = 0
    private var pendingHeaderOffset: CGFloat?
    var onPageOffsetChange: ((CGFloat) -> Void)?

    private let list = HYListViewNode()
    private var placeholders = ListPlaceholders()
    private var initialPlaceholders: ListPlaceholders?
    private weak var displayedPlaceholder: UIView?
    private var skeletonView: ListSkeletonView?
    private var hasSnapshot = false
    private var refreshCoordinator: ListRefreshCoordinator?
    private var reorderCoordinator: ListReorderCoordinator?
    private let swipeCoordinator: ListSwipeCoordinator?
    private let makeEntries: ([Model], CGFloat) -> [Entry]
    private let makeItem: (Entry) -> HYListViewItem
    private var submitted: [Entry] = []
    private var viewport = CGSize.zero
    private var hasPendingData = false
    private var needsPresentationUpdate = false
    private var pendingAnimation = false
    private var pendingScroll: (id: Model.ID, animated: Bool, top: CGFloat?)?

    /// 最近一次被接受的数据快照。实际节点在下一次布局时更新。
    public private(set) var items: [Model] = []

    /// 距列表底部多少点时提前分页。默认 nil 仅松手触发，负数或非有限值关闭预加载。
    /// 仅在长列表向底部拖动或减速时生效，每次手势最多一次。短列表仍可上拉。
    public var loadMorePreloadDistance: CGFloat?

    /// 长按拖动排序。默认 nil，修改配置或提交新快照会取消当前拖动。
    /// 落点改变后松手，列表先更新 items，再调用 onMove，不需要再次 apply。
    public var reordering: HYListReordering<Model>? {
        didSet {
            reorderCoordinator?.detach()
            reorderCoordinator = nil
            guard let reordering else { return }
            reorderCoordinator = ListReorderCoordinator(
                list: list, swipe: swipeCoordinator, hapticsEnabled: reordering.hapticsEnabled,
                role: { [weak self] index in self?.reorderRole(at: index) ?? .fixed },
                commit: { [weak self] source, destination, drop in
                    self?.commitReorder(from: source, to: destination, drop: drop)
                })
        }
    }

    /// 默认单指、单行。变更规则时收起当前操作区，下一次起滑使用新规则。
    public var swipeTouchPolicy = HYListSwipeTouchPolicy() {
        didSet { swipeCoordinator?.policy = swipeTouchPolicy }
    }

    /// 创建一个内容视图由调用方提供的列表。闭包会被列表持有，引用宿主时注意避免循环引用。
    ///
    /// - Parameters:
    ///   - height: 按模型和可用宽度计算行高（点），默认 52。非正值或非有限值回退到默认高度。
    ///   - isPinnedHeader: 标记吸顶组头。每个组头覆盖自身到下一组头之前的行。
    ///     默认不吸顶。组头使用同一套视图和绑定逻辑，应提供不透明背景以遮住下方内容。
    ///   - swipeActions: 在绑定普通行时提供两侧操作。省略、返回 nil 或两侧均为空时不安装行手势。
    ///     吸顶组头不参与侧滑。请用稳定 ID 处理回调，并在模型等值比较中包含影响操作的字段。
    ///   - makeView: 按需创建行视图，适合安装一次性的布局和事件。
    ///   - configure: 在首次显示、内容变化和重新布局时绑定数据。应覆盖上一条数据留下的状态。
    public init(
        height: @escaping (Model, CGFloat) -> CGFloat = { _, _ in 52 },
        isPinnedHeader: ((Model) -> Bool)? = nil,
        swipeActions: ((Model) -> HYListSwipeActions?)? = nil,
        makeView: @escaping () -> Content,
        configure: @escaping (Content, Model) -> Void
    ) {
        let swipe = swipeActions.map {
            ListSwipeBinding(coordinator: ListSwipeCoordinator(), actions: $0)
        }
        swipeCoordinator = swipe?.coordinator
        makeEntries = { models, travel in
            var header: HostedListHeader<Model, Content>?
            var entries: [Entry] = []
            entries.reserveCapacity(models.count + (travel > 0 ? 1 : 0))
            if travel > 0 { entries.append(.space(ListHeaderSpace(height: travel))) }
            for model in models {
                if isPinnedHeader?(model) == true {
                    header = HostedListHeader(
                        model: model, height: height, makeView: makeView, configure: configure)
                }
                entries.append(.row(model, header))
            }
            return entries
        }
        makeItem = { entry in
            switch entry {
            case .space(let space): return space.makeItem()
            case .row(let model, let header):
                return HostedListItem(
                    model: model, header: header, height: height, swipe: swipe,
                    makeView: makeView, configure: configure)
            }
        }
        super.init(frame: .zero)
        list.isAccessibilityContainer = false
        list.useMainQueueTransactions = true
        list.synchronizesFrameWithLayout = true
        list.verticalScrollIndicatorColor = .tertiaryLabel
        addSubview(list.view)
        list.onContentsUpdated = { [weak self] _ in
            self?.layoutPlaceholder()
            self?.refreshCoordinator?.updateLoadingLayout()
        }
        if let swipeCoordinator {
            swipeCoordinator.attach(to: list.view, scrollPan: list.scroller.panGestureRecognizer)
        }
        list.beganInteractiveDragging = { [weak self] _ in
            guard let self else { return }
            self.swipeCoordinator?.closeAll(animated: true)
            guard !self.isShowingSkeleton else { return }
            self.refreshCoordinator?.beginDrag(
                offset: self.list.scroller.contentOffset.y, limit: self.scrollLimit)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// 列表顶部的自定义视图，默认随列表完全收起。设为 nil 移除。
    public var headerView: UIView? {
        get { header?.content }
        set { setHeader(newValue) }
    }

    /// 顶部折叠进度发生变化时回调。0 为展开，1 为收起。
    public var onHeaderProgressChange: ((CGFloat) -> Void)? {
        didSet { header?.onProgress = onHeaderProgressChange }
    }

    /// 设置页头。省略高度时按 Auto Layout、sizeThatFits 或已有高度测量。
    /// pinnedHeight 为收起后保留的底部高度。分段列表的共享页头请配置在外层分段视图上。
    public func setHeader(_ view: UIView?, height: CGFloat? = nil, pinnedHeight: CGFloat = 0) {
        guard view != nil || header != nil else { return }
        if view != nil { clipsToBounds = true }
        if header == nil {
            let host = UIView()
            insertSubview(host, at: 0)
            host.addSubview(list.view)
            listHost = host
            let header = ListCollapsingHeader()
            header.onProgress = onHeaderProgressChange
            self.header = header
            addSubview(header)
        }
        header?.configure(view, height: height, pinnedHeight: pinnedHeight)
        routeVerticalPan(to: view == nil ? nil : self)
    }

    /// 自动高度页头内容变化后，在下次布局重新测量。
    public func invalidateHeaderLayout() { header?.invalidate() }

    /// 提交一份完整快照。同一轮布局中的多次提交合并到最后一次。
    ///
    /// 接受快照后结束骨架显示，空快照恢复空页面。
    /// 在请求外提交不同数据会取消正在进行的加载。加载结果应在 request.finish 的闭包内提交。
    /// - Returns: 标识重复时返回 false 并保留原快照，否则返回 true。
    @discardableResult
    public func apply(_ models: [Model], animated: Bool = false) -> Bool {
        var identifiers = Set<Model.ID>()
        identifiers.reserveCapacity(models.count)
        for model in models {
            guard identifiers.insert(model.id).inserted else { return false }
        }
        reorderCoordinator?.cancel()
        if let refreshCoordinator, !refreshCoordinator.isCommitting {
            refreshCoordinator.stopGesture()
            if refreshCoordinator.current != nil && items != models { cancelLoading() }
        }
        items = models
        skeletonView = nil
        hasSnapshot = true
        hasPendingData = true
        pendingAnimation = animated
        setNeedsLayout()
        return true
    }

    /// 收起列表中所有展开或正在拖动的操作区，不触发任何操作。
    public func closeSwipeActions(animated: Bool = true) {
        swipeCoordinator?.closeAll(animated: animated)
    }

    /// 将指定行尽量靠近可视区域顶部，为吸顶组头预留空间。末尾空间不足时贴底，布局前该行已被移除时忽略请求。
    public func scrollToItem(id: Model.ID, animated: Bool = true) {
        refreshCoordinator?.beginNewScroll()
        pendingScroll = (id, animated, nil)
        setNeedsLayout()
    }

    /// 列表离开窗口后取消排序和加载，停止边缘滚动。
    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            reorderCoordinator?.cancel()
            cancelLoading()
        }
    }

    /// 内容字号改变后重新测量自动高度页头。
    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.preferredContentSizeCategory
            != traitCollection.preferredContentSizeCategory
        {
            invalidateHeaderLayout()
        }
    }

    /// 字体、语言或颜色变化时，重新测量页头并刷新现有行和吸顶组头，保留模型标识和滚动容器。
    public func invalidatePresentation() {
        invalidateHeaderLayout()
        skeletonView?.invalidateLayout()
        needsPresentationUpdate = true
        hasPendingData = true
        setNeedsLayout()
    }

    /// 将尺寸和内容合并在同一笔事务里，首次获得有效宽度后才测量行。
    public override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else {
            displayedPlaceholder?.bounds.size = .zero
            refreshCoordinator?.stopGesture()
            reorderCoordinator?.cancel()
            return
        }
        if let header {
            header.measure(in: bounds.size)
            listHost?.frame = CGRect(
                x: 0, y: header.pinned, width: bounds.width, height: bounds.height - header.pinned)
            prepareHeader(travel: header.travel, offset: header.offset)
        }
        layoutRefresh()
        // 先保留骨架，等真实行安装完成才淡出。空快照即使没有事务也要切换占位视图。
        let outgoing = items.isEmpty ? nil : displayedPlaceholder as? ListSkeletonView
        if outgoing == nil { updatePlaceholder() }
        let size = listHost?.bounds.size ?? bounds.size
        if size != viewport { refreshCoordinator?.stopGesture() }
        guard
            size != viewport || hasPendingData || pendingScroll != nil || pendingHeaderOffset != nil
        else { return }
        reorderCoordinator?.cancel()
        let snapshot = hasPendingData ? makeEntries(items, headerTravel) : submitted
        let changes =
            hasPendingData
            ? ListChanges(from: submitted, to: snapshot, reconfigureAll: needsPresentationUpdate)
            : ListChanges()
        let resize = viewport != size
        let motion = UIView.areAnimationsEnabled && !UIAccessibility.isReduceMotionEnabled
        var target = pendingScroll.flatMap { request -> HYListViewScrollToItem? in
            guard let index = snapshot.firstIndex(where: { $0.id == .some(request.id) }) else {
                return nil
            }
            let firstVisible = list.displayedItemRange.visibleRange?.firstIndex ?? 0
            var topOffset = request.top ?? 0
            if request.top == nil, case .row(_, let header?) = snapshot[index],
                header.model.id != request.id
            {
                topOffset = header.measuredHeight(for: size.width)
            }
            return HYListViewScrollToItem(
                index: index, position: .top(topOffset), animated: motion && request.animated,
                curve: .standard(duration: 0.3), directionHint: index > firstVisible ? .down : .up
            )
        }
        if let offset = pendingHeaderOffset, !snapshot.isEmpty, target == nil {
            target = HYListViewScrollToItem(
                index: 0, position: .top(-offset), animated: false,
                curve: .standard(duration: nil), directionHint: .up)
        }
        pendingHeaderOffset = nil
        var options: HYListViewDeleteAndInsertOptions = [.synchronous, .lowLatency]
        if motion && pendingAnimation && !submitted.isEmpty {
            options.insert(.animateInsertion)
        }

        // 下一笔事务的旧坐标取自已入队的快照，避免连续刷新时仍按屏幕上的旧索引删除。
        let clearedRows = !submitted.isEmpty && snapshot.isEmpty
        submitted = snapshot
        viewport = size
        pendingScroll = nil
        hasPendingData = false
        needsPresentationUpdate = false
        pendingAnimation = false
        guard resize || !changes.isEmpty || target != nil else {
            dismissSkeleton(outgoing)
            return
        }
        if resize || target != nil || !changes.removed.isEmpty {
            closeSwipeActions(animated: false)
        }

        list.transaction(
            deleteIndices: changes.removed.map {
                HYListViewDeleteItem(index: $0, directionHint: nil)
            },
            insertIndicesAndItems: changes.inserted.map {
                HYListViewInsertItem(
                    index: $0, previousIndex: nil, item: makeItem(snapshot[$0]), directionHint: nil)
            },
            updateIndicesAndItems: changes.updated.map {
                HYListViewUpdateItem(
                    index: $0.new, previousIndex: $0.old, item: makeItem(snapshot[$0.new]),
                    directionHint: nil)
            },
            options: options, scrollToItem: target,
            updateSizeAndInsets: resize
                ? HYListViewUpdateSizeAndInsets(
                    size: size, insets: .zero, duration: 0, curve: .standard(duration: nil))
                : nil,
            updateOpaqueState: nil,
            completion: { [weak self, weak outgoing] _ in
                guard let self else { return }
                self.dismissSkeleton(outgoing)
                // 清空长列表时丢弃虚拟滚动区的旧坐标，重复提交空快照则保留当前拉动进度。
                if clearedRows, self.submitted.isEmpty, self.list.scroller.contentOffset != .zero {
                    self.list.scroller.contentOffset = .zero
                }
                if resize { self.refreshCoordinator?.restoreLoadingPosition() }
                self.layoutPlaceholder()
            }
        )
    }
}

// MARK: - 首屏骨架和空页面

extension HYListView {
    /// 首屏占位样式。默认 nil，赋值后调用 showSkeleton() 显示，设回 nil 关闭。
    public var skeleton: HYListSkeleton? {
        get { placeholders.skeleton }
        set {
            placeholders.skeleton = newValue
            if let newValue {
                skeletonView?.configuration = newValue
            } else {
                hideSkeleton()
            }
        }
    }

    /// 是否已请求显示骨架。接受快照时立即变为 false，不等待淡出动画。
    public var isShowingSkeleton: Bool { skeletonView != nil }

    /// 在没有业务行和上下拉请求时展示已配置的骨架。重复调用无效，不发起请求。
    /// 展示期间暂停上下拉触发，保留滚动和折叠页头交互。
    public func showSkeleton() {
        guard let skeleton, !isShowingSkeleton, items.isEmpty, !isRefreshing, !isLoadingMore
        else { return }
        refreshCoordinator?.stopGesture()
        skeletonView = ListSkeletonView(skeleton)
        setNeedsLayout()
    }

    /// 结束首屏占位，恢复之前的快照状态。外部请求失败或取消且没有提交快照时调用。
    public func hideSkeleton() {
        guard isShowingSkeleton else { return }
        skeletonView = nil
        setNeedsLayout()
    }

    private func dismissSkeleton(_ view: ListSkeletonView?) {
        guard let view, displayedPlaceholder === view, !items.isEmpty, !hasPendingData,
            view.alpha > 0
        else { return }
        guard window != nil, UIView.areAnimationsEnabled, !UIAccessibility.isReduceMotionEnabled
        else {
            view.removeFromSuperview()
            displayedPlaceholder = nil
            return
        }
        UIView.animate(
            withDuration: 0.2, delay: 0, options: [.allowUserInteraction, .curveEaseOut],
            animations: { view.alpha = 0 },
            completion: { _ in view.removeFromSuperview() })
    }

    /// 首次提交空快照后自动显示，数据恢复时移出视图层级。默认显示托盘图标，设为 nil 关闭。
    /// 列表持有并复用传入的视图，负责分配页头下方的区域。视图内部可自行排版并处理点击。
    public var emptyView: UIView? {
        get { placeholders.view }
        set {
            placeholders.view = newValue
            setNeedsLayout()
        }
    }

    /// 空页面是否随上下拉和回弹移动，默认 true。设为 false 时固定在列表底层。
    public var emptyViewFollowsPull: Bool {
        get { placeholders.followsPull }
        set {
            guard placeholders.followsPull != newValue else { return }
            placeholders.followsPull = newValue
            layoutPlaceholder()
        }
    }

    // 按业务快照判断，页头占位行不算数据。放在原生 pan 的视图下，空页面按钮也能起拖。
    private func updatePlaceholder() {
        let next: UIView?
        if let skeletonView {
            next = skeletonView
        } else {
            next = hasSnapshot && items.isEmpty ? emptyView : nil
        }
        if displayedPlaceholder !== next {
            displayedPlaceholder?.removeFromSuperview()
            displayedPlaceholder = next
            if let next { list.view.insertSubview(next, at: 0) }
        }
        layoutPlaceholder()
    }

    private func layoutPlaceholder() {
        guard let view = displayedPlaceholder else { return }
        let size = listHost?.bounds.size ?? bounds.size
        let top = remainingHeaderHeight
        var y = top
        if view is ListSkeletonView || placeholders.followsPull {
            let offset = list.scroller.contentOffset.y
            // 页头折叠已计入 top，只追加越过上下边界的位移。
            y += max(0, -offset) - max(0, offset - scrollLimit)
        }
        // 保留业务视图自己的缩放或旋转动画，拖动时只改变中心点。
        let contentSize = CGSize(width: size.width, height: max(0, size.height - top))
        let center = CGPoint(x: size.width / 2, y: y + contentSize.height / 2)
        if view.bounds.size != contentSize { view.bounds.size = contentSize }
        if view.center != center { view.center = center }
    }

    // 分类可以覆盖 makeList 的公共样式，复用前恢复公共配置，避免带入上个分类的按钮和闭包。
    func preparePlaceholdersForPageBinding() {
        if let initialPlaceholders {
            placeholders = initialPlaceholders
        } else {
            initialPlaceholders = placeholders
        }
        setNeedsLayout()
    }
}

// MARK: - 上下拉加载

extension HYListView {
    /// 下拉刷新。默认关闭，换配置或设为 nil 会取消这个方向的请求。
    public var pullToRefresh: HYListRefresh? {
        get { refreshCoordinator?.configuration(for: .top) }
        set { configureRefresh(.top, with: newValue) }
    }

    /// 上拉分页。默认关闭，换配置或设为 nil 会取消分页并清除末页标记。
    public var loadMore: HYListRefresh? {
        get { refreshCoordinator?.configuration(for: .bottom) }
        set { configureRefresh(.bottom, with: newValue) }
    }

    /// 正在刷新首屏数据。
    public var isRefreshing: Bool { refreshCoordinator?.activeEdge == .top }

    /// 正在加载下一页。
    public var isLoadingMore: Bool { refreshCoordinator?.activeEdge == .bottom }

    /// 最近一次加载已明确到达末页。刷新成功或调用 resetLoadMore 后恢复。
    public var hasNoMoreData: Bool { refreshCoordinator?.noMoreData ?? false }

    /// 主动刷新，不改变滚动位置。会取代未完成的分页。已刷新中或未配置时返回 false。
    @discardableResult
    public func beginRefreshing() -> Bool {
        guard !isShowingSkeleton else { return false }
        return refreshCoordinator?.begin(.top) ?? false
    }

    /// 主动请求下一页。未配置、已有请求或到达末页时返回 false。
    @discardableResult
    public func beginLoadingMore() -> Bool {
        guard !isShowingSkeleton else { return false }
        return refreshCoordinator?.begin(.bottom) ?? false
    }

    /// 停止本次手势并取消当前请求。切换查询条件时应在更换数据源前调用。
    public func cancelLoading() { refreshCoordinator?.cancel() }

    /// 取消未完成的分页，清除末页标记，不自动发起请求。
    public func resetLoadMore() { refreshCoordinator?.resetLoadMore() }

    private func configureRefresh(_ edge: ListRefreshEdge, with config: HYListRefresh?) {
        if config == nil && refreshCoordinator == nil { return }
        if refreshCoordinator == nil {
            refreshCoordinator = ListRefreshCoordinator(host: self, scroller: list.scroller)
            list.dragEndTargetY = { [weak self] in self?.refreshCoordinator?.releaseTarget }
            list.onUserScroll = { [weak self] delta in self?.updateRefresh(delta: delta) }
            list.endedInteractiveDragging = { [weak self] _ in
                guard let self else { return }
                let state = self.list.scroller.panGestureRecognizer.state
                self.refreshCoordinator?.endDrag(cancelled: state == .cancelled || state == .failed)
            }
            list.didEndScrolling = { [weak self] decelerated in
                guard let coordinator = self?.refreshCoordinator else { return }
                coordinator.stopGesture()
                if decelerated { coordinator.restoreLoadingPosition() }
            }
        }
        refreshCoordinator?.configure(edge, with: config)
        if refreshCoordinator?.isEnabled == false {
            refreshCoordinator = nil
            list.dragEndTargetY = nil
            list.onUserScroll = nil
            list.endedInteractiveDragging = { _ in }
            list.didEndScrolling = nil
        }
        layoutRefresh()
    }

    private var scrollLimit: CGFloat {
        max(0, list.scroller.contentSize.height - list.scroller.bounds.height)
    }

    private func updateRefresh(delta: CGFloat) {
        guard let refreshCoordinator else { return }
        // 虚拟列表在中间区域会重置偏移。仅在末行进入节点范围后判断预加载距离。
        let limit = scrollLimit
        var canPreload = false
        if loadMorePreloadDistance != nil, limit > headerTravel, !items.isEmpty,
            case .known = list.visibleBottomContentOffset()
        {
            canPreload = true
        }
        refreshCoordinator.scroll(
            offset: list.scroller.contentOffset.y, limit: limit, delta: delta,
            preloadDistance: loadMorePreloadDistance, hasScrollableRows: canPreload)
    }

    private func layoutRefresh() {
        guard let refreshCoordinator else { return }
        let top = (listHost?.frame.minY ?? 0) + remainingHeaderHeight
        refreshCoordinator.layout(topInset: top)
    }
}

extension HYListView {
    private func reorderRole(at index: Int) -> ListReorderRole {
        guard !hasPendingData, let reordering, submitted.indices.contains(index),
            case .row(let model, let header) = submitted[index]
        else { return .fixed }
        if let sections = reordering.sections {
            // 首个组头之前没有落点，后续组头只让位，不能被提起。
            if index == submitted.count - items.count { return .fixed }
            if sections.isHeader(model) { return .sectionHeader }
        }
        if header?.model.id == model.id { return .fixed }
        return reordering.canMove(model) ? .item : .fixed
    }

    /// 使用组号和行号移动普通行。仅用于 grouped 排序，目标下标以移除源行后的数组为准。
    /// 支持插入组末尾或空组的第 0 行。越界、越过锁定行或位置无变化时返回 false。
    @discardableResult
    public func moveItem(from source: IndexPath, to destination: IndexPath) -> Bool {
        guard !hasPendingData, let sections = reordering?.sections else { return false }
        let layout = ListReorderSections(items, isHeader: sections.isHeader)
        guard let start = layout.index(of: source),
            let end = layout.index(of: destination, removing: source)
        else { return false }
        let headerCount = submitted.count - items.count
        return commitReorder(
            from: start + headerCount, to: end + headerCount, positions: (source, destination))
    }

    /// 使用数据快照中的下标移动一行，适用于键盘、菜单和辅助功能操作。
    /// 目标为移动后的下标。排序未开启、越过固定行、位置无变化或尚未布局时返回 false。
    @discardableResult
    public func moveItem(from source: Int, to destination: Int) -> Bool {
        guard source != destination, items.indices.contains(source),
            items.indices.contains(destination)
        else { return false }
        let headerCount = submitted.count - items.count
        return commitReorder(from: source + headerCount, to: destination + headerCount)
    }

    // 只移动一个条目。页头占位只参与引擎下标计算。
    @discardableResult
    private func commitReorder(
        from source: Int, to destination: Int, drop: ListReorderDrop? = nil,
        positions: (IndexPath, IndexPath)? = nil
    ) -> Bool {
        // 权限闭包可能读取实时状态，松手时再次校验整段，不能跳过途中变为锁定的行。
        let range = min(source, destination)...max(source, destination)
        guard source != destination, let reordering, reorderRole(at: source) == .item,
            range.allSatisfy({ reorderRole(at: $0) != .fixed })
        else { return false }
        let headerCount = submitted.count - items.count
        let start = source - headerCount
        let end = destination - headerCount
        var move = positions
        if move == nil, let sections = reordering.sections {
            let layout = ListReorderSections(items, isHeader: sections.isHeader)
            move = layout.positions(from: start, to: end)
            guard move != nil else { return false }
        }
        if drop == nil {
            reorderCoordinator?.cancel()
            closeSwipeActions(animated: false)
        }
        let model = items.remove(at: start)
        items.insert(model, at: end)
        submitted.remove(at: source)
        // 新位置前一行携带目标组的吸顶描述，包括目标组只有组头的情况。
        var header: HostedListHeader<Model, Content>?
        if destination > 0, case .row(_, let previous) = submitted[destination - 1] {
            header = previous
        }
        let entry = Entry.row(model, header)
        submitted.insert(entry, at: destination)
        let anchor = drop.map {
            HYListViewScrollToItem(
                index: destination, position: .top($0.top), animated: false,
                curve: .standard(duration: nil), directionHint: destination > source ? .down : .up)
        }
        list.transaction(
            deleteIndices: [HYListViewDeleteItem(index: source, directionHint: nil)],
            insertIndicesAndItems: [
                HYListViewInsertItem(
                    index: destination, previousIndex: source, item: makeItem(entry),
                    directionHint: nil)
            ],
            updateIndicesAndItems: [], options: [.synchronous, .lowLatency],
            scrollToItem: anchor, updateOpaqueState: nil
        ) { [weak self] _ in
            // 连续滚动时上一笔可见区事务可能尚未出队，此时按下标取到的仍是旧行。
            guard let self, let drop, !hasPendingData,
                let row = list.itemNodeAtIndex(destination)
            else { return }
            ListReorderCoordinator.settle(row, from: drop.previewCenter)
        }
        if let (from, to) = move { reordering.sections?.move(from, to) }
        reordering.onMove(items)
        return true
    }
}

// 分页容器只记录一行的位置。列表引擎的滚动偏移可能在预加载过程中重置，不能跨页保存。
extension HYListView {
    struct ReadingPosition {
        let id: Model.ID
        let top: CGFloat
    }

    var readingPosition: ReadingPosition? {
        guard let range = list.displayedItemRange.visibleRange else { return nil }
        // 引擎把底边恰好贴在视口上沿的上一行也算作可见。跳过它，避免保存已读完的行。
        for index in range.firstIndex...range.lastIndex where submitted.indices.contains(index) {
            if let id = submitted[index].id, let frame = list.itemNodeAtIndex(index)?.apparentFrame,
                frame.maxY > 0
            {
                return ReadingPosition(id: id, top: frame.minY)
            }
        }
        return nil
    }

    func coordinatePaging(with pan: UIPanGestureRecognizer) {
        list.scroller.panGestureRecognizer.require(toFail: pan)
    }

    // 跨分类复用时清除旧交互，即使两页拥有相同的行 ID 也要重新定位。
    func replacePage(with models: [Model], restoring position: ReadingPosition?) {
        cancelLoading()
        if let previous = displayedPlaceholder as? ListSkeletonView {
            previous.removeFromSuperview()
            displayedPlaceholder = nil
        }
        resetLoadMore()
        list.stopScrolling()
        closeSwipeActions(animated: false)
        pendingScroll = nil
        pendingHeaderOffset = nil
        guard apply(models) else {
            apply([])
            return
        }
        if let position {
            restoreReadingPosition(position)
        } else {
            pendingHeaderOffset = headerTravel
        }
    }

    func restoreReadingPosition(_ position: ReadingPosition) {
        if items.contains(where: { $0.id == position.id }) {
            pendingScroll = (position.id, false, min(0, position.top))
        } else {
            pendingHeaderOffset = headerTravel
        }
        setNeedsLayout()
    }
}

extension HYListView {
    // 与列表共用同一条原生 pan 和减速曲线，经过吸顶点时不切换手势。
    func routeVerticalPan(to host: UIView?) {
        let pan = list.scroller.panGestureRecognizer
        list.scroller.limitsPanToVertical = host != nil
        let target: UIView = host ?? list.view
        if pan.view !== target { target.addGestureRecognizer(pan) }
    }

    func endPageInteraction() {
        refreshCoordinator?.stopGesture()
        reorderCoordinator?.cancel()
        closeSwipeActions(animated: false)
        if headerTravel > 0 { list.stopScrolling() }
    }

    var collapsedDistance: CGFloat { collapse(for: list.visibleContentOffset()) }

    private var remainingHeaderHeight: CGFloat {
        headerTravel > 0 ? headerTravel - collapsedDistance : 0
    }

    private func collapse(for offset: HYListViewVisibleContentOffset) -> CGFloat {
        switch offset {
        case .known(let value): return min(headerTravel, max(0, value))
        case .unknown: return headerTravel
        case .none: return 0
        }
    }

    func prepareHeader(travel: CGFloat, offset: CGFloat) {
        guard headerTravel != travel else { return }
        let wasDeep = headerTravel > 0 && collapsedDistance == headerTravel
        let anchor = wasDeep ? readingPosition : nil
        headerTravel = travel
        list.minimumScrollDistance = travel
        hasPendingData = true
        if let anchor, pendingScroll == nil {
            pendingScroll = (anchor.id, false, min(0, anchor.top))
        } else if !wasDeep || offset < travel {
            pendingHeaderOffset = offset
        }
        list.visibleContentOffsetChanged = { [weak self] position, _ in
            guard let self, self.headerTravel > 0 else { return }
            if case .none = position { return }
            let offset = self.collapse(for: position)
            self.header?.move(to: offset)
            self.refreshCoordinator?.layout(
                topInset: (self.listHost?.frame.minY ?? 0) + self.headerTravel - offset)
            self.onPageOffsetChange?(offset)
        }
        setNeedsLayout()
    }

    // 仅在页面进入横向视口时同步。已吸顶的两个分类可以保留不同的阅读位置。
    func alignHeader(to offset: CGFloat) {
        guard headerTravel > 0 else { return }
        if pendingScroll == nil && pendingHeaderOffset == nil
            && abs(collapsedDistance - offset) < 0.01
        {
            return
        }
        if offset < headerTravel {
            pendingScroll = nil
            pendingHeaderOffset = offset
        } else if pendingScroll == nil && collapsedDistance != headerTravel {
            pendingHeaderOffset = headerTravel
        }
        if pendingHeaderOffset != nil { setNeedsLayout() }
    }
}
