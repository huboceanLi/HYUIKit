import HYAsyncDisplayKit
import UIKit

/// 使用稳定标识更新的纵向列表。只为可见区域及预加载范围内的行创建内容视图。
///
/// 在主线程调用。模型宜用值类型，等值比较应覆盖所有影响内容和高度的字段。
/// 行内交互使用 UIKit 控件。需要自定义异步节点或精确事务时使用 `HYListViewNode`。
public final class HYListView<Model: Identifiable & Equatable, Content: UIView>: UIView {
    // 组头被删除或替换后，即使文章内容相同，也要更新该行所属的分组。
    private struct Entry: Identifiable, Equatable {
        let model: Model
        let header: HostedListHeader<Model, Content>?
        var id: Model.ID { model.id }
    }

    private let list = HYListViewNode()
    private let swipeCoordinator: ListSwipeCoordinator?
    private let makeEntries: ([Model]) -> [Entry]
    private let makeItem: (Entry) -> HYListViewItem
    private var submitted: [Entry] = []
    private var viewport = CGSize.zero
    private var hasPendingData = false
    private var needsPresentationUpdate = false
    private var pendingAnimation = false
    private var pendingScroll: (id: Model.ID, animated: Bool)?

    /// 最近一次被接受的数据快照。实际节点在下一次布局时更新。
    public private(set) var items: [Model] = []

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
        makeEntries = { models in
            var header: HostedListHeader<Model, Content>?
            return models.map { model in
                if isPinnedHeader?(model) == true {
                    header = HostedListHeader(
                        model: model, height: height, makeView: makeView, configure: configure)
                }
                return Entry(model: model, header: header)
            }
        }
        makeItem = { entry in
            HostedListItem(
                model: entry.model, header: entry.header, height: height,
                swipe: swipe,
                makeView: makeView,
                configure: configure
            )
        }
        super.init(frame: .zero)
        list.isAccessibilityContainer = false
        list.useMainQueueTransactions = true
        list.synchronizesFrameWithLayout = true
        list.verticalScrollIndicatorColor = .tertiaryLabel
        addSubview(list.view)
        if let swipeCoordinator {
            swipeCoordinator.attach(to: list.view, scrollPan: list.scroller.panGestureRecognizer)
            list.beganInteractiveDragging = { [weak swipeCoordinator] _ in
                swipeCoordinator?.closeAll(animated: true)
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// 提交一份完整快照。同一轮布局中的多次提交合并到最后一次。
    ///
    /// - Returns: 标识重复时返回 false 并保留原快照，否则返回 true。
    @discardableResult
    public func apply(_ models: [Model], animated: Bool = false) -> Bool {
        var identifiers = Set<Model.ID>()
        identifiers.reserveCapacity(models.count)
        for model in models {
            guard identifiers.insert(model.id).inserted else { return false }
        }
        items = models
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
        pendingScroll = (id, animated)
        setNeedsLayout()
    }

    /// 字体、语言或颜色变化时重新测量并绑定现有行及吸顶组头，保留模型标识和滚动容器。
    public func invalidatePresentation() {
        needsPresentationUpdate = true
        hasPendingData = true
        setNeedsLayout()
    }

    /// 将尺寸和内容合并在同一笔事务里，首次获得有效宽度后才测量行。
    public override func layoutSubviews() {
        super.layoutSubviews()
        let size = bounds.size
        guard size.width > 0, size.height > 0 else { return }

        guard size != viewport || hasPendingData || pendingScroll != nil else { return }
        let snapshot = hasPendingData ? makeEntries(items) : submitted
        let changes = hasPendingData
            ? ListChanges(from: submitted, to: snapshot, reconfigureAll: needsPresentationUpdate)
            : ListChanges()
        let resize = viewport != size
        let motion = UIView.areAnimationsEnabled && !UIAccessibility.isReduceMotionEnabled
        let target = pendingScroll.flatMap { request -> HYListViewScrollToItem? in
            guard let index = snapshot.firstIndex(where: { $0.id == request.id }) else {
                return nil
            }
            let firstVisible = list.displayedItemRange.visibleRange?.firstIndex ?? 0
            var topOffset: CGFloat = 0
            if let header = snapshot[index].header, header.model.id != request.id {
                topOffset = header.measuredHeight(for: size.width)
            }
            return HYListViewScrollToItem(
                index: index, position: .top(topOffset), animated: motion && request.animated,
                curve: .standard(duration: 0.3), directionHint: index > firstVisible ? .down : .up
            )
        }
        var options: HYListViewDeleteAndInsertOptions = [.synchronous, .lowLatency]
        if motion && pendingAnimation && !submitted.isEmpty {
            options.insert(.animateInsertion)
        }

        // 下一笔事务的旧坐标取自已入队的快照，避免连续刷新时仍按屏幕上的旧索引删除。
        submitted = snapshot
        viewport = size
        pendingScroll = nil
        hasPendingData = false
        needsPresentationUpdate = false
        pendingAnimation = false
        guard resize || !changes.isEmpty || target != nil else { return }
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
            updateOpaqueState: nil
        )
    }
}
