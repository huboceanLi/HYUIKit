import HYAsyncDisplayKit
import HYSwiftSignalKit
import HYUIKitRuntimeUtils
import UIKit

private let insertionAnimationDuration: Double = 0.4

extension CGPoint {
    /// 将列表触点换算到行内。命中测试使用内容原点，高亮位置相对行的外框。
    fileprivate func relativeToItem(frame: CGRect, boundsOrigin: CGPoint = .zero) -> CGPoint {
        CGPoint(x: x - frame.minX + boundsOrigin.x, y: y - frame.minY + boundsOrigin.y)
    }
}

/// 程序定位先调整列表，再决定是否需要播放位移动画。
public enum HYListViewProgrammaticScrollEvent {
    /// 目标布局即将应用，当前几何还不能作为屏幕位置。
    case preparing
    /// 已算出非零位移，可以观察接下来的显示帧。
    case startedMoving
    /// 无动画定位已一次性应用实际位移。
    case movedImmediately
    /// 定位结束。目标与当前位置相同时没有滚动位移。
    case finished(moved: Bool)
}

private struct VisibleHeaderNodeId: Hashable {
    var id: HYListViewItemNode.HeaderId
    var affinity: Int
}

private final class HYListViewBackingLayer: CALayer {
    override func setNeedsLayout() {
    }

    override func layoutSublayers() {
    }

    override func setNeedsDisplay() {
    }

    override func displayIfNeeded() {
    }

    override func needsDisplay() -> Bool {
        return false
    }

    override func display() {
    }
}

public final class HYListViewBackingView: UIView {
    public fileprivate(set) weak var target: HYListViewNode?

    override public class var layerClass: AnyClass {
        return HYListViewBackingLayer.self
    }

    override public func setNeedsLayout() {
    }

    override public func layoutSubviews() {
    }

    override public func setNeedsDisplay() {
    }

    override public func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        self.target?.touchesBegan(touches, with: event)
    }

    override public func touchesCancelled(_ touches: Set<UITouch>?, with event: UIEvent?) {
        self.target?.touchesCancelled(touches, with: event)
    }

    override public func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        self.target?.touchesMoved(touches, with: event)
    }

    override public func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        self.target?.touchesEnded(touches, with: event)
    }

    override public func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if !self.isHidden, let target = self.target {
            if target.bounds.contains(point) {
                target.recordScrollStoppingTouch(in: event)
                if target.decelerationAnimator != nil {
                    target.decelerationAnimator?.isPaused = true
                    target.decelerationAnimator = nil
                    target.scroller.forceDecelerating = false
                }
            }
            if !target.allowsItemTouches {
                return self.isUserInteractionEnabled && self.alpha > 0.01
                    && self.point(inside: point, with: event) ? self : nil
            }
            if target.limitHitTestToNodes, !target.internalHitTest(point, with: event) {
                return nil
            }
            if let result = target.headerHitTest(point, with: event) {
                return result
            }
        }
        return super.hitTest(point, with: event)
    }

    override public func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
        return self.target?.accessibilityScroll(direction) ?? false
    }
}

private final class HYListViewTimerProxy: NSObject {
    private let action: () -> Void

    init(_ action: @escaping () -> Void) {
        self.action = action
        super.init()
    }

    @objc func timerEvent() {
        self.action()
    }
}

public enum HYListViewVisibleContentOffset {
    case known(CGFloat)
    case unknown
    case none
}

public enum HYListViewScrollDirection {
    case up
    case down
}

public struct HYListViewKeepTopItemOverscrollBackground {
    public let color: UIColor
    public let direction: Bool

    public init(color: UIColor, direction: Bool) {
        self.color = color
        self.direction = direction
    }

    fileprivate func isEqual(to: HYListViewKeepTopItemOverscrollBackground) -> Bool {
        if !self.color.isEqual(to.color) {
            return false
        }
        if self.direction != to.direction {
            return false
        }
        return true
    }
}

public enum HYListViewGeneralScrollDirection {
    case up
    case down
}

/// 支持异步节点和精确增量事务的列表引擎。常规 UIKit 列表可直接使用 HYListView。
open class HYListViewNode: ASDisplayNode, HYListViewProtocol {
    public struct ScrollingIndicatorState {
        public struct Item {
            public var index: Int
            public var offset: CGFloat
            public var height: CGFloat

            public init(
                index: Int,
                offset: CGFloat,
                height: CGFloat
            ) {
                self.index = index
                self.offset = offset
                self.height = height
            }
        }

        public var insets: UIEdgeInsets
        public var topItem: Item
        public var bottomItem: Item
        public var itemCount: Int

        public init(
            insets: UIEdgeInsets,
            topItem: Item,
            bottomItem: Item,
            itemCount: Int
        ) {
            self.insets = insets
            self.topItem = topItem
            self.bottomItem = bottomItem
            self.itemCount = itemCount
        }
    }

    public final let scroller: HYListViewScroller
    public private(set) final var visibleSize: CGSize = CGSize()
    /// 开启后，尺寸事务在同一轮布局中更新列表外框和条目。默认由宿主设置外框。
    public var synchronizesFrameWithLayout = false
    public private(set) final var insets = UIEdgeInsets()
    public final var visualInsets: UIEdgeInsets?
    private var itemOffsetInsets: UIEdgeInsets?
    public final var dynamicVisualInsets: (() -> UIEdgeInsets)?
    public private(set) final var headerInsets = UIEdgeInsets()
    public private(set) final var scrollIndicatorInsets = UIEdgeInsets()
    private final var ensureTopInsetForOverlayHighlightedItems: CGFloat?
    private final var lastContentOffset: CGPoint = CGPoint()
    private final var lastContentOffsetTimestamp: CFAbsoluteTime = 0.0
    private final var ignoreScrollingEvents: Bool = false
    public final var globalIgnoreScrollingEvents: Bool = false
    public final var ignoreStopScrolling: Bool = false

    private let infiniteScrollSize: CGFloat

    private final var displayLink: CADisplayLink!
    private final var needsAnimations = false

    public final var rotated = false
    public final var experimentalSnapScrollToItem = false
    public final var experimentalSnapScrollToPinnedItem = false
    public final var useMainQueueTransactions = false

    public final var scrollEnabled: Bool = true {
        didSet {
            self.scroller.isScrollEnabled = self.scrollEnabled
        }
    }

    private final var invisibleInset: CGFloat = 500.0
    public var preloadPages: Bool = true {
        didSet {
            if self.preloadPages != oldValue {
                self.invisibleInset = self.preloadPages ? 500.0 : 20.0
                if self.preloadPages {
                    self.enqueueUpdateVisibleItems(synchronous: false)
                }
            }
        }
    }

    public final var keepMinimalScrollHeightWithTopInset: CGFloat?

    // 折叠区是一行真实的滚动内容。短列表也要能滚过它，边界校正和系统减速共用同一个下界。
    var minimumScrollDistance: CGFloat = 0

    public final var itemNodeHitTest: ((CGPoint) -> Bool)?

    public final var stackFromBottom: Bool = false
    public final var stackFromBottomInsetItemFactor: CGFloat = 0.0
    public final var limitHitTestToNodes: Bool = false
    /// 关闭后保留列表级交互，行内控件不接收触摸。
    public final var allowsItemTouches = true
    public final var keepTopItemOverscrollBackground: HYListViewKeepTopItemOverscrollBackground? {
        didSet {
            if let value = self.keepTopItemOverscrollBackground {
                self.topItemOverscrollBackground?.color = value.color
            }
            self.updateTopItemOverscrollBackground(transition: .immediate)
        }
    }
    public final var keepBottomItemOverscrollBackground: UIColor? {
        didSet {
            if let color = self.keepBottomItemOverscrollBackground {
                self.bottomItemOverscrollBackground?.backgroundColor = color
            }
            self.updateBottomItemOverscrollBackground()
        }
    }
    public final var snapToBottomInsetUntilFirstInteraction: Bool = false
    public final var allowInsetFixWhileTracking: Bool = false

    public final var updateFloatingHeaderOffset:
        ((CGFloat, HYContainedViewLayoutTransition) -> Void)?
    public final var didScrollWithOffset:
        ((CGFloat, HYContainedViewLayoutTransition, HYListViewItemNode?, Bool) -> Void)?
    /// 提供程序定位的显示时机，供界面读取动画中的可见消息。
    public var programmaticScrollChanged: ((HYListViewProgrammaticScrollEvent) -> Void)?
    public final var addContentOffset: ((CGFloat, HYListViewItemNode?) -> Void)?
    public final var shouldStopScrolling: ((CGFloat) -> Bool)?
    public final var onContentsUpdated: ((HYContainedViewLayoutTransition) -> Void)?

    public private(set) final var edgeEffectExtension: CGFloat = 0.0
    public final var onEdgeEffectExtensionUpdated: ((HYContainedViewLayoutTransition) -> Void)?

    public final var updateScrollingIndicator:
        ((ScrollingIndicatorState?, HYContainedViewLayoutTransition) -> Void)?

    private var topItemOverscrollBackground: HYListViewOverscrollBackgroundNode?
    private var bottomItemOverscrollBackground: ASDisplayNode?

    private var itemHighlightOverlayBackground: ASDisplayNode?

    private var verticalScrollIndicator: HYListViewImageNode?
    public var verticalScrollIndicatorColor: UIColor? {
        didSet {
            if let fillColor = self.verticalScrollIndicatorColor {
                if self.verticalScrollIndicator == nil {
                    let verticalScrollIndicator = HYListViewImageNode()
                    verticalScrollIndicator.isUserInteractionEnabled = false
                    verticalScrollIndicator.alpha = 0.0
                    self.verticalScrollIndicator = verticalScrollIndicator
                    self.addSubnode(verticalScrollIndicator)
                }
                // 主题变化后，已显示的滚动指示器也应更新颜色。
                self.verticalScrollIndicator?.image =
                    hyListViewGenerateStretchableFilledCircleImage(
                        diameter: 3.0,
                        color: fillColor
                    )
            } else {
                self.verticalScrollIndicator?.removeFromSupernode()
                self.verticalScrollIndicator = nil
            }
        }
    }
    public final var verticalScrollIndicatorFollowsOverscroll: Bool = false
    /// Offsets the vertical scroll indicator from the side edge by the horizontal `scrollIndicatorInsets`
    /// (which default to the list insets, so a list inset by the safe area keeps its indicator inside it).
    public final var verticalScrollIndicatorRespectsSideInsets: Bool = false

    private var touchesPosition = CGPoint()
    public private(set) var isTracking = false
    // Per-gesture drag state. Private deliberately: the two halves mean nothing apart, and a consumer
    // recombining them is a consumer that can get half of it wrong — read
    // `didInteractivelyDragFromTopOrigin` instead. `trackingOffset` is reset on pan-begin (NOT on
    // pan-end), so it stays readable by whatever layout pass follows the gesture.
    private var trackingOffset: CGFloat = 0.0
    private var beganTrackingAtTopOrigin = false
    /// True when the current-or-most-recent touch sequence was a real interactive drag — the finger moved
    /// the content — that began pinned to the content origin (within 10pt). In a rotated chat list that
    /// origin is the newest-message edge.
    public var didInteractivelyDragFromTopOrigin: Bool {
        return !self.trackingOffset.isZero && self.beganTrackingAtTopOrigin
    }
    public private(set) var isDragging = false
    public private(set) var isDeceleratingAfterTracking = false

    private var isTrackingOrDecelerating: Bool {
        return self.isTracking || self.isDragging || self.isDeceleratingAfterTracking
    }

    private final var transactionQueue: HYListViewTransactionQueue
    private final var transactionOffset: CGFloat = 0.0

    private final var enqueuedUpdateVisibleItems = false

    private final var createdItemNodes = 0

    public final var synchronousNodes = false
    public final var debugInfo = false

    public final var useSingleDimensionTouchPoint = false

    public var enableExtractedBackgrounds: Bool = false {
        didSet {
            if self.enableExtractedBackgrounds != oldValue {
                if self.enableExtractedBackgrounds {
                    let extractedBackgroundsContainerNode = ASDisplayNode()
                    self.extractedBackgroundsContainerNode = extractedBackgroundsContainerNode
                    self.insertSubnode(extractedBackgroundsContainerNode, at: 0)
                } else if let extractedBackgroundsContainerNode = self
                    .extractedBackgroundsContainerNode
                {
                    self.extractedBackgroundsContainerNode = nil
                    extractedBackgroundsContainerNode.removeFromSupernode()
                }
            }
        }
    }
    private final var extractedBackgroundsContainerNode: ASDisplayNode?

    private final var items: [HYListViewItem] = []
    // 事务可能排队。视口回调需要与当前节点下标对应的快照，而非宿主最近提交的快照。
    var viewportItems: [HYListViewItem] { items }
    private final var itemNodes: [HYListViewItemNode] = []
    private final var itemHeaderNodes: [VisibleHeaderNodeId: HYListViewItemHeaderNode] = [:]

    public final var itemHeaderNodesAlpha: CGFloat = 1.0

    public final var displayedItemRangeChanged: (HYListViewDisplayedItemRange, Any?) -> Void = {
        _, _ in
    }
    public private(set) final var displayedItemRange: HYListViewDisplayedItemRange =
        HYListViewDisplayedItemRange(loadedRange: nil, visibleRange: nil)
    public private(set) final var internalDisplayedItemRange: HYListViewDisplayedItemRange?

    public private(set) final var opaqueTransactionState: Any?

    public final var visibleContentOffsetChanged:
        (HYListViewVisibleContentOffset, HYContainedViewLayoutTransition) -> Void = { _, _ in }
    public final var visibleBottomContentOffsetChanged: (HYListViewVisibleContentOffset) -> Void = {
        _ in
    }
    // 只报告用户拖动和随后的惯性滚动，排除布局、事务定位和拖动排序的位移。
    var onUserScroll: ((CGFloat) -> Void)?
    var onScrollEvent: ((HYListScrollEvent) -> Void)?
    var onViewportUpdated: ((_ force: Bool) -> Void)?
    // 松手时允许宿主指定回弹终点，惯性和回弹仍由 UIScrollView 驱动。
    var dragEndTargetY: (() -> CGFloat?)?

    /// 开始拖动时通知宿主，可在此取消自定义上下文手势。
    public final var beganInteractiveDragging: (CGPoint) -> Void = { _ in }
    public final var endedInteractiveDragging: (CGPoint) -> Void = { _ in }
    public final var didEndScrolling: ((Bool) -> Void)?
    public final var didEndScrollingWithOverscroll: (() -> Void)?

    private var currentGeneralScrollDirection: HYListViewGeneralScrollDirection?
    public final var generalScrollDirectionUpdated: (HYListViewGeneralScrollDirection) -> Void = {
        _ in
    }

    public var autoScrollWhenReordering = true
    public private(set) var isReordering = false
    public final var willBeginReorder: (CGPoint) -> Void = { _ in }
    public final var reorderBegan: () -> Void = {}
    public final var reorderItem: (Int, Int, Any?) -> Signal<Bool, NoError> = { _, _, _ in
        return .single(false)
    }
    public final var reorderCompleted: (Any?) -> Void = { _ in }

    private final var animations: [HYListViewAnimation] = []
    private final var actionsForVSync: [() -> Void] = []
    private final var inVSync = false

    private var tapGestureRecognizer: UITapGestureRecognizer?
    public final var tapped: (() -> Void)? {
        didSet {
            self.tapGestureRecognizer?.isEnabled = self.tapped != nil || self.tappedAt != nil
        }
    }
    /// 带列表坐标的空白点击回调；使用示例：详情页仅点击非消息区域时收起键盘。
    public final var tappedAt: ((CGPoint) -> Void)? {
        didSet { self.tapGestureRecognizer?.isEnabled = self.tapped != nil || self.tappedAt != nil }
    }
    /// 在触摸开始时判断列表单击是否应接收此触摸，子视图可保留自己的交互。
    public final var shouldReceiveTap: ((UITouch) -> Bool)?
    /// 预览中的滚动触摸只控制列表，静止后的独立单击才打开会话。
    public final var suppressesTapsDuringScroll = false
    private weak var scrollStoppingTouch: UITouch?
    public final var getCustomItemDeleteAnimationDuration: ((HYListViewItemNode) -> Double?)?

    private var selectionTouchLocation: CGPoint?
    private var selectionTouchDelayTimer: Foundation.Timer?
    private var selectionLongTapDelayTimer: Foundation.Timer?
    private var flashNodesDelayTimer: Foundation.Timer?
    private var flashScrollIndicatorTimer: Foundation.Timer?
    private var highlightedItemIndex: Int?
    private var scrolledToItem: (Int, HYListViewScrollPosition)?
    private var reorderNode: HYListViewReorderingItemNode?
    private var reorderFeedback: UIImpactFeedbackGenerator?
    private var reorderFeedbackDisposable: MetaDisposable?
    private var reorderInProgress: Bool = false
    private var reorderingItemsCompleted: (() -> Void)?
    private var reorderScrollStartTimestamp: Double?
    private var reorderScrollUpdateTimestamp: Double?
    private var reorderLastTimestamp: Double?
    public var reorderedItemHasShadow = true
    public var reorderingRequiresLongPress = false

    private let waitingForNodesDisposable = MetaDisposable()

    private var auxiliaryDisplayLinkHandle: HYSharedDisplayLinkDriver.Link?
    private var debugView: UIView?
    private var isAuxiliaryDisplayLinkEnabled: Bool = false {
        didSet {
            if self.isAuxiliaryDisplayLinkEnabled {
                if self.auxiliaryDisplayLinkHandle == nil {
                    self.auxiliaryDisplayLinkHandle = HYSharedDisplayLinkDriver.shared.add(
                        framesPerSecond: .max,
                        { [weak self] _ in
                            guard let self else {
                                return
                            }
                            if self.debugView == nil {
                                let debugView = UIView(
                                    frame: CGRect(
                                        origin: CGPoint(), size: CGSize(width: 1.0, height: 1.0)))
                                debugView.backgroundColor = .black
                                debugView.alpha = 0.0001
                                self.debugView = debugView
                                self.view.addSubview(debugView)
                            }
                            if let debugView = self.debugView {
                                if debugView.frame.origin.x == 0.0 {
                                    debugView.frame = CGRect(
                                        origin: CGPoint(x: 1.0, y: 0.0),
                                        size: CGSize(width: 1.0, height: 1.0))
                                } else {
                                    debugView.frame = CGRect(
                                        origin: CGPoint(x: 0.0, y: 0.0),
                                        size: CGSize(width: 1.0, height: 1.0))
                                }
                            }
                        })
                }
            } else if let auxiliaryDisplayLinkHandle = self.auxiliaryDisplayLinkHandle {
                self.auxiliaryDisplayLinkHandle = nil
                auxiliaryDisplayLinkHandle.invalidate()
                if let debugView = self.debugView {
                    self.debugView = nil
                    debugView.removeFromSuperview()
                }
            }

        }
    }

    override public init() {
        class DisplayLinkProxy: NSObject {
            weak var target: HYListViewNode?
            init(target: HYListViewNode) {
                self.target = target
            }

            @objc func displayLinkEvent() {
                self.target?.displayLinkEvent()
            }
        }

        self.transactionQueue = HYListViewTransactionQueue()

        self.scroller = HYListViewScroller()

        self.infiniteScrollSize = 10000.0

        super.init()

        self.isAccessibilityContainer = true

        self.setViewBlock({ () -> UIView in
            return HYListViewBackingView()
        })

        self.clipsToBounds = true

        (self.view as! HYListViewBackingView).target = self

        self.transactionQueue.transactionCompleted = { [weak self] in
            if let strongSelf = self {
                strongSelf.updateVisibleItemRange()
            }
        }

        self.scroller.alwaysBounceVertical = true
        self.scroller.contentSize = CGSize(width: 0.0, height: infiniteScrollSize * 2.0)
        self.scroller.isHidden = true
        self.scroller.delegate = self
        self.scroller.scrollsToTop = false
        self.view.addSubview(self.scroller)
        self.scroller.panGestureRecognizer.cancelsTouchesInView = true
        // 拖动手势从隐藏的滚动视图移到列表后仍需接收触控板与鼠标滚轮。
        self.scroller.panGestureRecognizer.allowedScrollTypesMask = .all
        self.view.addGestureRecognizer(self.scroller.panGestureRecognizer)

        let trackingRecognizer = UIPanGestureRecognizer(
            target: self, action: #selector(self.trackingGesture(_:)))
        trackingRecognizer.delegate = self
        trackingRecognizer.cancelsTouchesInView = false
        self.view.addGestureRecognizer(trackingRecognizer)

        self.view.addGestureRecognizer(
            HYListViewReorderingGestureRecognizer(
                shouldBegin: { [weak self] point in
                    if let strongSelf = self, !strongSelf.isTracking {
                        if let index = strongSelf.itemIndexAtPoint(point) {
                            for i in 0..<strongSelf.itemNodes.count {
                                if strongSelf.itemNodes[i].index == index {
                                    let itemNode = strongSelf.itemNodes[i]
                                    let itemPoint = point.relativeToItem(
                                        frame: itemNode.frame, boundsOrigin: itemNode.bounds.origin)
                                    if itemNode.isReorderable(at: itemPoint) {
                                        let requiresLongPress = strongSelf
                                            .reorderingRequiresLongPress
                                        return (true, requiresLongPress, itemNode)
                                    }
                                    break
                                }
                            }
                        }
                    }
                    return (false, false, nil)
                },
                willBegin: { [weak self] point in
                    self?.willBeginReorder(point)
                },
                began: { [weak self] itemNode in
                    self?.beginReordering(itemNode: itemNode)
                },
                ended: { [weak self] in
                    self?.endReordering()
                },
                moved: { [weak self] offset in
                    self?.updateReordering(offset: offset)
                }))

        let tapGestureRecognizer = UITapGestureRecognizer(
            target: self, action: #selector(self.tapGesture(_:)))
        tapGestureRecognizer.isEnabled = false
        tapGestureRecognizer.cancelsTouchesInView = false
        tapGestureRecognizer.delegate = self
        self.view.addGestureRecognizer(tapGestureRecognizer)
        self.tapGestureRecognizer = tapGestureRecognizer

        self.displayLink = CADisplayLink(
            target: DisplayLinkProxy(target: self),
            selector: #selector(DisplayLinkProxy.displayLinkEvent))
        self.displayLink.add(to: RunLoop.main, forMode: RunLoop.Mode.common)

        if #available(iOS 15.0, iOSApplicationExtension 15.0, *) {
            self.displayLink?.preferredFrameRateRange = CAFrameRateRange(
                minimum: 60.0, maximum: 120.0, preferred: 120.0)
        }

        self.displayLink.isPaused = true
    }

    deinit {
        let _ = { () -> Void in
            self.pauseAnimations()
            self.displayLink.invalidate()

            for i in (0..<self.itemNodes.count).reversed() {
                var itemNode: AnyObject? = self.itemNodes[i]
                self.itemNodes.remove(at: i)
                ASPerformMainThreadDeallocation(&itemNode)
            }
            for key in self.itemHeaderNodes.keys {
                var itemHeaderNode: AnyObject? = self.itemHeaderNodes[key]
                self.itemHeaderNodes.removeValue(forKey: key)
                ASPerformMainThreadDeallocation(&itemHeaderNode)
            }

            self.waitingForNodesDisposable.dispose()
            self.reorderFeedbackDisposable?.dispose()
        }()
    }

    @objc private func tapGesture(_ gestureRecognizer: UITapGestureRecognizer) {
        self.tappedAt?(gestureRecognizer.location(in: self.view))
        self.tapped?()
    }

    private func displayLinkEvent() {
        self.updateAnimations()
    }

    private func setNeedsAnimations() {
        if !self.needsAnimations {
            self.needsAnimations = true
            self.displayLink.isPaused = false
        }
    }

    private func pauseAnimations() {
        if self.needsAnimations {
            self.needsAnimations = false
            self.displayLink.isPaused = true
        }
    }

    private func dispatchOnVSync(forceNext: Bool = false, action: @escaping () -> Void) {

        if self.useMainQueueTransactions && Thread.isMainThread {
            action()
        } else {
            DispatchQueue.main.async(execute: action)
        }
    }

    private func beginReordering(itemNode: HYListViewItemNode) {
        self.isReordering = true
        self.reorderBegan()

        if let reorderNode = self.reorderNode {
            reorderNode.removeFromSupernode()
        }
        let reorderNode = HYListViewReorderingItemNode(
            itemNode: itemNode, initialLocation: itemNode.frame.origin,
            hasShadow: self.reorderedItemHasShadow)
        self.reorderNode = reorderNode
        if let verticalScrollIndicator = self.verticalScrollIndicator {
            self.insertSubnode(reorderNode, belowSubnode: verticalScrollIndicator)
        } else {
            self.addSubnode(reorderNode)
        }
        itemNode.isHidden = true

        if self.reorderFeedback == nil {
            self.reorderFeedback = UIImpactFeedbackGenerator(style: .medium)
        }
        self.reorderFeedback?.impactOccurred()
    }

    private func endReordering() {
        self.itemReorderingTimer?.invalidate()
        self.itemReorderingTimer = nil
        self.lastReorderingOffset = nil

        let f: () -> Void = { [weak self] in
            guard let strongSelf = self else {
                return
            }
            if let reorderNode = strongSelf.reorderNode {
                strongSelf.reorderNode = nil
                if let itemNode = reorderNode.itemNode, itemNode.supernode == strongSelf {
                    strongSelf.reorderItemNodeToFront(itemNode)
                    reorderNode.animateCompletion(completion: { [weak reorderNode] in
                        reorderNode?.removeFromSupernode()
                    })
                    strongSelf.setNeedsAnimations()
                } else {
                    reorderNode.removeFromSupernode()
                }
            }
            strongSelf.reorderCompleted(strongSelf.opaqueTransactionState)
            strongSelf.isReordering = false
        }
        if self.reorderInProgress {
            self.reorderingItemsCompleted = f
        } else {
            f()
        }
    }

    private func updateReordering(offset: CGFloat) {
        if let reorderNode = self.reorderNode {
            if !self.autoScrollWhenReordering,
                case .known(let contentOffset) = self.visibleContentOffset()
            {
                let updatedLocation = reorderNode.initialLocation.y + offset
                if updatedLocation < self.insets.top - contentOffset {
                    return
                }
            }
            reorderNode.updateOffset(offset: offset)
            self.checkItemReordering()
        }
    }

    private var itemReorderingTimer: HYSwiftSignalKit.Timer?
    private var lastReorderingOffset: CGFloat?

    private func checkItemReordering(force: Bool = false) {
        guard let reorderNode = self.reorderNode,
            let verticalTopOffset = reorderNode.currentOffset()
        else {
            return
        }

        if let lastReorderingOffset = self.lastReorderingOffset,
            abs(lastReorderingOffset - verticalTopOffset) < 4.0 && !force
        {
            return
        }

        self.itemReorderingTimer?.invalidate()
        self.itemReorderingTimer = nil

        self.lastReorderingOffset = verticalTopOffset

        if !force {
            self.itemReorderingTimer = HYSwiftSignalKit.Timer(
                timeout: 0.025, repeat: false,
                completion: { [weak self] in
                    self?.checkItemReordering(force: true)
                }, queue: Queue.mainQueue())
            self.itemReorderingTimer?.start()
            return
        }

        let timestamp = CACurrentMediaTime()
        if let reorderItemNode = reorderNode.itemNode, let reorderItemIndex = reorderItemNode.index,
            reorderItemNode.supernode == self
        {
            let verticalOffset = verticalTopOffset
            var closestIndex: (Int, CGFloat)?
            for i in 0..<self.itemNodes.count {
                if let itemNodeIndex = self.itemNodes[i].index, itemNodeIndex != reorderItemIndex {
                    let itemFrame = self.itemNodes[i].apparentContentFrame

                    let offsetToMin = itemFrame.minY - verticalOffset
                    let offsetToMax = itemFrame.maxY - verticalOffset
                    let deltaOffset: CGFloat
                    if abs(offsetToMin) > abs(offsetToMax) {
                        deltaOffset = offsetToMax
                    } else {
                        deltaOffset = offsetToMin
                    }
                    if let (_, closestOffset) = closestIndex {
                        if abs(deltaOffset) < abs(closestOffset) {
                            closestIndex = (itemNodeIndex, deltaOffset)
                        }
                    } else {
                        closestIndex = (itemNodeIndex, deltaOffset)
                    }
                }
            }
            if let (closestIndexValue, offset) = closestIndex {

                var toIndex: Int
                if offset > 0 {
                    toIndex = closestIndexValue
                    if toIndex > reorderItemIndex {
                        toIndex -= 1
                    }
                } else {
                    toIndex = closestIndexValue + 1
                    if toIndex > reorderItemIndex {
                        toIndex -= 1
                    }
                }
                if toIndex != reorderItemNode.index {
                    if let reorderLastTimestamp = self.reorderLastTimestamp,
                        timestamp < reorderLastTimestamp + 0.2
                    {
                        return
                    }
                    if reorderNode.currentState?.0 != reorderItemIndex
                        || reorderNode.currentState?.1 != toIndex
                    {
                        self.reorderLastTimestamp = timestamp

                        reorderNode.currentState = (reorderItemIndex, toIndex)
                        if self.reorderFeedbackDisposable == nil {
                            self.reorderFeedbackDisposable = MetaDisposable()
                        }
                        self.reorderInProgress = true
                        self.reorderFeedbackDisposable?.set(
                            (self.reorderItem(
                                reorderItemIndex, toIndex, self.opaqueTransactionState)
                                |> deliverOnMainQueue).start(next: { [weak self] value in
                                    guard let strongSelf = self else {
                                        return
                                    }

                                    strongSelf.reorderInProgress = false
                                    if let reorderingItemsCompleted = strongSelf
                                        .reorderingItemsCompleted
                                    {
                                        strongSelf.reorderingItemsCompleted = nil
                                        reorderingItemsCompleted()
                                    }

                                    if !value {
                                        return
                                    }
                                    if strongSelf.reorderFeedback == nil {
                                        strongSelf.reorderFeedback = UIImpactFeedbackGenerator(
                                            style: .medium)
                                    }
                                    strongSelf.reorderFeedback?.impactOccurred()
                                }))
                    }
                }
            }

            self.setNeedsAnimations()
        }
    }

    public func flashHeaderItems(duration: Double = 2.0) {
        self.resetHeaderItemsFlashTimer(start: true, duration: duration)
    }

    private func resetHeaderItemsFlashTimer(start: Bool, duration: Double = 0.3) {
        if let flashNodesDelayTimer = self.flashNodesDelayTimer {
            flashNodesDelayTimer.invalidate()
            self.flashNodesDelayTimer = nil
        }

        if start {
            let timer = Foundation.Timer(
                timeInterval: duration,
                target: HYListViewTimerProxy { [weak self] in
                    if let strongSelf = self {
                        if let flashNodesDelayTimer = strongSelf.flashNodesDelayTimer {
                            flashNodesDelayTimer.invalidate()
                            strongSelf.flashNodesDelayTimer = nil
                            strongSelf.updateHeaderItemsFlashing(animated: true)
                        }
                    }
                }, selector: #selector(HYListViewTimerProxy.timerEvent), userInfo: nil,
                repeats: false)
            self.flashNodesDelayTimer = timer
            RunLoop.main.add(timer, forMode: RunLoop.Mode.common)
            self.updateHeaderItemsFlashing(animated: true)
        }
    }

    private func resetScrollIndicatorFlashTimer(start: Bool) {
        if let flashScrollIndicatorTimer = self.flashScrollIndicatorTimer {
            flashScrollIndicatorTimer.invalidate()
            self.flashScrollIndicatorTimer = nil
        }

        if start {
            let timer = Foundation.Timer(
                timeInterval: 0.1,
                target: HYListViewTimerProxy { [weak self] in
                    if let strongSelf = self {
                        if let flashScrollIndicatorTimer = strongSelf.flashScrollIndicatorTimer {
                            flashScrollIndicatorTimer.invalidate()
                            strongSelf.flashScrollIndicatorTimer = nil
                            strongSelf.verticalScrollIndicator?.alpha = 0.0
                            strongSelf.verticalScrollIndicator?.layer.hyListViewAnimateAlpha(
                                from: 1.0, to: 0.0, duration: 0.3)
                        }
                    }
                }, selector: #selector(HYListViewTimerProxy.timerEvent), userInfo: nil,
                repeats: false)
            self.flashScrollIndicatorTimer = timer
            RunLoop.main.add(timer, forMode: RunLoop.Mode.common)
        } else {
            self.verticalScrollIndicator?.layer.removeAnimation(forKey: "opacity")
            self.verticalScrollIndicator?.alpha = 1.0
        }
    }

    private func headerItemsAreFlashing() -> Bool {
        return self.scroller.isDragging || (self.isDeceleratingAfterTracking)
            || self.flashNodesDelayTimer != nil
    }

    private func updateHeaderItemsFlashing(animated: Bool) {
        let flashing = self.headerItemsAreFlashing()
        for (_, headerNode) in self.itemHeaderNodes {
            headerNode.updateFlashingOnScrolling(flashing, animated: animated)
        }
    }

    @objc public func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        self.lastContentOffsetTimestamp = 0.0
        self.resetHeaderItemsFlashTimer(start: false)
        self.updateHeaderItemsFlashing(animated: true)
        self.resetScrollIndicatorFlashTimer(start: false)

        if self.snapToBottomInsetUntilFirstInteraction {
            self.snapToBottomInsetUntilFirstInteraction = false
        }
        self.scrolledToItem = nil
        self.experimentalSnapScrollToPinnedItem = false

        self.scroller.forceDecelerating = false
        self.isDragging = true

        self.beganInteractiveDragging(self.touchesPosition)
        onScrollEvent?(.willBeginDragging)

    }

    public func resetScrolledToItem() {
        self.scrolledToItem = nil
    }

    @objc public func scrollViewWillEndDragging(
        _ scrollView: UIScrollView, withVelocity velocity: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        if let shouldStopScrolling = self.shouldStopScrolling, shouldStopScrolling(velocity.y) {
            targetContentOffset.pointee.y = scrollView.contentOffset.y
        } else if let targetY = dragEndTargetY?() {
            targetContentOffset.pointee.y = targetY
        }
        onScrollEvent?(
            .willEndDragging(velocity: velocity, targetContentOffset: targetContentOffset.pointee))
    }

    @objc public func scrollViewDidEndDragging(
        _ scrollView: UIScrollView, willDecelerate decelerate: Bool
    ) {
        self.isDragging = false
        if decelerate {
            self.lastContentOffsetTimestamp = CACurrentMediaTime()
            self.isDeceleratingAfterTracking = true
            self.updateHeaderItemsFlashing(animated: true)
            self.resetScrollIndicatorFlashTimer(start: false)

            self.isAuxiliaryDisplayLinkEnabled = true

            if scrollView.contentOffset.y < -48.0 {
                self.didEndScrollingWithOverscroll?()
            }
        } else {
            self.isDeceleratingAfterTracking = false
            self.resetHeaderItemsFlashTimer(start: true)
            self.updateHeaderItemsFlashing(animated: true)
            self.resetScrollIndicatorFlashTimer(start: true)

            self.lastContentOffsetTimestamp = 0.0
            self.isAuxiliaryDisplayLinkEnabled = false
        }
        self.ignoreScrollingEvents = true
        self.ignoreScrollingEvents = false
        self.endedInteractiveDragging(self.touchesPosition)
        onScrollEvent?(.didEndDragging(willDecelerate: decelerate))
        if !decelerate {
            self.didEndScrolling?(false)
        }
    }

    /// 将原生减速开始事件转发给列表观察者。
    @objc public func scrollViewWillBeginDecelerating(_ scrollView: UIScrollView) {
        onScrollEvent?(.willBeginDecelerating)
    }

    /// 将原生滚动动画结束事件转发给列表观察者。
    @objc public func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        onScrollEvent?(.didEndScrollingAnimation)
    }

    @objc public func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        self.lastContentOffsetTimestamp = 0.0
        self.isDeceleratingAfterTracking = false
        self.resetHeaderItemsFlashTimer(start: true)
        self.updateHeaderItemsFlashing(animated: true)
        self.resetScrollIndicatorFlashTimer(start: true)
        self.isAuxiliaryDisplayLinkEnabled = false
        if !scrollView.isTracking {
            self.didEndScrolling?(true)
        }
        onScrollEvent?(.didEndDecelerating)
    }

    fileprivate var decelerationAnimator: HYConstantDisplayLinkAnimator?
    private var accumulatedTransferVelocityOffset: CGFloat = 0.0

    public func transferVelocity(_ velocity: CGFloat) {
        self.decelerationAnimator?.isPaused = true
        let startTime = CACurrentMediaTime()
        let decelerationRate: CGFloat = 0.998
        self.scroller.forceDecelerating = true
        self.decelerationAnimator = HYConstantDisplayLinkAnimator(update: { [weak self] in
            guard let strongSelf = self else {
                return
            }
            let t = CACurrentMediaTime() - startTime
            var currentVelocity =
                velocity * 15.0 * CGFloat(pow(Double(decelerationRate), 1000.0 * t))
            strongSelf.accumulatedTransferVelocityOffset += currentVelocity
            let signFactor: CGFloat =
                strongSelf.accumulatedTransferVelocityOffset >= 0.0 ? 1.0 : -1.0
            // 同一窗口可能移到不同倍率的显示器，滚动和指示器都按当前视图对齐。
            let scale = max(1, strongSelf.view.traitCollection.displayScale)
            let remainder = abs(strongSelf.accumulatedTransferVelocityOffset).remainder(
                dividingBy: 1 / scale)
            var currentOffset = strongSelf.scroller.contentOffset
            let addedDela = strongSelf.accumulatedTransferVelocityOffset - remainder * signFactor
            currentOffset.y += addedDela
            strongSelf.accumulatedTransferVelocityOffset -= addedDela
            let maxOffset =
                strongSelf.scroller.contentSize.height - strongSelf.scroller.bounds.height
            if currentOffset.y >= maxOffset {
                currentOffset.y = maxOffset
                currentVelocity = 0.0
            }
            if currentOffset.y < 0.0 {
                currentOffset.y = 0.0
                currentVelocity = 0.0
            }

            if abs(currentVelocity) < 0.1 {
                strongSelf.scroller.forceDecelerating = false
                strongSelf.decelerationAnimator?.isPaused = true
                strongSelf.decelerationAnimator = nil
            }
            var contentOffset = strongSelf.scroller.contentOffset
            contentOffset.y = floor(currentOffset.y * scale) / scale
            strongSelf.scroller.setContentOffset(contentOffset, animated: false)
        })
        self.decelerationAnimator?.isPaused = false
    }

    public var defaultToSynchronousTransactionWhileScrolling: Bool = false

    @objc public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let coasting = self.isDeceleratingAfterTracking && scrollView.isDecelerating
        self.updateScrollViewDidScroll(
            scrollView, synchronous: self.defaultToSynchronousTransactionWhileScrolling,
            userScroll: self.isDragging || coasting)
        scrollView.fixScrollDisplayLink()
    }

    private var generalAccumulatedDeltaY: CGFloat = 0.0
    private var previousDidScrollTimestamp: Double = 0.0

    private var ignoreNextScrollAdjustment: Bool = false

    private func updateScrollViewDidScroll(
        _ scrollView: UIScrollView, synchronous: Bool, userScroll: Bool = false
    ) {
        if self.ignoreScrollingEvents || scroller !== self.scroller {
            return
        }
        if self.globalIgnoreScrollingEvents {
            return
        }

        let nativeOffset = scrollView.contentOffset
        let deltaY = nativeOffset.y - self.lastContentOffset.y

        self.generalAccumulatedDeltaY += deltaY
        if abs(self.generalAccumulatedDeltaY) > 14.0 {
            let direction: HYListViewGeneralScrollDirection =
                self.generalAccumulatedDeltaY < 0 ? .up : .down
            self.generalAccumulatedDeltaY = 0.0
            if self.currentGeneralScrollDirection != direction {
                self.currentGeneralScrollDirection = direction
                self.generalScrollDirectionUpdated(direction)
            }
        }

        self.lastContentOffset = scrollView.contentOffset
        if !self.lastContentOffsetTimestamp.isZero {
            self.lastContentOffsetTimestamp = CACurrentMediaTime()
        }

        self.transactionOffset += -deltaY

        if self.isTracking {
            self.trackingOffset += -deltaY
        }

        if self.useMainQueueTransactions {
            DispatchQueue.main.async { [weak self] in
                self?.enqueueUpdateVisibleItems(synchronous: false)
            }
        } else {
            self.enqueueUpdateVisibleItems(synchronous: false)
        }

        self.didScrollWithOffset?(deltaY, .immediate, nil, self.isTrackingOrDecelerating)

        for itemNode in self.itemNodes {
            itemNode.updateFrame(
                itemNode.frame.offsetBy(dx: 0.0, dy: -deltaY), within: self.visibleSize)
        }

        if !self.snapToBounds(
            snapTopItem: false, stackFromBottom: self.stackFromBottom, insetDeltaOffsetFix: 0.0
        ).offset.isZero {
            self.updateVisibleContentOffset(transition: .immediate)
        }
        self.updateScroller(transition: .immediate)

        self.updateItemHeaders(
            leftInset: self.insets.left, rightInset: self.insets.right, synchronousLoad: false)

        self.updateVisibleContentOffset(transition: .immediate)
        self.updateVisibleItemRange()
        self.updateItemNodesVisibilities(onlyPositive: false, scrolling: true)
        self.onContentsUpdated?(.immediate)
        onScrollEvent?(.didScroll(contentOffset: nativeOffset, deltaY: deltaY))
        if userScroll { self.onUserScroll?(deltaY) }
    }

    private func calculateAdditionalTopInverseInset() -> CGFloat {
        var additionalInverseTopInset: CGFloat = 0.0
        if !self.stackFromBottomInsetItemFactor.isZero {
            var remainingFactor = self.stackFromBottomInsetItemFactor
            for itemNode in self.itemNodes {
                if remainingFactor.isLessThanOrEqualTo(0.0) {
                    break
                }

                let itemFactor: CGFloat
                if CGFloat(1.0).isLessThanOrEqualTo(remainingFactor) {
                    itemFactor = 1.0
                } else {
                    itemFactor = remainingFactor
                }

                additionalInverseTopInset += floor(itemNode.apparentBounds.height * itemFactor)

                remainingFactor -= 1.0
            }
        }
        return additionalInverseTopInset
    }

    private func calculatePinToEdgeTopInset() -> CGFloat {
        var lowestPinnedIndex: Int = Int.max
        for itemNode in self.itemNodes {
            guard let index = itemNode.index, index >= 0, index < self.items.count else { continue }
            if index < lowestPinnedIndex && self.items[index].pinToEdgeWithInset {
                lowestPinnedIndex = index
            }
        }
        guard lowestPinnedIndex != Int.max else { return 0.0 }

        let visibleArea = self.visibleSize.height - self.insets.top - self.insets.bottom

        var totalAboveAndPinned: CGFloat = 0.0
        var sawIndexZero = false
        for itemNode in self.itemNodes {
            guard let index = itemNode.index else { continue }
            if index == 0 {
                sawIndexZero = true
            }
            if index < lowestPinnedIndex {
                totalAboveAndPinned += itemNode.apparentBounds.height
            } else if index == lowestPinnedIndex {
                let pinnedHeight = itemNode.apparentBounds.height
                totalAboveAndPinned +=
                    pinnedHeight - self.pinToEdgeBottomExtension(forPinnedHeight: pinnedHeight)
            }
        }
        guard sawIndexZero else { return 0.0 }

        return max(0.0, visibleArea - totalAboveAndPinned)
    }

    private func pinToEdgeBottomExtension(forPinnedHeight pinnedHeight: CGFloat) -> CGFloat {
        let visibleArea = self.visibleSize.height - self.insets.top - self.insets.bottom
        let halfArea = visibleArea * 0.5
        guard halfArea > 0.0 else { return 0.0 }
        return max(0.0, pinnedHeight - halfArea)
    }

    private func areAllItemsOnScreen() -> Bool {
        if self.itemNodes.count == 0 {
            return true
        }

        var completeHeight: CGFloat = 0.0
        var topItemFound = false
        var bottomItemFound = false

        for i in 0..<self.itemNodes.count {
            if let index = itemNodes[i].index {
                if index == 0 {
                    topItemFound = true
                }
                break
            }
        }

        var effectiveInsets = self.insets
        if topItemFound && !self.stackFromBottomInsetItemFactor.isZero {
            let additionalInverseTopInset = self.calculateAdditionalTopInverseInset()
            effectiveInsets.top = max(
                effectiveInsets.top, self.visibleSize.height - additionalInverseTopInset)
        }

        for i in (0..<self.itemNodes.count).reversed() {
            if let index = itemNodes[i].index {
                if index == self.items.count - 1 {
                    bottomItemFound = true
                }
                break
            }
        }

        if topItemFound && bottomItemFound {
            for itemNode in self.itemNodes {
                completeHeight += itemNode.apparentBounds.height
            }

            if completeHeight <= self.visibleSize.height - self.insets.top - self.insets.bottom {
                return true
            }
        }

        return false
    }

    public var tempTopInset: CGFloat = 0.0 {
        didSet {
            if self.tempTopInset != oldValue {
                self.updateScroller(transition: .immediate)
            }
        }
    }

    private func getAdjustedContentHeight(effectiveInsets: UIEdgeInsets) -> CGFloat {
        if let keepMinimalScrollHeightWithTopInset = self.keepMinimalScrollHeightWithTopInset,
            !keepMinimalScrollHeightWithTopInset.isZero
        {
            return self.visibleSize.height + effectiveInsets.top + effectiveInsets.bottom
        } else {
            return 0.0
        }
    }

    private func snapToBounds(
        snapTopItem: Bool, stackFromBottom: Bool,
        updateSizeAndInsets: HYListViewUpdateSizeAndInsets? = nil,
        scrollToItem: HYListViewScrollToItem? = nil, isExperimentalSnapToScrollToItem: Bool = false,
        insetDeltaOffsetFix: CGFloat
    ) -> (snappedTopInset: CGFloat, offset: CGFloat) {
        if self.itemNodes.count == 0 {
            return (0.0, 0.0)
        }

        var overscroll: CGFloat = 0.0
        if self.scroller.contentOffset.y < 0.0 {
            overscroll = self.scroller.contentOffset.y
        } else if self.scroller.contentOffset.y
            > max(0.0, self.scroller.contentSize.height - self.scroller.bounds.size.height)
        {
            overscroll =
                self.scroller.contentOffset.y
                - max(0.0, (self.scroller.contentSize.height - self.scroller.bounds.size.height))
        }

        var completeHeight: CGFloat = 0.0
        var topItemFound = false
        var bottomItemFound = false
        var topItemEdge: CGFloat = 0.0
        var bottomItemEdge: CGFloat = 0.0

        for i in 0..<self.itemNodes.count {
            if let index = self.itemNodes[i].index {
                if index == 0 {
                    topItemFound = true
                }
                break
            }
        }

        var effectiveInsets = self.insets
        if topItemFound && !self.stackFromBottomInsetItemFactor.isZero {
            let additionalInverseTopInset = self.calculateAdditionalTopInverseInset()
            effectiveInsets.top = max(
                effectiveInsets.top, self.visibleSize.height - additionalInverseTopInset)
        }
        let pinToEdgeTopInset = self.calculatePinToEdgeTopInset()
        if pinToEdgeTopInset > 0.0 {
            effectiveInsets.top = max(effectiveInsets.top, self.insets.top + pinToEdgeTopInset)
        }

        if topItemFound {
            topItemEdge = self.itemNodes[0].apparentFrame.origin.y - self.tempTopInset
        }

        var bottomItemNode: HYListViewItemNode?
        for i in (0..<self.itemNodes.count).reversed() {
            if let index = self.itemNodes[i].index {
                if index == self.items.count - 1 {
                    bottomItemNode = itemNodes[i]
                    bottomItemFound = true
                }
                break
            }
        }

        if bottomItemFound {
            bottomItemEdge = self.itemNodes[self.itemNodes.count - 1].apparentFrame.maxY
        } else {
            bottomItemEdge = self.visibleSize.height
        }

        if topItemFound && bottomItemFound {
            for itemNode in self.itemNodes {
                completeHeight += itemNode.apparentBounds.height
            }
        }

        if minimumScrollDistance > 0, topItemFound, bottomItemFound {
            completeHeight = max(completeHeight, visibleSize.height + minimumScrollDistance)
            bottomItemEdge = max(bottomItemEdge, topItemEdge + completeHeight)
        }

        if let keepMinimalScrollHeightWithTopInset = self.keepMinimalScrollHeightWithTopInset,
            topItemFound
        {
            if !self.stackFromBottom {
                if !keepMinimalScrollHeightWithTopInset.isZero {
                    completeHeight = max(
                        completeHeight,
                        self.getAdjustedContentHeight(effectiveInsets: effectiveInsets))
                }
                //completeHeight = max(completeHeight, self.visibleSize.height + keepMinimalScrollHeightWithTopInset - effectiveInsets.bottom - effectiveInsets.top)
                bottomItemEdge = max(bottomItemEdge, topItemEdge + completeHeight)
            } else {
                effectiveInsets.top = max(
                    effectiveInsets.top, self.visibleSize.height - completeHeight)
                completeHeight = max(completeHeight, self.visibleSize.height)
                bottomItemEdge = max(bottomItemEdge, topItemEdge + completeHeight)
            }
        }

        var transition: HYContainedViewLayoutTransition = .immediate
        if let updateSizeAndInsets = updateSizeAndInsets {
            if !updateSizeAndInsets.duration.isZero && !isExperimentalSnapToScrollToItem {
                switch updateSizeAndInsets.curve {
                case .spring(let duration):
                    transition = .animated(duration: duration, curve: .spring)
                case .standard(let duration):
                    transition = .animated(
                        duration: max(updateSizeAndInsets.duration, duration ?? 0.3),
                        curve: .easeInOut)
                case .custom(let duration, let cp1x, let cp1y, let cp2x, let cp2y):
                    transition = .animated(
                        duration: duration, curve: .custom(cp1x, cp1y, cp2x, cp2y))
                case .customSpring(
                    let duration, let mass, let stiffness, let damping, let initialVelocity):
                    transition = .animated(
                        duration: duration,
                        curve: .customSpring(
                            mass: mass, stiffness: stiffness, damping: damping,
                            initialVelocity: initialVelocity))
                }
            }
        } else if let scrollToItem = scrollToItem {
            if scrollToItem.animated {
                switch scrollToItem.curve {
                case .spring(let duration):
                    transition = .animated(duration: duration, curve: .spring)
                case .standard(let duration):
                    if let duration = duration, duration.isZero {
                        transition = .immediate
                    } else {
                        transition = .animated(duration: duration ?? 0.3, curve: .easeInOut)
                    }
                case .custom(let duration, let cp1x, let cp1y, let cp2x, let cp2y):
                    transition = .animated(
                        duration: duration, curve: .custom(cp1x, cp1y, cp2x, cp2y))
                case .customSpring(
                    let duration, let mass, let stiffness, let damping, let initialVelocity):
                    transition = .animated(
                        duration: duration,
                        curve: .customSpring(
                            mass: mass, stiffness: stiffness, damping: damping,
                            initialVelocity: initialVelocity))
                }
            }
        }

        let visibleItemMaxOffset = scrollToItem?.keepVisibleItemIndex.flatMap { index in
            self.itemNodes.first { $0.index == index }
        }.map { self.visibleSize.height - effectiveInsets.bottom - $0.apparentFrame.maxY }
        var offset: CGFloat = 0.0
        if topItemFound && bottomItemFound {
            let visibleAreaHeight =
                self.visibleSize.height - effectiveInsets.bottom - effectiveInsets.top
            if self.stackFromBottom {
                if visibleAreaHeight > completeHeight {
                    let areaHeight = completeHeight
                    if topItemEdge < self.visibleSize.height - effectiveInsets.bottom - areaHeight
                        - overscroll
                    {
                        offset =
                            self.visibleSize.height - effectiveInsets.bottom - areaHeight
                            - overscroll - topItemEdge
                    } else if bottomItemEdge > self.visibleSize.height - effectiveInsets.bottom
                        - overscroll
                    {
                        offset =
                            self.visibleSize.height - effectiveInsets.bottom - overscroll
                            - bottomItemEdge
                    }
                } else {
                    let areaHeight = min(completeHeight, visibleAreaHeight)
                    if bottomItemEdge < effectiveInsets.top + areaHeight - overscroll {
                        offset = effectiveInsets.top + areaHeight - overscroll - bottomItemEdge
                    } else if topItemEdge > effectiveInsets.top - overscroll {
                        offset = (effectiveInsets.top - overscroll) - topItemEdge
                    }
                }
            } else if !self.isTracking {
                let areaHeight = min(completeHeight, visibleAreaHeight)
                if bottomItemEdge < effectiveInsets.top + areaHeight - overscroll {
                    offset = effectiveInsets.top + areaHeight - overscroll - bottomItemEdge
                    if snapTopItem && topItemEdge < effectiveInsets.top {
                        let newestEdgeOffset = effectiveInsets.top - overscroll - topItemEdge
                        // 若贴到最新端会遮住指定条目，只消除旧消息一侧的空白。
                        if newestEdgeOffset <= (visibleItemMaxOffset ?? .infinity) {
                            offset = newestEdgeOffset
                        }
                    }
                } else if topItemEdge > effectiveInsets.top - overscroll {
                    offset = (effectiveInsets.top - overscroll) - topItemEdge
                }
            }

            if visibleAreaHeight > completeHeight {
                if let itemNode = bottomItemNode, itemNode.wantsTrailingItemSpaceUpdates {
                    itemNode.updateTrailingItemSpace(
                        visibleAreaHeight - completeHeight, transition: transition)
                }
            } else {
                if let itemNode = bottomItemNode, itemNode.wantsTrailingItemSpaceUpdates {
                    itemNode.updateTrailingItemSpace(0.0, transition: transition)
                }
            }
        } else {
            if let itemNode = bottomItemNode, itemNode.wantsTrailingItemSpaceUpdates {
                itemNode.updateTrailingItemSpace(0.0, transition: transition)
            }
            if topItemFound {
                if topItemEdge > effectiveInsets.top - overscroll {
                    offset = (effectiveInsets.top - overscroll) - topItemEdge
                }
            } else if bottomItemFound {
                if bottomItemEdge < self.visibleSize.height - effectiveInsets.bottom - overscroll {
                    offset =
                        self.visibleSize.height - effectiveInsets.bottom - overscroll
                        - bottomItemEdge
                }
            }
        }

        // 预览展开后导航区占位会变化，避免原来可见的条目被新的可见区上沿裁掉。
        if let visibleItemMaxOffset {
            offset = min(offset, visibleItemMaxOffset)
        }
        if abs(offset) > CGFloat.ulpOfOne {
            self.didScrollWithOffset?(-offset, .immediate, nil, self.isTrackingOrDecelerating)
            let anchorTransition =
                scrollToItem?.followsLayoutTransition == true
                ? updateSizeAndInsets?.customAnimationTransition : nil
            for itemNode in self.itemNodes {
                var frame = itemNode.frame
                frame.origin.y += offset
                itemNode.updateFrame(frame, within: self.visibleSize, transition: anchorTransition)
                if let accessoryItemNode = itemNode.accessoryItemNode {
                    itemNode.layoutAccessoryItemNode(
                        accessoryItemNode, leftInset: self.insets.left,
                        rightInset: self.insets.right)
                }
            }
        }

        var snappedTopInset: CGFloat = 0.0
        if !self.stackFromBottomInsetItemFactor.isZero && topItemFound {
            snappedTopInset = max(
                0.0, (effectiveInsets.top - self.insets.top) - (topItemEdge + offset))
        }

        return (snappedTopInset, offset)
    }

    public func visibleContentOffset() -> HYListViewVisibleContentOffset {
        var offset: HYListViewVisibleContentOffset = .unknown
        var topItemIndexAndMinY: (Int, CGFloat) = (-1, 0.0)

        var currentMinY: CGFloat?
        for itemNode in self.itemNodes {
            if let index = itemNode.index {
                let updatedMinY: CGFloat
                if let currentMinY = currentMinY {
                    if itemNode.apparentFrame.minY < currentMinY {
                        updatedMinY = itemNode.apparentFrame.minY
                    } else {
                        updatedMinY = currentMinY
                    }
                } else {
                    updatedMinY = itemNode.apparentFrame.minY
                }
                topItemIndexAndMinY = (index, updatedMinY)
                break
            } else if currentMinY == nil {
                currentMinY = itemNode.apparentFrame.minY
            }
        }
        if topItemIndexAndMinY.0 == 0 {
            let offsetValue: CGFloat = -(topItemIndexAndMinY.1 - self.insets.top)
            offset = .known(offsetValue)
        } else if topItemIndexAndMinY.0 == -1 {
            offset = .none
        }
        return offset
    }

    public func visibleBottomContentOffset() -> HYListViewVisibleContentOffset {
        var offset: HYListViewVisibleContentOffset = .unknown
        var bottomItemIndexAndFrame: (Int, CGRect) = (-1, CGRect())
        for itemNode in self.itemNodes.reversed() {
            if let index = itemNode.index {
                bottomItemIndexAndFrame = (index, itemNode.apparentFrame)
                break
            }
        }
        if bottomItemIndexAndFrame.0 == self.items.count - 1 {
            offset = .known(
                bottomItemIndexAndFrame.1.maxY - (self.visibleSize.height - self.insets.bottom))
        } else if bottomItemIndexAndFrame.0 == -1 {
            offset = .none
        }
        return offset
    }

    private func updateVisibleContentOffset(transition: HYContainedViewLayoutTransition) {
        self.visibleContentOffsetChanged(self.visibleContentOffset(), transition)
        self.visibleBottomContentOffsetChanged(self.visibleBottomContentOffset())
    }

    public func stopScrolling() {
        let wasIgnoringScrollingEvents = self.ignoreScrollingEvents
        self.ignoreScrollingEvents = true
        self.scroller.setContentOffset(self.scroller.contentOffset, animated: false)
        self.ignoreScrollingEvents = wasIgnoringScrollingEvents
    }

    public func cancelTracking() {
        self.scroller.panGestureRecognizer.isEnabled = false
        self.scroller.panGestureRecognizer.isEnabled = true
    }

    private func updateTopItemOverscrollBackground(transition: HYContainedViewLayoutTransition) {
        if let value = self.keepTopItemOverscrollBackground {
            var applyTransition = transition

            let topItemOverscrollBackground: HYListViewOverscrollBackgroundNode
            if let current = self.topItemOverscrollBackground {
                topItemOverscrollBackground = current
            } else {
                applyTransition = .immediate
                topItemOverscrollBackground = HYListViewOverscrollBackgroundNode(color: value.color)
                topItemOverscrollBackground.isLayerBacked = true
                self.topItemOverscrollBackground = topItemOverscrollBackground
                if let extractedBackgroundsContainerNode = self.extractedBackgroundsContainerNode {
                    self.insertSubnode(
                        topItemOverscrollBackground, aboveSubnode: extractedBackgroundsContainerNode
                    )
                } else {
                    self.insertSubnode(topItemOverscrollBackground, at: 0)
                }
            }
            var topItemFound = false
            var topItemNodeIndex: Int?
            if !self.itemNodes.isEmpty {
                topItemNodeIndex = self.itemNodes[0].index
            }
            if topItemNodeIndex == 0 {
                topItemFound = true
            }

            var backgroundFrame: CGRect

            if topItemFound {
                let realTopItemEdge = itemNodes.first!.apparentFrame.origin.y
                let realTopItemEdgeOffset = max(0.0, realTopItemEdge)
                backgroundFrame = CGRect(
                    origin: CGPoint(x: 0.0, y: 0.0),
                    size: CGSize(width: self.visibleSize.width, height: realTopItemEdgeOffset))
                if value.direction {
                    backgroundFrame.origin.y = 0.0
                    backgroundFrame.size.height = realTopItemEdgeOffset
                } else {
                    backgroundFrame.origin.y = min(self.insets.top, realTopItemEdgeOffset)
                    backgroundFrame.size.height =
                        max(0.0, self.visibleSize.height - backgroundFrame.origin.y) + 400.0
                }
            } else {
                backgroundFrame = CGRect(
                    origin: CGPoint(x: 0.0, y: 0.0),
                    size: CGSize(width: self.visibleSize.width, height: 0.0))
                if value.direction {
                    backgroundFrame.origin.y = 0.0
                } else {
                    backgroundFrame.origin.y = 0.0
                    backgroundFrame.size.height = self.visibleSize.height
                }
            }

            let previousFrame = topItemOverscrollBackground.frame
            if !previousFrame.equalTo(backgroundFrame) {
                topItemOverscrollBackground.frame = backgroundFrame

                let positionDelta = CGPoint(
                    x: backgroundFrame.minX - previousFrame.minX,
                    y: backgroundFrame.minY - previousFrame.minY)

                applyTransition.animateOffsetAdditive(
                    node: topItemOverscrollBackground, offset: positionDelta.y)
            }

            topItemOverscrollBackground.updateLayout(
                size: backgroundFrame.size, transition: applyTransition)
        } else if let topItemOverscrollBackground = self.topItemOverscrollBackground {
            self.topItemOverscrollBackground = nil
            topItemOverscrollBackground.removeFromSupernode()
        }
    }

    private func updateFloatingHeaderNode(transition: HYContainedViewLayoutTransition) {
        guard let updateFloatingHeaderOffset = self.updateFloatingHeaderOffset else {
            return
        }

        var topItemFound = false
        var topItemNodeIndex: Int?
        if !self.itemNodes.isEmpty {
            topItemNodeIndex = self.itemNodes[0].index
        }
        if topItemNodeIndex == 0 {
            topItemFound = true
        }

        if !topItemFound, self.stackFromBottom && !self.autoScrollWhenReordering,
            let itemNode = self.itemNodes.first, itemNode.apparentFrame.minY > 0.0
        {
            topItemFound = true
        }

        var topOffset: CGFloat

        if topItemFound {
            let realTopItemEdge = self.itemNodes.first!.apparentFrame.origin.y
            let realTopItemEdgeOffset = max(0.0, realTopItemEdge)

            topOffset = realTopItemEdgeOffset
        } else {
            if !self.itemNodes.isEmpty {
                if self.stackFromBottom {
                    topOffset = 0.0
                } else {
                    topOffset = 0.0
                }
            } else {
                if self.stackFromBottom {
                    topOffset = self.visibleSize.height
                } else {
                    topOffset = self.insets.top
                }
            }
        }

        updateFloatingHeaderOffset(topOffset, transition)
    }

    private func updateBottomItemOverscrollBackground() {
        if let color = self.keepBottomItemOverscrollBackground {
            var bottomItemFound = false
            var lastItemNodeIndex: Int?
            if !itemNodes.isEmpty {
                lastItemNodeIndex = self.itemNodes[itemNodes.count - 1].index
            }
            if lastItemNodeIndex == self.items.count - 1 {
                bottomItemFound = true
            }

            let bottomItemOverscrollBackground: ASDisplayNode
            if let currentBottomItemOverscrollBackground = self.bottomItemOverscrollBackground {
                bottomItemOverscrollBackground = currentBottomItemOverscrollBackground
            } else {
                bottomItemOverscrollBackground = ASDisplayNode()
                bottomItemOverscrollBackground.backgroundColor = color
                bottomItemOverscrollBackground.isLayerBacked = true
                if let extractedBackgroundsContainerNode = self.extractedBackgroundsContainerNode {
                    self.insertSubnode(
                        bottomItemOverscrollBackground,
                        aboveSubnode: extractedBackgroundsContainerNode)
                } else {
                    self.insertSubnode(bottomItemOverscrollBackground, at: 0)
                }
                self.bottomItemOverscrollBackground = bottomItemOverscrollBackground
            }

            if bottomItemFound {
                let realBottomItemEdge = itemNodes.last!.apparentFrame.origin.y
                let realBottomItemEdgeOffset = max(
                    0.0, self.visibleSize.height - realBottomItemEdge)
                let backgroundFrame = CGRect(
                    origin: CGPoint(x: 0.0, y: self.visibleSize.height - realBottomItemEdgeOffset),
                    size: CGSize(width: self.visibleSize.width, height: self.visibleSize.height))
                if !backgroundFrame.equalTo(bottomItemOverscrollBackground.frame) {
                    bottomItemOverscrollBackground.frame = backgroundFrame
                }
            } else {
                let backgroundFrame = CGRect(
                    origin: CGPoint(x: 0.0, y: self.visibleSize.height),
                    size: CGSize(width: self.visibleSize.width, height: self.visibleSize.height))
                if !backgroundFrame.equalTo(bottomItemOverscrollBackground.frame) {
                    bottomItemOverscrollBackground.frame = backgroundFrame
                }
            }
        } else if let bottomItemOverscrollBackground = self.bottomItemOverscrollBackground {
            self.bottomItemOverscrollBackground = nil
            bottomItemOverscrollBackground.removeFromSupernode()
        }
    }

    private func updateOverlayHighlight(transition: HYContainedViewLayoutTransition) {
        var lowestOverlayNode: HYListViewItemNode?

        for itemNode in self.itemNodes {
            if itemNode.isHighlightedInOverlay {
                lowestOverlayNode = itemNode
                itemNode.view.superview?.bringSubviewToFront(itemNode.view)
                if let verticalScrollIndicator = self.verticalScrollIndicator {
                    verticalScrollIndicator.view.superview?.bringSubviewToFront(
                        verticalScrollIndicator.view)
                }
            }
        }

        if let lowestOverlayNode = lowestOverlayNode {
            let itemHighlightOverlayBackground: ASDisplayNode
            if let current = self.itemHighlightOverlayBackground {
                itemHighlightOverlayBackground = current
            } else {
                itemHighlightOverlayBackground = ASDisplayNode()
                itemHighlightOverlayBackground.frame = CGRect(
                    origin: CGPoint(x: 0.0, y: -self.visibleSize.height),
                    size: CGSize(
                        width: self.visibleSize.width, height: self.visibleSize.height * 3.0))
                itemHighlightOverlayBackground.backgroundColor = UIColor(white: 0.0, alpha: 0.5)
                self.itemHighlightOverlayBackground = itemHighlightOverlayBackground
                self.insertSubnode(itemHighlightOverlayBackground, belowSubnode: lowestOverlayNode)
                itemHighlightOverlayBackground.alpha = 0.0
                transition.updateAlpha(node: itemHighlightOverlayBackground, alpha: 1.0)
            }
        } else if let itemHighlightOverlayBackground = self.itemHighlightOverlayBackground {
            self.itemHighlightOverlayBackground = nil
            transition.updateAlpha(
                node: itemHighlightOverlayBackground, alpha: 0.0,
                completion: { [weak itemHighlightOverlayBackground] _ in
                    itemHighlightOverlayBackground?.removeFromSupernode()
                })
            if let verticalScrollIndicator = self.verticalScrollIndicator {
                verticalScrollIndicator.view.superview?.bringSubviewToFront(
                    verticalScrollIndicator.view)
            }
        }
    }

    private func updateScroller(transition: HYContainedViewLayoutTransition) {
        self.updateOverlayHighlight(transition: transition)

        var topItemFound: Bool = false
        var bottomItemFound: Bool = false
        var topItemEdge: CGFloat = 0.0
        var bottomItemEdge: CGFloat = 0.0
        var completeHeight: CGFloat = 0.0

        if !self.itemNodes.isEmpty {
            for i in 0..<self.itemNodes.count {
                if let index = self.itemNodes[i].index {
                    if index == 0 {
                        topItemFound = true
                        topItemEdge = self.itemNodes[0].apparentFrame.origin.y
                        break
                    }
                }
            }

            var effectiveInsets = self.insets
            if topItemFound && !self.stackFromBottomInsetItemFactor.isZero {
                let additionalInverseTopInset = self.calculateAdditionalTopInverseInset()
                effectiveInsets.top = max(
                    effectiveInsets.top, self.visibleSize.height - additionalInverseTopInset)
            }
            let pinToEdgeTopInset = self.calculatePinToEdgeTopInset()
            if pinToEdgeTopInset > 0.0 {
                effectiveInsets.top = max(effectiveInsets.top, self.insets.top + pinToEdgeTopInset)
            }

            completeHeight = effectiveInsets.top + effectiveInsets.bottom

            if let index = self.itemNodes[self.itemNodes.count - 1].index,
                index == self.items.count - 1
            {
                bottomItemFound = true
                bottomItemEdge = self.itemNodes[self.itemNodes.count - 1].apparentFrame.maxY
            }

            topItemEdge -= effectiveInsets.top
            bottomItemEdge += effectiveInsets.bottom

            if topItemFound && bottomItemFound {
                for itemNode in self.itemNodes {
                    completeHeight += itemNode.apparentBounds.height
                }

                if minimumScrollDistance > 0 {
                    completeHeight = max(completeHeight, visibleSize.height + minimumScrollDistance)
                }

                if let keepMinimalScrollHeightWithTopInset = self
                    .keepMinimalScrollHeightWithTopInset
                {
                    if !self.stackFromBottom {
                        if !keepMinimalScrollHeightWithTopInset.isZero {
                            completeHeight = max(
                                completeHeight,
                                self.getAdjustedContentHeight(effectiveInsets: effectiveInsets))
                        }
                        //completeHeight = max(completeHeight, self.visibleSize.height + keepMinimalScrollHeightWithTopInset)
                        bottomItemEdge = max(bottomItemEdge, topItemEdge + completeHeight)
                    }
                }

                if self.stackFromBottom {
                    let previousCompleteHeight = completeHeight
                    let updatedCompleteHeight = max(completeHeight, self.visibleSize.height)
                    let deltaCompleteHeight = updatedCompleteHeight - completeHeight
                    topItemEdge -= deltaCompleteHeight
                    bottomItemEdge -= deltaCompleteHeight
                    completeHeight = updatedCompleteHeight

                    if self.keepMinimalScrollHeightWithTopInset != nil {
                        completeHeight += effectiveInsets.top + previousCompleteHeight
                    }
                }
            }
        }

        self.updateTopItemOverscrollBackground(transition: transition)
        self.updateBottomItemOverscrollBackground()
        self.updateFloatingHeaderNode(transition: transition)

        let wasIgnoringScrollingEvents = self.ignoreScrollingEvents
        self.ignoreScrollingEvents = true
        if topItemFound && bottomItemFound {
            self.scroller.contentSize = CGSize(
                width: self.visibleSize.width, height: completeHeight)
            self.lastContentOffset = CGPoint(x: 0.0, y: -topItemEdge + self.tempTopInset)
            self.scroller.contentOffset = self.lastContentOffset
        } else if topItemFound {
            self.scroller.contentSize = CGSize(
                width: self.visibleSize.width, height: infiniteScrollSize * 2.0)
            self.lastContentOffset = CGPoint(x: 0.0, y: -topItemEdge + self.tempTopInset)
            if self.scroller.contentOffset != self.lastContentOffset {
                self.scroller.contentOffset = self.lastContentOffset
            }
            self.lastContentOffset = self.scroller.contentOffset
        } else if bottomItemFound {
            self.scroller.contentSize = CGSize(
                width: self.visibleSize.width, height: infiniteScrollSize * 2.0)
            self.lastContentOffset = CGPoint(x: 0.0, y: infiniteScrollSize * 2.0 - bottomItemEdge)
            self.scroller.contentOffset = self.lastContentOffset
        } else if self.itemNodes.isEmpty {
            self.scroller.contentSize = self.visibleSize
            if self.lastContentOffset.y == infiniteScrollSize
                && self.scroller.contentOffset.y.isZero
            {
                self.scroller.contentOffset = .zero
                self.lastContentOffset = .zero
            }
        } else {
            self.scroller.contentSize = CGSize(
                width: self.visibleSize.width, height: infiniteScrollSize * 2.0)
            if abs(self.scroller.contentOffset.y - infiniteScrollSize) > infiniteScrollSize / 2.0 {
                self.lastContentOffset = CGPoint(x: 0.0, y: infiniteScrollSize)
                self.scroller.contentOffset = self.lastContentOffset
            } else {
                self.lastContentOffset = self.scroller.contentOffset
            }
        }
        self.ignoreScrollingEvents = wasIgnoringScrollingEvents
    }

    private func async(_ f: @escaping () -> Void) {
        if self.useMainQueueTransactions {
            if Thread.isMainThread {
                f()
            } else {
                DispatchQueue.main.async(execute: f)
            }
        } else {
            DispatchQueue.global(qos: .userInteractive).async(execute: f)
        }
    }

    /// The descriptors published by the items adjacent to `index`.
    ///
    /// Same index bases as the inline `index == 0 ? nil : self.items[index - 1]` expressions this
    /// replaces, so the values are identical.
    func neighbors(at index: Int) -> HYListViewItemNeighbors {
        return HYListViewItemNeighbors(
            previous: index == 0 ? nil : self.items[index - 1].neighborDescriptor,
            next: index == self.items.count - 1 ? nil : self.items[index + 1].neighborDescriptor
        )
    }

    private func nodeForItem(
        synchronous: Bool, synchronousLoads: Bool, item: HYListViewItem,
        previousNode: QueueLocalObject<HYListViewItemNode>?, index: Int,
        neighbors: HYListViewItemNeighbors, params: HYListViewItemLayoutParams,
        updateAnimationIsAnimated: Bool, updateAnimationIsCrossfade: Bool,
        customAnimationTransition: HYControlledTransition?,
        completion:
            @escaping (
                QueueLocalObject<HYListViewItemNode>, HYListViewItemNodeLayout,
                @escaping () -> (Signal<Void, NoError>?, (HYListViewItemApply) -> Void)
            ) -> Void
    ) {
        if let previousNode = previousNode {
            var controlledTransition: HYControlledTransition?
            let updateAnimation: HYListViewItemUpdateAnimation
            if let customAnimationTransition {
                controlledTransition = customAnimationTransition
                var duration: Double = insertionAnimationDuration
                switch customAnimationTransition.legacyAnimator.transition {
                case .immediate:
                    duration = 0.0
                case .animated(let durationValue, _):
                    duration = durationValue
                }
                updateAnimation = .system(
                    duration: duration * animationDurationFactorImpl(),
                    transition: customAnimationTransition)
            } else {
                if updateAnimationIsCrossfade {
                    updateAnimation = .crossfade
                } else if updateAnimationIsAnimated {
                    let transition = HYControlledTransition(
                        duration: insertionAnimationDuration * animationDurationFactorImpl(),
                        curve: .spring, interactive: true)
                    controlledTransition = transition
                    updateAnimation = .system(
                        duration: insertionAnimationDuration * animationDurationFactorImpl(),
                        transition: transition)
                } else {
                    updateAnimation = .none
                }
            }

            if let controlledTransition = controlledTransition {
                previousNode.syncWith({ $0 }).addPendingControlledTransition(
                    transition: controlledTransition)
            }

            item.updateNode(
                async: { f in
                    if synchronous {
                        f()
                    } else {
                        self.async(f)
                    }
                },
                node: {
                    assert(Queue.mainQueue().isCurrent())
                    return previousNode.syncWith({ $0 })
                }, params: params, neighbors: neighbors, animation: updateAnimation,
                completion: { (layout, apply) in
                    if Thread.isMainThread {
                        if synchronous {
                            completion(
                                previousNode, layout,
                                {
                                    return (
                                        nil,
                                        { info in
                                            assert(Queue.mainQueue().isCurrent())
                                            previousNode.with({
                                                $0.index = index
                                                $0.appliedNeighbors = neighbors
                                            })
                                            apply(info)
                                        }
                                    )
                                })
                        } else {
                            self.async {
                                completion(
                                    previousNode, layout,
                                    {
                                        return (
                                            nil,
                                            { info in
                                                assert(Queue.mainQueue().isCurrent())
                                                previousNode.with({
                                                    $0.index = index
                                                    $0.appliedNeighbors = neighbors
                                                })
                                                apply(info)
                                            }
                                        )
                                    })
                            }
                        }
                    } else {
                        completion(
                            previousNode, layout,
                            {
                                return (
                                    nil,
                                    { info in
                                        assert(Queue.mainQueue().isCurrent())
                                        previousNode.with({
                                            $0.index = index
                                            $0.appliedNeighbors = neighbors
                                        })
                                        apply(info)
                                    }
                                )
                            })
                    }
                })
        } else {
            item.nodeConfiguredForParams(
                async: { f in
                    if synchronous {
                        f()
                    } else {
                        self.async(f)
                    }
                }, params: params, synchronousLoads: synchronousLoads, neighbors: neighbors,
                completion: { itemNode, apply in
                    itemNode.index = index
                    itemNode.appliedNeighbors = neighbors
                    completion(
                        QueueLocalObject(queue: Queue.mainQueue(), generate: { return itemNode }),
                        HYListViewItemNodeLayout(
                            contentSize: itemNode.contentSize, insets: itemNode.insets), apply)
                })
        }
    }

    private func currentState() -> HYListViewState {
        var nodes: [HYListViewStateNode] = []
        nodes.reserveCapacity(self.itemNodes.count)
        for node in self.itemNodes {
            if let index = node.index {
                nodes.append(
                    .node(
                        index: index, frame: node.apparentFrame,
                        referenceNode: QueueLocalObject(
                            queue: Queue.mainQueue(),
                            generate: {
                                return node
                            }), newNode: nil))
            } else {
                nodes.append(.placeholder(frame: node.apparentFrame))
            }
        }
        return HYListViewState(
            insets: self.insets, itemOffsetInsets: self.itemOffsetInsets ?? self.insets,
            visibleSize: self.visibleSize, invisibleInset: self.invisibleInset, nodes: nodes,
            scrollPosition: nil, stationaryOffset: nil, stackFromBottom: self.stackFromBottom)
    }

    public func addAfterTransactionsCompleted(_ f: @escaping () -> Void) {
        self.transactionQueue.addTransaction({ transactionCompletion in
            f()
            transactionCompletion()
        })
    }

    /// 按先删除、再插入、最后更新的顺序提交数据和视口变化。
    /// 删除使用原索引，插入和更新使用目标索引。完成时返回实际加载及可见的行范围。
    public func transaction(
        deleteIndices: [HYListViewDeleteItem], insertIndicesAndItems: [HYListViewInsertItem],
        updateIndicesAndItems: [HYListViewUpdateItem], options: HYListViewDeleteAndInsertOptions,
        scrollToItem: HYListViewScrollToItem? = nil, additionalScrollDistance: CGFloat = 0.0,
        updateSizeAndInsets: HYListViewUpdateSizeAndInsets? = nil,
        stationaryItemRange: (Int, Int)? = nil,
        customAnimationTransition: HYControlledTransition? = nil, updateOpaqueState: Any?,
        completion: @escaping (HYListViewDisplayedItemRange) -> Void = { _ in }
    ) {
        if deleteIndices.isEmpty && insertIndicesAndItems.isEmpty && updateIndicesAndItems.isEmpty
            && scrollToItem == nil && updateSizeAndInsets == nil && additionalScrollDistance.isZero
        {
            if let updateOpaqueState = updateOpaqueState {
                self.opaqueTransactionState = updateOpaqueState
            }
            completion(self.immediateDisplayedItemRange())
            return
        }

        self.transactionQueue.addTransaction({ [weak self] transactionCompletion in
            if let strongSelf = self {
                strongSelf.transactionOffset = 0.0
                strongSelf.deleteAndInsertItemsTransaction(
                    deleteIndices: deleteIndices, insertIndicesAndItems: insertIndicesAndItems,
                    updateIndicesAndItems: updateIndicesAndItems, options: options,
                    scrollToItem: scrollToItem, additionalScrollDistance: additionalScrollDistance,
                    updateSizeAndInsets: updateSizeAndInsets,
                    stationaryItemRange: stationaryItemRange, updateOpaqueState: updateOpaqueState,
                    customAnimationTransition: customAnimationTransition
                        ?? updateSizeAndInsets?.customAnimationTransition,
                    completion: { [weak strongSelf] in
                        completion(
                            strongSelf?.immediateDisplayedItemRange()
                                ?? HYListViewDisplayedItemRange(loadedRange: nil, visibleRange: nil)
                        )

                        transactionCompletion()
                    })
            }
        })
    }

    /// 外层页面承接窗口动画，列表外框在新尺寸生效时与内部节点一起提交。
    private func synchronizeFrameWithLayout(size: CGSize) {
        guard synchronizesFrameWithLayout else { return }
        let targetFrame = CGRect(origin: .zero, size: size)
        guard frame != targetFrame else { return }
        UIView.performWithoutAnimation { self.frame = targetFrame }
    }

    /// 两组索引均需升序且组内唯一。单行操作原地完成，批量筛选则一次合并以避免反复搬移数组。
    private func applyMembershipChanges(
        deletions: [HYListViewDeleteItem], insertions: [HYListViewInsertItem]
    ) {
        if deletions.count <= 1 && insertions.count <= 1 {
            if let deletion = deletions.first { items.remove(at: deletion.index) }
            if let insertion = insertions.first {
                items.insert(insertion.item, at: insertion.index)
            }
            return
        }

        var remainingDeletes = deletions[...]
        var remainingInserts = insertions[...]
        var result: [HYListViewItem] = []
        result.reserveCapacity(items.count - deletions.count + insertions.count)
        for (index, item) in items.enumerated() {
            if remainingDeletes.first?.index == index {
                remainingDeletes.removeFirst()
                continue
            }
            while let insertion = remainingInserts.first, insertion.index == result.count {
                result.append(insertion.item)
                remainingInserts.removeFirst()
            }
            result.append(item)
        }
        precondition(remainingDeletes.isEmpty, "删除索引必须属于原始快照且不重复")
        for insertion in remainingInserts {
            precondition(insertion.index == result.count, "插入索引必须属于目标快照且不重复")
            result.append(insertion.item)
        }
        items = result
    }

    private func deleteAndInsertItemsTransaction(
        deleteIndices: [HYListViewDeleteItem], insertIndicesAndItems: [HYListViewInsertItem],
        updateIndicesAndItems: [HYListViewUpdateItem], options: HYListViewDeleteAndInsertOptions,
        scrollToItem: HYListViewScrollToItem?, additionalScrollDistance: CGFloat,
        updateSizeAndInsets: HYListViewUpdateSizeAndInsets?, stationaryItemRange: (Int, Int)?,
        updateOpaqueState: Any?, customAnimationTransition: HYControlledTransition?,
        completion: @escaping () -> Void
    ) {
        if deleteIndices.isEmpty && insertIndicesAndItems.isEmpty && updateIndicesAndItems.isEmpty
            && scrollToItem == nil
        {
            if let updateSizeAndInsets = updateSizeAndInsets,
                self.items.count == 0
                    || (updateSizeAndInsets.size == self.visibleSize
                        && updateSizeAndInsets.insets == self.insets
                        && !options.contains(.forceUpdate))
            {
                self.synchronizeFrameWithLayout(size: updateSizeAndInsets.size)
                self.visibleSize = updateSizeAndInsets.size
                self.insets = updateSizeAndInsets.insets
                self.headerInsets = updateSizeAndInsets.headerInsets ?? self.insets
                self.scrollIndicatorInsets =
                    updateSizeAndInsets.scrollIndicatorInsets ?? self.insets
                self.itemOffsetInsets = updateSizeAndInsets.itemOffsetInsets
                self.ensureTopInsetForOverlayHighlightedItems =
                    updateSizeAndInsets.ensureTopInsetForOverlayHighlightedItems

                let wasIgnoringScrollingEvents = self.ignoreScrollingEvents
                self.ignoreScrollingEvents = true
                self.scroller.frame = CGRect(origin: CGPoint(), size: updateSizeAndInsets.size)
                self.ignoreScrollingEvents = wasIgnoringScrollingEvents

                self.updateScroller(transition: .immediate)

                if let updateOpaqueState = updateOpaqueState {
                    self.opaqueTransactionState = updateOpaqueState
                }

                if updateSizeAndInsets.waitsForVisibleItemDrawing {
                    self.ensureVisibleItemDrawing()
                }
                completion()
                updateSizeAndInsets.onAnimationCompleted?()
                return
            }
        }

        if !deleteIndices.isEmpty || !insertIndicesAndItems.isEmpty
            || !updateIndicesAndItems.isEmpty
        {
            self.scrolledToItem = nil
        }

        let startTime = CACurrentMediaTime()
        var state = self.currentState()

        // 在事务实际开始时读取宽度和视口，避免使用排队期间已变化的消息索引。
        let resizesHistoryWidth =
            self.synchronizesFrameWithLayout && self.visibleSize.width > 0
            && (updateSizeAndInsets.map { $0.size.width != self.visibleSize.width } ?? false)
        let resizeAnchorRange =
            resizesHistoryWidth && deleteIndices.isEmpty && insertIndicesAndItems.isEmpty
                && scrollToItem == nil
            ? self.immediateDisplayedItemRange().visibleRange.map { ($0.firstIndex, $0.lastIndex) }
            : nil

        let widthUpdated: Bool
        if let updateSizeAndInsets = updateSizeAndInsets {
            widthUpdated =
                abs(state.visibleSize.width - updateSizeAndInsets.size.width) > CGFloat.ulpOfOne
                || abs(state.insets.left - updateSizeAndInsets.insets.left) > CGFloat.ulpOfOne
                || abs(state.insets.right - updateSizeAndInsets.insets.right) > CGFloat.ulpOfOne
                || options.contains(.forceUpdate)

            state.visibleSize = updateSizeAndInsets.size
            state.insets = updateSizeAndInsets.insets
        } else {
            widthUpdated = false
        }

        let sortedDeleteIndices = deleteIndices.sorted(by: { $0.index < $1.index })
        let sortedIndicesAndItems = insertIndicesAndItems.sorted { $0.index < $1.index }
        applyMembershipChanges(deletions: sortedDeleteIndices, insertions: sortedIndicesAndItems)

        // 只索引当前已加载的节点。屏外行保留最新模型，进入加载范围时再创建视图。
        var previousNodes: [Int: QueueLocalObject<HYListViewItemNode>] = [:]
        if !updateIndicesAndItems.isEmpty
            || sortedIndicesAndItems.contains(where: { $0.previousIndex != nil })
        {
            var loaded: [Int: HYListViewItemNode] = [:]
            for node in itemNodes {
                if let index = node.index { loaded[index] = node }
            }
            for insertion in sortedIndicesAndItems {
                if let oldIndex = insertion.previousIndex, let node = loaded[oldIndex] {
                    previousNodes[insertion.index] = QueueLocalObject(
                        queue: Queue.mainQueue(), generate: { node })
                }
            }
            for update in updateIndicesAndItems {
                items[update.index] = update.item
                if let node = loaded[update.previousIndex] {
                    previousNodes[update.index] = QueueLocalObject(
                        queue: Queue.mainQueue(), generate: { node })
                }
            }
        }

        if let scrollToItem = scrollToItem {
            state.scrollPosition = (scrollToItem.index, scrollToItem.position)
            state.followsLayoutTransition = scrollToItem.followsLayoutTransition
        }
        let itemsCount = self.items.count
        state.fixScrollPosition(itemsCount)

        let actions = {
            var previousFrames: [Int: CGRect] = [:]
            for i in 0..<state.nodes.count {
                if let index = state.nodes[i].index {
                    previousFrames[index] = state.nodes[i].frame
                }
            }

            var operations: [HYListViewStateOperation] = []

            var insertDirectionHints: [Int: HYListViewItemOperationDirectionHint] = [:]

            var deletionsByIndex: [Int: HYListViewDeleteItem] = [:]
            for deleteItem in deleteIndices {
                deletionsByIndex[deleteItem.index] = deleteItem
            }

            var insertedIndexSet = Set<Int>()
            for insertedItem in sortedIndicesAndItems {
                insertedIndexSet.insert(insertedItem.index)
                if let directionHint = insertedItem.directionHint {
                    insertDirectionHints[insertedItem.index] = directionHint
                }
            }

            let animated = options.contains(.animateInsertion)

            var remapDeletion: [Int: Int] = [:]

            var i = 0
            while i < state.nodes.count {
                if let index = state.nodes[i].index {
                    var indexOffset = 0
                    for deleteIndex in sortedDeleteIndices {
                        if deleteIndex.index < index {
                            indexOffset += 1
                        } else {
                            break
                        }
                    }

                    if let deletion = deletionsByIndex[index] {
                        previousFrames.removeValue(forKey: index)
                        state.removeNodeAtIndex(
                            i, direction: deletion.directionHint,
                            removal: animated ? deletion.removal : .immediate,
                            operations: &operations)
                    } else {
                        let updatedIndex = index - indexOffset
                        if index != updatedIndex {
                            remapDeletion[index] = updatedIndex
                        }
                        if let previousFrame = previousFrames[index] {
                            previousFrames.removeValue(forKey: index)
                            previousFrames[updatedIndex] = previousFrame
                        }
                        switch state.nodes[i] {
                        case .node(_, let frame, let referenceNode, let newNode):
                            state.nodes[i] = .node(
                                index: updatedIndex, frame: frame, referenceNode: referenceNode,
                                newNode: newNode)
                        case .placeholder:
                            break
                        }
                        i += 1
                    }
                } else {
                    i += 1
                }
            }

            if !remapDeletion.isEmpty {
                operations.append(.remap(remapDeletion))
            }

            var remapInsertion: [Int: Int] = [:]

            // 插入后索引只会增大，从后向前搬移，避免覆盖后续行的原始位置。
            for i in state.nodes.indices.reversed() {
                if let index = state.nodes[i].index {
                    var indexOffset = 0
                    for insertedItem in sortedIndicesAndItems {
                        guard insertedItem.index <= index + indexOffset else { break }
                        indexOffset += 1
                    }
                    if indexOffset != 0 {
                        let updatedIndex = index + indexOffset
                        remapInsertion[index] = updatedIndex

                        if let previousFrame = previousFrames[index] {
                            previousFrames.removeValue(forKey: index)
                            previousFrames[updatedIndex] = previousFrame
                        }

                        switch state.nodes[i] {
                        case .node(_, let frame, let referenceNode, let newNode):
                            state.nodes[i] = .node(
                                index: updatedIndex, frame: frame, referenceNode: referenceNode,
                                newNode: newNode)
                        case .placeholder:
                            break
                        }
                    }
                }
            }

            if !remapInsertion.isEmpty {
                if self.debugInfo {
                    hyListTrace("remapInsertion \(remapInsertion)")
                }
                operations.append(.remap(remapInsertion))

            }

            if let (index, boundary) = stationaryItemRange ?? resizeAnchorRange {
                state.setupStationaryOffset(index, boundary: boundary, frames: previousFrames)
            }

            if scrollToItem != nil {
                state.fixScrollPosition(itemsCount)
            }

            if self.debugInfo {
                hyListTrace(
                    "deleteAndInsertItemsTransaction prepare \((CACurrentMediaTime() - startTime) * 1000.0) ms"
                )
            }

            self.fillMissingNodes(
                synchronous: options.contains(.synchronous),
                synchronousLoads: options.contains(.preferSynchronousResourceLoading),
                animated: animated,
                customAnimationTransition: updateSizeAndInsets?.customAnimationTransition,
                inputAnimatedInsertIndices: animated ? insertedIndexSet : Set<Int>(),
                insertDirectionHints: insertDirectionHints, inputState: state,
                inputPreviousNodes: previousNodes, inputOperations: operations,
                inputCompletion: { updatedState, operations in

                    if self.debugInfo {
                        hyListTrace(
                            "fillMissingNodes completion \((CACurrentMediaTime() - startTime) * 1000.0) ms"
                        )
                    }

                    // Relayout a node exactly when the descriptors published by its neighbors
                    // changed. This subsumes the former insert/delete adjacency sweep (an inserted or
                    // deleted item always changes its neighbors' pair, unless the replacement
                    // publishes an equal descriptor, in which case no relayout is needed) and
                    // additionally covers neighbors of *updated* items, which the old policy never
                    // relaid out.
                    //
                    // Runs after index remapping, against final indices, so there is nothing to remap.
                    var updateIndices = Set<Int>()
                    for case .node(let index, _, let referenceNode, _) in updatedState.nodes {
                        guard let node = referenceNode?.syncWith({ $0 }) else {
                            continue
                        }
                        if node.appliedNeighbors != self.neighbors(at: index) {
                            updateIndices.insert(index)
                        }
                    }
                    if widthUpdated {
                        for case .node(let index, _, _, _) in updatedState.nodes {
                            updateIndices.insert(index)
                        }
                    }

                    let explicitUpdateIndices = Set(updateIndicesAndItems.map({ $0.index }))

                    updateIndices.subtract(explicitUpdateIndices)

                    self.updateNodes(
                        synchronous: options.contains(.synchronous),
                        synchronousLoads: options.contains(.preferSynchronousResourceLoading),
                        crossfade: options.contains(.animateCrossfade),
                        customAnimationTransition: customAnimationTransition, animated: animated,
                        updateIndicesAndItems: updateIndicesAndItems[...], inputState: updatedState,
                        previousNodes: previousNodes, inputOperations: operations,
                        completion: { updatedState, operations in
                            // 行高和可见范围确定后，再裁剪屏外节点并提交本次布局。
                            let finishUpdates = {
                                [self]
                                (state: HYListViewState, operations: [HYListViewStateOperation]) in
                                var updatedState = state
                                var updatedOperations = operations
                                updatedState.removeInvisibleNodes(&updatedOperations)

                                if self.debugInfo {
                                    hyListTrace(
                                        "updateAdjacent completion \((CACurrentMediaTime() - startTime) * 1000.0) ms"
                                    )
                                }

                                let stationaryItemIndex = updatedState.stationaryOffset?.0

                                let next = {
                                    var updatedOperations = updatedOperations

                                    var readySignals: [Signal<Void, NoError>]?

                                    if options.contains(.preferSynchronousResourceLoading) {
                                        var currentReadySignals: [Signal<Void, NoError>] = []
                                        for i in 0..<updatedOperations.count {
                                            if case .insertNode(
                                                let index, let offsetDirection, let nodeAnimated,
                                                let node, let layout, let apply) =
                                                updatedOperations[i]
                                            {
                                                let (ready, commitApply) = apply()
                                                updatedOperations[i] = .insertNode(
                                                    index: index, offsetDirection: offsetDirection,
                                                    animated: nodeAnimated, node: node,
                                                    layout: layout,
                                                    apply: {
                                                        return (nil, commitApply)
                                                    })
                                                if let ready = ready {
                                                    currentReadySignals.append(ready)
                                                }
                                            }
                                        }
                                        readySignals = currentReadySignals
                                    }

                                    let beginReplay = { [weak self] in
                                        if let strongSelf = self {
                                            strongSelf.replayOperations(
                                                animated: animated,
                                                hyListViewAnimateAlpha: options.contains(
                                                    .animateAlpha),
                                                animateCrossfade: options.contains(
                                                    .animateCrossfade),
                                                animateFullTransition: options.contains(
                                                    .animateFullTransition),
                                                customAnimationTransition: updateSizeAndInsets?
                                                    .customAnimationTransition,
                                                synchronous: options.contains(.synchronous),
                                                synchronousLoads: options.contains(
                                                    .preferSynchronousResourceLoading),
                                                animateTopItemVerticalOrigin: options.contains(
                                                    .animateTopItemPosition),
                                                operations: updatedOperations,
                                                requestItemInsertionAnimationsIndices:
                                                    options.contains(
                                                        .requestItemInsertionAnimations)
                                                    ? insertedIndexSet : Set(),
                                                scrollToItem: scrollToItem,
                                                additionalScrollDistance: additionalScrollDistance,
                                                updateSizeAndInsets: updateSizeAndInsets,
                                                stationaryItemIndex: stationaryItemIndex,
                                                updateOpaqueState: updateOpaqueState,
                                                forceInvertOffsetDirection: options.contains(
                                                    .invertOffsetDirection),
                                                completion: {
                                                    // 尺寸位移在首次填充之后才生效。交付首屏前按最终位置补齐透明导航背后的消息。
                                                    if updateSizeAndInsets != nil,
                                                        strongSelf.needsInitialHistoryFill
                                                    {
                                                        strongSelf.updateVisibleItemsTransaction(
                                                            synchronous: true
                                                        ) {
                                                            strongSelf
                                                                .recursivelyEnsureDisplaySynchronously(
                                                                    true)
                                                            completion()
                                                        }
                                                        return
                                                    }
                                                    if options.contains(.preferSynchronousDrawing) {
                                                        strongSelf
                                                            .recursivelyEnsureDisplaySynchronously(
                                                                true)
                                                    } else if resizesHistoryWidth
                                                        || updateSizeAndInsets?
                                                            .waitsForVisibleItemDrawing == true
                                                    {
                                                        strongSelf.ensureVisibleItemDrawing()
                                                    }
                                                    completion()
                                                })
                                        }
                                    }

                                    if let readySignals = readySignals,
                                        !readySignals.isEmpty && false
                                    {
                                        let readyWithTimeout =
                                            combineLatest(readySignals)
                                            |> deliverOnMainQueue
                                            |> timeout(
                                                0.2, queue: Queue.mainQueue(),
                                                alternate: .single([]))
                                        self.waitingForNodesDisposable.set(
                                            readyWithTimeout.start(completed: {
                                                beginReplay()
                                            }))
                                    } else {
                                        beginReplay()
                                    }
                                }

                                if options.contains(.lowLatency) || options.contains(.synchronous) {
                                    Queue.mainQueue().async {
                                        if self.debugInfo {
                                            hyListTrace(
                                                "updateAdjacent LowLatency enqueue \((CACurrentMediaTime() - startTime) * 1000.0) ms"
                                            )
                                        }
                                        next()
                                    }
                                } else {
                                    self.dispatchOnVSync {
                                        next()
                                    }
                                }
                            }
                            self.updateAdjacent(
                                synchronous: options.contains(.synchronous), animated: animated,
                                customAnimationTransition: customAnimationTransition,
                                state: updatedState, updateAdjacentItemsIndices: updateIndices,
                                operations: operations,
                                completion: { [self] state, operations in
                                    guard state.followsLayoutTransition else {
                                        finishUpdates(state, operations)
                                        return
                                    }
                                    // 首次填充依据旧行高。多张相册收起后，在同一事务内按新行高定位并补齐露出的消息。
                                    var anchoredState = state
                                    anchoredState.fixScrollPosition(itemsCount)
                                    self.fillMissingNodes(
                                        synchronous: options.contains(.synchronous),
                                        synchronousLoads: options.contains(
                                            .preferSynchronousResourceLoading),
                                        animated: false, customAnimationTransition: nil,
                                        inputAnimatedInsertIndices: [],
                                        insertDirectionHints: [:], inputState: anchoredState,
                                        inputPreviousNodes: [:],
                                        inputOperations: operations, inputCompletion: finishUpdates)
                                })
                        })
                })
        }

        if options.contains(.synchronous) {
            actions()
        } else {
            self.async(actions)
        }
    }

    private func updateAdjacent(
        synchronous: Bool, animated: Bool, customAnimationTransition: HYControlledTransition?,
        state: HYListViewState, updateAdjacentItemsIndices: Set<Int>,
        operations: [HYListViewStateOperation],
        completion: @escaping (HYListViewState, [HYListViewStateOperation]) -> Void
    ) {
        var remainingIndices = updateAdjacentItemsIndices
        var currentState = state
        var currentOperations = operations

        while let nodeIndex = remainingIndices.popFirst() {
            guard let i = currentState.nodes.firstIndex(where: { $0.index == nodeIndex }),
                case .node(let index, _, let referenceNode?, _) = currentState.nodes[i]
            else { continue }

            // 同线程内联完成时交还给循环；延迟回调在原队列继续剩余节点。
            let callingThread = pthread_self()
            var insideUpdate = true
            var completedInline = false
            var controlledTransition: HYControlledTransition?
            let updateAnimation: HYListViewItemUpdateAnimation
            if let customAnimationTransition {
                controlledTransition = customAnimationTransition
                var duration: Double = insertionAnimationDuration
                switch customAnimationTransition.legacyAnimator.transition {
                case .immediate:
                    duration = 0.0
                case .animated(let durationValue, _):
                    duration = durationValue
                }
                updateAnimation = .system(
                    duration: duration * animationDurationFactorImpl(),
                    transition: customAnimationTransition)
            } else {
                if animated {
                    let transition = HYControlledTransition(
                        duration: insertionAnimationDuration * animationDurationFactorImpl(),
                        curve: .spring, interactive: true)
                    controlledTransition = transition
                    updateAnimation = .system(
                        duration: insertionAnimationDuration * animationDurationFactorImpl(),
                        transition: transition)
                } else {
                    updateAnimation = .none
                }
            }

            if let controlledTransition = controlledTransition {
                referenceNode.syncWith({ $0 }).addPendingControlledTransition(
                    transition: controlledTransition)
            }

            // 布局可能异步完成，邻居信息使用本轮测量时的快照。
            let appliedNeighbors = self.neighbors(at: index)

            self.items[index].updateNode(
                async: { f in
                    if synchronous {
                        f()
                    } else {
                        self.async(f)
                    }
                },
                node: {
                    assert(Queue.mainQueue().isCurrent())
                    return referenceNode.syncWith({ $0 })
                },
                params: HYListViewItemLayoutParams(
                    width: currentState.visibleSize.width, leftInset: currentState.insets.left,
                    rightInset: currentState.insets.right,
                    availableHeight: currentState.visibleSize.height - currentState.insets.top
                        - currentState.insets.bottom), neighbors: appliedNeighbors,
                animation: updateAnimation,
                completion: { layout, apply in
                    referenceNode.with({ $0.appliedNeighbors = appliedNeighbors })

                    let heightDelta = layout.size.height - currentState.nodes[i].frame.size.height

                    currentOperations.append(
                        .updateLayout(
                            index: i, layout: layout,
                            apply: {
                                return (nil, apply)
                            }))

                    if !animated {
                        let previousFrame = currentState.nodes[i].frame
                        currentState.nodes[i].frame = CGRect(
                            origin: previousFrame.origin, size: layout.size)
                        if previousFrame.minY < currentState.insets.top {
                            for j in 0...i {
                                currentState.nodes[j].frame = currentState.nodes[j].frame.offsetBy(
                                    dx: 0.0, dy: -heightDelta)
                            }
                        } else {
                            if i != currentState.nodes.count {
                                for j in i + 1..<currentState.nodes.count {
                                    currentState.nodes[j].frame = currentState.nodes[j].frame
                                        .offsetBy(dx: 0.0, dy: heightDelta)
                                }
                            }
                        }
                    }

                    if pthread_equal(pthread_self(), callingThread) != 0 && insideUpdate {
                        completedInline = true
                    } else {
                        self.updateAdjacent(
                            synchronous: synchronous, animated: animated,
                            customAnimationTransition: customAnimationTransition,
                            state: currentState, updateAdjacentItemsIndices: remainingIndices,
                            operations: currentOperations, completion: completion)
                    }
                })
            insideUpdate = false
            if !completedInline { return }
        }
        completion(currentState, currentOperations)
    }

    private func fillMissingNodes(
        synchronous: Bool, synchronousLoads: Bool, animated: Bool,
        customAnimationTransition: HYControlledTransition?, inputAnimatedInsertIndices: Set<Int>,
        insertDirectionHints: [Int: HYListViewItemOperationDirectionHint],
        inputState: HYListViewState,
        inputPreviousNodes: [Int: QueueLocalObject<HYListViewItemNode>],
        inputOperations: [HYListViewStateOperation],
        inputCompletion: @escaping (HYListViewState, [HYListViewStateOperation]) -> Void
    ) {
        let animatedInsertIndices = inputAnimatedInsertIndices
        var state = inputState
        let previousNodes = inputPreviousNodes
        var operations = inputOperations
        let completion = inputCompletion

        if state.nodes.count > 1000 {
            hyListTrace("state.nodes.count > 1000")
        }

        while true {
            if self.items.count == 0 {
                completion(state, operations)
                break
            } else {
                var insertionItemIndexAndDirection: (Int, HYListViewInsertionOffsetDirection)?

                if self.debugInfo {
                    assert(true)
                }

                if let insertionPoint = state.insertionPoint(
                    insertDirectionHints, itemCount: self.items.count)
                {
                    insertionItemIndexAndDirection = (
                        insertionPoint.index, insertionPoint.direction
                    )
                }

                if self.debugInfo {
                    hyListTrace(
                        "insertionItemIndexAndDirection \(String(describing: insertionItemIndexAndDirection))"
                    )
                }

                if let insertionItemIndexAndDirection = insertionItemIndexAndDirection {
                    let index = insertionItemIndexAndDirection.0
                    let threadId = pthread_self()
                    var tailRecurse = false
                    self.nodeForItem(
                        synchronous: synchronous, synchronousLoads: synchronousLoads,
                        item: self.items[index], previousNode: previousNodes[index], index: index,
                        neighbors: self.neighbors(at: index),
                        params: HYListViewItemLayoutParams(
                            width: state.visibleSize.width, leftInset: state.insets.left,
                            rightInset: state.insets.right,
                            availableHeight: state.visibleSize.height - state.insets.top
                                - state.insets.bottom), updateAnimationIsAnimated: animated,
                        updateAnimationIsCrossfade: false,
                        customAnimationTransition: customAnimationTransition,
                        completion: { (node, layout, apply) in
                            if pthread_equal(pthread_self(), threadId) != 0 && !tailRecurse {
                                tailRecurse = true
                                state.insertNode(
                                    index, node: node, layout: layout, apply: apply,
                                    offsetDirection: insertionItemIndexAndDirection.1,
                                    animated: animated && animatedInsertIndices.contains(index),
                                    operations: &operations, itemCount: self.items.count)
                            } else {
                                var updatedState = state
                                var updatedOperations = operations
                                updatedState.insertNode(
                                    index, node: node, layout: layout, apply: apply,
                                    offsetDirection: insertionItemIndexAndDirection.1,
                                    animated: animated && animatedInsertIndices.contains(index),
                                    operations: &updatedOperations, itemCount: self.items.count)
                                self.fillMissingNodes(
                                    synchronous: synchronous, synchronousLoads: synchronousLoads,
                                    animated: animated,
                                    customAnimationTransition: customAnimationTransition,
                                    inputAnimatedInsertIndices: animatedInsertIndices,
                                    insertDirectionHints: insertDirectionHints,
                                    inputState: updatedState, inputPreviousNodes: previousNodes,
                                    inputOperations: updatedOperations, inputCompletion: completion)
                            }
                        })
                    if !tailRecurse {
                        tailRecurse = true
                        break
                    }
                } else {
                    completion(state, operations)
                    break
                }
            }
        }
    }

    private func updateNodes(
        synchronous: Bool, synchronousLoads: Bool, crossfade: Bool,
        customAnimationTransition: HYControlledTransition?, animated: Bool,
        updateIndicesAndItems: ArraySlice<HYListViewUpdateItem>, inputState: HYListViewState,
        previousNodes: [Int: QueueLocalObject<HYListViewItemNode>],
        inputOperations: [HYListViewStateOperation],
        completion: @escaping (HYListViewState, [HYListViewStateOperation]) -> Void
    ) {
        var state = inputState
        var operations = inputOperations
        // 切片仅移动起点。同步测量在循环里继续，异步测量完成后从剩余切片恢复。
        var remaining = updateIndicesAndItems
        while let updateItem = remaining.popFirst() {
            guard let previousNode = previousNodes[updateItem.index] else { continue }
            let threadId = pthread_self()
            var tailRecurse = false
            self.nodeForItem(
                synchronous: synchronous, synchronousLoads: synchronousLoads,
                item: updateItem.item, previousNode: previousNode, index: updateItem.index,
                neighbors: self.neighbors(at: updateItem.index),
                params: HYListViewItemLayoutParams(
                    width: state.visibleSize.width, leftInset: state.insets.left,
                    rightInset: state.insets.right,
                    availableHeight: state.visibleSize.height - state.insets.top
                        - state.insets.bottom), updateAnimationIsAnimated: animated,
                updateAnimationIsCrossfade: crossfade,
                customAnimationTransition: customAnimationTransition,
                completion: { _, layout, apply in
                    state.updateNodeAtItemIndex(
                        updateItem.index, layout: layout,
                        direction: updateItem.directionHint, isAnimated: animated,
                        apply: apply, operations: &operations)

                    if pthread_equal(pthread_self(), threadId) != 0 && !tailRecurse {
                        tailRecurse = true
                    } else {
                        self.updateNodes(
                            synchronous: synchronous, synchronousLoads: synchronousLoads,
                            crossfade: crossfade,
                            customAnimationTransition: customAnimationTransition,
                            animated: animated,
                            updateIndicesAndItems: remaining, inputState: state,
                            previousNodes: previousNodes, inputOperations: operations,
                            completion: completion)
                    }
                })
            if !tailRecurse {
                tailRecurse = true
                return
            }

        }
        completion(state, operations)
    }

    private func referencePointForInsertionAtIndex(_ nodeIndex: Int) -> CGPoint {
        var index = 0
        for itemNode in self.itemNodes {
            if index == nodeIndex {
                return itemNode.apparentFrame.origin
            }
            index += 1
        }
        if self.itemNodes.count == 0 {
            return CGPoint(x: 0.0, y: self.insets.top)
        } else {
            return CGPoint(x: 0.0, y: self.itemNodes[self.itemNodes.count - 1].apparentFrame.maxY)
        }
    }

    private func insertNodeAtIndex(
        animated: Bool, hyListViewAnimateAlpha: Bool, animateFullTransition: Bool,
        forceAnimateInsertion: Bool, previousFrame: CGRect?, nodeIndex: Int,
        offsetDirection: HYListViewInsertionOffsetDirection, node: HYListViewItemNode,
        layout: HYListViewItemNodeLayout,
        apply: () -> (Signal<Void, NoError>?, (HYListViewItemApply) -> Void), timestamp: Double,
        listInsets: UIEdgeInsets, forceInvertOffsetDirection: Bool
    ) {
        let insertionOrigin = self.referencePointForInsertionAtIndex(nodeIndex)

        let nodeOrigin: CGPoint
        switch offsetDirection {
        case .up:
            nodeOrigin = CGPoint(
                x: insertionOrigin.x, y: insertionOrigin.y - (animated ? 0.0 : layout.size.height))
        case .down:
            nodeOrigin = insertionOrigin
        }

        let nodeFrame = CGRect(
            origin: nodeOrigin, size: CGSize(width: layout.size.width, height: layout.size.height))

        let previousApparentHeight = node.apparentHeight
        let previousInsets = node.insets

        node.contentSize = layout.contentSize
        node.insets = layout.insets
        node.apparentHeight = animated ? 0.0 : layout.size.height
        node.updateFrame(nodeFrame, within: self.visibleSize)
        if let accessoryItemNode = node.accessoryItemNode {
            node.layoutAccessoryItemNode(
                accessoryItemNode, leftInset: listInsets.left, rightInset: listInsets.right)
        }

        let applyContext = HYListViewItemApply(timestamp: timestamp)
        apply().1(applyContext)
        let invertOffsetDirection = forceInvertOffsetDirection

        self.itemNodes.insert(node, at: nodeIndex)

        var offsetHeight = node.apparentHeight
        var takenAnimation = false

        if previousFrame != nil,
            animated && node.index != nil && nodeIndex != self.itemNodes.count - 1
        {
            let nextNode = self.itemNodes[nodeIndex + 1]
            if nextNode.index == nil && (nextNode.subnodes?.isEmpty ?? true) {
                let nextHeight = nextNode.apparentHeight
                if abs(nextHeight - previousApparentHeight) < CGFloat.ulpOfOne {
                    if nextNode.animationForKey("apparentHeight") != nil {
                        node.apparentHeight = previousApparentHeight

                        offsetHeight = 0.0

                        nextNode.updateFrame(
                            nextNode.frame.offsetBy(dx: 0.0, dy: nextHeight),
                            within: self.visibleSize)
                        self.didScrollWithOffset?(
                            nextHeight, .immediate, nextNode, self.isTrackingOrDecelerating)

                        nextNode.apparentHeight = 0.0

                        nextNode.removeApparentHeightAnimation()

                        takenAnimation = true

                        if abs(layout.size.height - previousApparentHeight) > CGFloat.ulpOfOne {
                            node.addApparentHeightAnimation(
                                layout.size.height,
                                duration: (node.updateAnimationDuration()
                                    ?? insertionAnimationDuration)
                                    * animationDurationFactorImpl(), beginAt: timestamp,
                                invertOffsetDirection: invertOffsetDirection,
                                update: { [weak node] progress, currentValue in
                                    if let node = node {
                                        node.animateFrameTransition(progress, currentValue)
                                    }
                                })
                            if node.rotated {
                                node.transitionOffset += previousApparentHeight - layout.size.height
                                node.addTransitionOffsetAnimation(
                                    0.0,
                                    duration: (node.updateAnimationDuration()
                                        ?? insertionAnimationDuration)
                                        * animationDurationFactorImpl(), beginAt: timestamp)
                            }
                        }
                    }
                }
            }
        }

        if node.index == nil {
            var duration = insertionAnimationDuration
            var hasCustomRemoveAnimation = false
            if let value = self.customItemDeleteAnimationDuration(itemNode: node) {
                duration = value
                hasCustomRemoveAnimation = true
            }

            if node.animationForKey("height") == nil || !(node is HYListViewTempItemNode) {
                node.addHeightAnimation(
                    0.0, duration: duration * animationDurationFactorImpl(), beginAt: timestamp)
            }
            if node.animationForKey("apparentHeight") == nil || !(node is HYListViewTempItemNode) {
                node.addApparentHeightAnimation(
                    0.0, duration: duration * animationDurationFactorImpl(), beginAt: timestamp,
                    invertOffsetDirection: invertOffsetDirection,
                    update: { [weak node] progress, currentValue in
                        if let node = node {
                            node.animateFrameTransition(progress, currentValue)
                        }
                    })
            }
            if !hasCustomRemoveAnimation {
                node.animateRemoved(
                    timestamp, duration: duration * animationDurationFactorImpl())
            }
        } else if animated {
            if takenAnimation {
                if let previousFrame = previousFrame {
                    if self.debugInfo {
                        assert(true)
                    }

                    let transitionOffsetDelta = nodeFrame.origin.y - previousFrame.origin.y
                    if node.rotated {
                        node.transitionOffset -=
                            transitionOffsetDelta - previousApparentHeight + layout.size.height
                    } else {
                        node.transitionOffset += transitionOffsetDelta
                    }
                    node.addTransitionOffsetAnimation(
                        0.0,
                        duration: (node.updateAnimationDuration() ?? insertionAnimationDuration)
                            * animationDurationFactorImpl(), beginAt: timestamp)
                    if previousInsets != layout.insets {
                        node.insets = previousInsets
                        node.addInsetsAnimationToValue(
                            layout.insets,
                            duration: (node.updateAnimationDuration() ?? insertionAnimationDuration)
                                * animationDurationFactorImpl(), beginAt: timestamp)
                    }
                }
            } else {
                if !nodeFrame.size.height.isEqual(to: node.apparentHeight) {
                    let addAnimation = previousFrame?.height != nodeFrame.size.height
                    node.addApparentHeightAnimation(
                        nodeFrame.size.height,
                        duration: (node.updateAnimationDuration() ?? insertionAnimationDuration)
                            * animationDurationFactorImpl(), beginAt: timestamp,
                        invertOffsetDirection: invertOffsetDirection,
                        update: { [weak node] progress, currentValue in
                            if let node = node, addAnimation {
                                node.animateFrameTransition(progress, currentValue)
                            }
                        })
                }

                if let previousFrame = previousFrame {
                    if self.debugInfo {
                        assert(true)
                    }

                    let transitionOffsetDelta = nodeFrame.origin.y - previousFrame.origin.y
                    if node.rotated {
                        node.transitionOffset -=
                            transitionOffsetDelta - previousApparentHeight + layout.size.height
                    } else {
                        node.transitionOffset += transitionOffsetDelta
                    }
                    node.addTransitionOffsetAnimation(
                        0.0,
                        duration: (node.updateAnimationDuration() ?? insertionAnimationDuration)
                            * animationDurationFactorImpl(), beginAt: timestamp)
                    if previousInsets != layout.insets {
                        node.insets = previousInsets
                        node.addInsetsAnimationToValue(
                            layout.insets,
                            duration: (node.updateAnimationDuration() ?? insertionAnimationDuration)
                                * animationDurationFactorImpl(), beginAt: timestamp)
                    }
                } else {
                    if self.debugInfo {
                        assert(true)
                    }
                    if !node.rotated {
                        if !node.insets.top.isZero {
                            node.transitionOffset += node.insets.top
                            node.addTransitionOffsetAnimation(
                                0.0,
                                duration: (node.updateAnimationDuration()
                                    ?? insertionAnimationDuration)
                                    * animationDurationFactorImpl(), beginAt: timestamp)
                        }
                    }
                    node.animateInsertion(
                        timestamp,
                        duration: (node.updateAnimationDuration() ?? insertionAnimationDuration)
                            * animationDurationFactorImpl(),
                        options: HYListViewItemAnimationOptions(short: invertOffsetDirection))
                }
            }
        } else if hyListViewAnimateAlpha {
            if previousFrame == nil {
                if forceAnimateInsertion {
                    node.animateInsertion(
                        timestamp,
                        duration: (node.insertionAnimationDuration() ?? insertionAnimationDuration)
                            * animationDurationFactorImpl(),
                        options: HYListViewItemAnimationOptions(short: true))
                } else if animateFullTransition {
                    node.layer.hyListViewAnimateAlpha(from: 0.0, to: 1.0, duration: 0.1)
                    node.layer.hyListViewAnimateScale(
                        from: 0.7, to: 1.0, duration: 0.3,
                        timingFunction: hyCAMediaTimingFunctionSpring)
                } else {
                    node.animateAdded(
                        timestamp,
                        duration: (node.insertionAnimationDuration() ?? insertionAnimationDuration)
                            * animationDurationFactorImpl())
                }
            }
        }

        if node.apparentHeight > CGFloat.ulpOfOne {
            switch offsetDirection {
            case .up:
                var i = nodeIndex - 1
                while i >= 0 {
                    var frame = self.itemNodes[i].frame
                    frame.origin.y -= offsetHeight
                    self.itemNodes[i].updateFrame(frame, within: self.visibleSize)
                    if let accessoryItemNode = self.itemNodes[i].accessoryItemNode {
                        self.itemNodes[i].layoutAccessoryItemNode(
                            accessoryItemNode, leftInset: listInsets.left,
                            rightInset: listInsets.right)
                    }
                    i -= 1
                }
            case .down:
                var i = nodeIndex + 1
                while i < self.itemNodes.count {
                    var frame = self.itemNodes[i].frame
                    frame.origin.y += offsetHeight
                    self.itemNodes[i].updateFrame(frame, within: self.visibleSize)
                    if let accessoryItemNode = self.itemNodes[i].accessoryItemNode {
                        self.itemNodes[i].layoutAccessoryItemNode(
                            accessoryItemNode, leftInset: listInsets.left,
                            rightInset: listInsets.right)
                    }
                    i += 1
                }
            }
        }
    }

    private func lowestNodeToInsertBelow() -> ASDisplayNode? {
        if let itemNode = self.reorderNode?.itemNode, itemNode.supernode == self {
        }
        var lowestHeaderNode: ASDisplayNode?
        lowestHeaderNode = self.verticalScrollIndicator
        var lowestHeaderNodeIndex: Int?
        for (_, headerNode) in self.itemHeaderNodes {
            if let index = self.view.subviews.firstIndex(of: headerNode.view) {
                if lowestHeaderNodeIndex == nil || index < lowestHeaderNodeIndex! {
                    lowestHeaderNodeIndex = index
                    lowestHeaderNode = headerNode
                }
            }
        }
        return lowestHeaderNode
    }

    private func topItemVerticalOrigin() -> CGFloat? {
        var topItemFound = false

        for i in 0..<self.itemNodes.count {
            if let index = itemNodes[i].index {
                if index == 0 {
                    topItemFound = true
                }
                break
            }
        }

        if topItemFound {
            return itemNodes[0].apparentFrame.origin.y
        } else {
            return nil
        }
    }

    private func bottomItemMaxY() -> CGFloat? {
        var bottomItemFound = false

        for i in (0..<self.itemNodes.count).reversed() {
            if let index = itemNodes[i].index {
                if index == self.items.count - 1 {
                    bottomItemFound = true
                    break
                }
            }
        }

        if bottomItemFound {
            return itemNodes.last!.apparentFrame.maxY
        } else {
            return nil
        }
    }

    private var nextAnimationId: Int = 0
    private func takeNextAnimationId() -> Int {
        let value = self.nextAnimationId
        self.nextAnimationId += 1
        return value
    }

    public func isStrictlyScrolledToPinToEdgeItem() -> Bool {
        guard let targetIndex = self.items.firstIndex(where: { $0.pinToEdgeWithInset }) else {
            return false
        }
        let pinToEdgeTopInset = self.calculatePinToEdgeTopInset()
        if pinToEdgeTopInset <= 0.0 {
            return false
        }
        for itemNode in self.itemNodes {
            if itemNode.index == targetIndex {
                let extensionOffset = self.pinToEdgeBottomExtension(
                    forPinnedHeight: itemNode.apparentBounds.height)
                guard pinToEdgeTopInset > 0.0 || extensionOffset > 0.0 else {
                    return false
                }
                let expectedMaxY =
                    (self.visibleSize.height - self.insets.bottom + extensionOffset)
                    + itemNode.scrollPositioningInsets.bottom
                return abs(itemNode.apparentFrame.maxY - expectedMaxY) < 0.5
            }
        }
        return false
    }

    private func replayOperations(
        animated: Bool, hyListViewAnimateAlpha: Bool, animateCrossfade: Bool,
        animateFullTransition: Bool, customAnimationTransition: HYControlledTransition?,
        synchronous: Bool, synchronousLoads: Bool, animateTopItemVerticalOrigin: Bool,
        operations: [HYListViewStateOperation], requestItemInsertionAnimationsIndices: Set<Int>,
        scrollToItem originalScrollToItem: HYListViewScrollToItem?,
        additionalScrollDistance: CGFloat, updateSizeAndInsets: HYListViewUpdateSizeAndInsets?,
        stationaryItemIndex: Int?, updateOpaqueState: Any?,
        forceInvertOffsetDirection: Bool = false, completion: () -> Void
    ) {
        var scrollToItem: HYListViewScrollToItem?
        var isExperimentalSnapToScrollToItem = false
        if let originalScrollToItem = originalScrollToItem {
            scrollToItem = originalScrollToItem
            if self.experimentalSnapScrollToItem {
                self.scrolledToItem = (originalScrollToItem.index, originalScrollToItem.position)
            }
            if originalScrollToItem.index < self.items.count
                && self.items[originalScrollToItem.index].pinToEdgeWithInset
            {
                self.experimentalSnapScrollToPinnedItem = true
            }
        } else if let scrolledToItem = self.scrolledToItem, self.experimentalSnapScrollToItem {
            var curve: HYListViewAnimationCurve = .standard(duration: nil)
            var animated = false
            if let updateSizeAndInsets = updateSizeAndInsets {
                curve = updateSizeAndInsets.curve
                animated = !updateSizeAndInsets.duration.isZero
            }
            scrollToItem = HYListViewScrollToItem(
                index: scrolledToItem.0, position: scrolledToItem.1, animated: animated,
                curve: curve, directionHint: .down)
            isExperimentalSnapToScrollToItem = true
        } else if self.experimentalSnapScrollToPinnedItem {
            if let index = self.items.firstIndex(where: { $0.pinToEdgeWithInset }) {
                isExperimentalSnapToScrollToItem = true
                var curve: HYListViewAnimationCurve = .standard(duration: nil)
                var animated = false
                if let updateSizeAndInsets = updateSizeAndInsets {
                    curve = updateSizeAndInsets.curve
                    animated = !updateSizeAndInsets.duration.isZero
                }
                scrollToItem = HYListViewScrollToItem(
                    index: index, position: self.rotated ? .bottom(0.0) : .top(0.0),
                    animated: animated, curve: curve, directionHint: .down)
            }
        }

        if scrollToItem == nil {
            if self.itemNodes.isEmpty, self.items.contains(where: { $0.pinToEdgeWithInset }) {
                scrollToItem = HYListViewScrollToItem(
                    index: 0, position: self.rotated ? .bottom(0.0) : .top(0.0), animated: false,
                    curve: .standard(duration: 0.0), directionHint: .down)
            }
        }
        let preparesAnimatedScroll = scrollToItem?.animated == true
        if preparesAnimatedScroll { self.programmaticScrollChanged?(.preparing) }
        // .visible 只保证目标可见；定位留白导致末端空隙时，应贴合末端，不能把整条列表拉回首项。
        // 其他定位方式仍沿用方向提示决定是否贴首项，保持消息定位与回底的原有规则。
        let snapTopItemAfterScroll: Bool
        if let scrollToItem, case .visible = scrollToItem.position {
            snapTopItemAfterScroll = false
        } else {
            snapTopItemAfterScroll = scrollToItem != nil && scrollToItem?.directionHint != .down
        }

        weak var highlightedItemNode: HYListViewItemNode?
        if let highlightedItemIndex = self.highlightedItemIndex {
            for itemNode in self.itemNodes {
                if itemNode.index == highlightedItemIndex {
                    highlightedItemNode = itemNode
                    break
                }
            }
        }

        let timestamp = CACurrentMediaTime()

        var sizeOrInsetsUpdated = false
        if let updateSizeAndInsets = updateSizeAndInsets {
            if updateSizeAndInsets.size != self.visibleSize
                || updateSizeAndInsets.insets != self.insets
            {
                sizeOrInsetsUpdated = true
                if updateSizeAndInsets.insets.top == 83.0 && updateSizeAndInsets.duration < 0.5 {
                    assert(true)
                }
            }
        }

        let listInsets = updateSizeAndInsets?.insets ?? self.insets
        // 多选展开或收起相册时由各行播放动画，整列不会另播尺寸动画。
        var selectionHeightAnimations: DispatchGroup?

        if let updateOpaqueState = updateOpaqueState {
            self.opaqueTransactionState = updateOpaqueState
        }

        var previousTopItemVerticalOrigin: CGFloat?
        var snapshotView: UIView?
        if animateCrossfade {
            snapshotView = self.view.snapshotView(afterScreenUpdates: false)
        }
        if animateTopItemVerticalOrigin {
            previousTopItemVerticalOrigin = self.topItemVerticalOrigin()
        }

        struct PreviousApparentFrame {
            var frame: CGRect
            var insets: UIEdgeInsets
        }

        var previousApparentFrames: [(HYListViewItemNode, PreviousApparentFrame)] = []
        for itemNode in self.itemNodes {
            previousApparentFrames.append(
                (
                    itemNode,
                    PreviousApparentFrame(
                        frame: itemNode.apparentFrame,
                        insets: itemNode.insets
                    )
                ))
        }

        struct PreviousHeaderNodeFrame {
            var frame: CGRect
            var alpha: CGFloat
        }

        var previousHeaderNodeFrames: [(HYListViewItemHeaderNode, PreviousHeaderNodeFrame)] = []
        if animateFullTransition {
            for (_, itemHeaderNode) in self.itemHeaderNodes {
                previousHeaderNodeFrames.append(
                    (
                        itemHeaderNode,
                        PreviousHeaderNodeFrame(
                            frame: itemHeaderNode.frame,
                            alpha: itemHeaderNode.getEffectiveAlpha()
                        )
                    ))
            }
        }

        if let updateSizeAndInsets {
            self.synchronizeFrameWithLayout(size: updateSizeAndInsets.size)
        }

        var takenPreviousNodes = Set<HYListViewItemNode>()
        for operation in operations {
            if case .insertNode(_, _, _, let node, _, _) = operation {
                takenPreviousNodes.insert(node.syncWith({ $0 }))
            }
        }
        var removedPreviousNodes = Set<HYListViewItemNode>()

        let lowestNodeToInsertBelow = self.lowestNodeToInsertBelow()
        var hadInserts = false
        var hadChangesToItemNodes = false

        for operation in operations {
            switch operation {
            case .insertNode(
                let index, let offsetDirection, let nodeAnimated, let nodeObject, let layout,
                let apply):
                let node = nodeObject.syncWith({ $0 })
                var previousFrame: CGRect?
                for (previousNode, frame) in previousApparentFrames {
                    if previousNode === node {
                        previousFrame = frame.frame
                        break
                    }
                }
                var forceAnimateInsertion = false
                if let index = node.index, requestItemInsertionAnimationsIndices.contains(index) {
                    forceAnimateInsertion = true
                }
                var updatedPreviousFrame = previousFrame
                if let previousFrame = previousFrame,
                    previousFrame.minY >= self.visibleSize.height || previousFrame.maxY < 0.0
                {
                    updatedPreviousFrame = nil
                }

                self.insertNodeAtIndex(
                    animated: nodeAnimated, hyListViewAnimateAlpha: hyListViewAnimateAlpha,
                    animateFullTransition: animateFullTransition,
                    forceAnimateInsertion: forceAnimateInsertion,
                    previousFrame: updatedPreviousFrame, nodeIndex: index,
                    offsetDirection: offsetDirection, node: node, layout: layout, apply: apply,
                    timestamp: timestamp, listInsets: listInsets,
                    forceInvertOffsetDirection: forceInvertOffsetDirection)
                // 补出的消息没有经历前面的行高动画，沿原有节点的边缘一起移动，避免直接出现在收起后的终点。
                if scrollToItem?.followsLayoutTransition == true, let customAnimationTransition,
                    previousFrame == nil
                {
                    // 只继承已发生的边缘位移，后续的锚点对齐会统一作用于所有节点。
                    let offset: CGFloat
                    if index == 0, let (first, previous) = previousApparentFrames.first {
                        offset = previous.frame.minY - first.apparentFrame.minY
                    } else if index == self.itemNodes.count - 1,
                        let (last, previous) = previousApparentFrames.last
                    {
                        offset = previous.frame.maxY - last.apparentFrame.maxY
                    } else {
                        offset = 0
                    }
                    customAnimationTransition.legacyAnimator.transition.animatePositionAdditive(
                        layer: node.layer, offset: CGPoint(x: 0, y: offset))
                }
                hadInserts = true
                hadChangesToItemNodes = true
                if updatedPreviousFrame != nil {
                    if let itemNode = self.reorderNode?.itemNode, itemNode.supernode == self {
                        self.insertSubnode(node, belowSubnode: itemNode)
                    } else if let lowestNodeToInsertBelow = lowestNodeToInsertBelow {
                        self.insertSubnode(node, belowSubnode: lowestNodeToInsertBelow)
                    } else if let verticalScrollIndicator = self.verticalScrollIndicator {
                        self.insertSubnode(node, belowSubnode: verticalScrollIndicator)
                    } else {
                        self.addSubnode(node)
                    }
                    if let extractedBackgroundsNode = node.extractedBackgroundNode {
                        self.extractedBackgroundsContainerNode?.addSubnode(extractedBackgroundsNode)
                    }
                } else {
                    if animated {
                        if let topItemOverscrollBackground = self.topItemOverscrollBackground {
                            self.insertSubnode(node, aboveSubnode: topItemOverscrollBackground)
                        } else if let extractedBackgroundsContainerNode = self
                            .extractedBackgroundsContainerNode
                        {
                            self.insertSubnode(
                                node, aboveSubnode: extractedBackgroundsContainerNode)
                        } else {
                            self.insertSubnode(node, at: 0)
                        }
                        if let extractedBackgroundsNode = node.extractedBackgroundNode {
                            self.extractedBackgroundsContainerNode?.addSubnode(
                                extractedBackgroundsNode)
                        }
                    } else {
                        if let itemNode = self.reorderNode?.itemNode, itemNode.supernode == self {
                            self.insertSubnode(node, belowSubnode: itemNode)
                        } else if let lowestNodeToInsertBelow = lowestNodeToInsertBelow {
                            self.insertSubnode(node, belowSubnode: lowestNodeToInsertBelow)
                        } else if let verticalScrollIndicator = self.verticalScrollIndicator {
                            self.insertSubnode(node, belowSubnode: verticalScrollIndicator)
                        } else {
                            self.addSubnode(node)
                        }
                        if let extractedBackgroundsNode = node.extractedBackgroundNode {
                            self.extractedBackgroundsContainerNode?.addSubnode(
                                extractedBackgroundsNode)
                        }
                    }
                }
            case .insertDisappearingPlaceholder(
                let index, let referenceNodeObject, let offsetDirection, let empty):
                var height: CGFloat?
                var previousLayout: HYListViewItemNodeLayout?

                let referenceNode = referenceNodeObject.syncWith({ $0 })
                hadChangesToItemNodes = true

                for (node, previousFrame) in previousApparentFrames {
                    if node === referenceNode {
                        height = previousFrame.frame.size.height
                        previousLayout = HYListViewItemNodeLayout(
                            contentSize: node.contentSize, insets: node.insets)
                        break
                    }
                }

                if let height = height, let previousLayout = previousLayout {
                    if empty || takenPreviousNodes.contains(referenceNode) {
                        let tempNode = HYListViewTempItemNode(layerBacked: true)
                        self.insertNodeAtIndex(
                            animated: false, hyListViewAnimateAlpha: false,
                            animateFullTransition: false, forceAnimateInsertion: false,
                            previousFrame: nil, nodeIndex: index, offsetDirection: offsetDirection,
                            node: tempNode,
                            layout: HYListViewItemNodeLayout(
                                contentSize: CGSize(width: self.visibleSize.width, height: height),
                                insets: UIEdgeInsets()), apply: { return (nil, { _ in }) },
                            timestamp: timestamp, listInsets: listInsets,
                            forceInvertOffsetDirection: forceInvertOffsetDirection)
                    } else {
                        referenceNode.index = nil
                        self.insertNodeAtIndex(
                            animated: false, hyListViewAnimateAlpha: false,
                            animateFullTransition: false, forceAnimateInsertion: false,
                            previousFrame: nil, nodeIndex: index, offsetDirection: offsetDirection,
                            node: referenceNode, layout: previousLayout,
                            apply: { return (nil, { _ in }) }, timestamp: timestamp,
                            listInsets: listInsets,
                            forceInvertOffsetDirection: forceInvertOffsetDirection)
                        if let verticalScrollIndicator = self.verticalScrollIndicator {
                            self.insertSubnode(referenceNode, belowSubnode: verticalScrollIndicator)
                        } else {
                            self.addSubnode(referenceNode)
                        }
                        if let extractedBackgroundsNode = referenceNode.extractedBackgroundNode {
                            self.extractedBackgroundsContainerNode?.addSubnode(
                                extractedBackgroundsNode)
                        }
                    }
                } else {
                    assertionFailure()
                }
            case .remap(let mapping):
                for node in self.itemNodes {
                    if let index = node.index {
                        if let mapped = mapping[index] {
                            node.index = mapped
                            hadChangesToItemNodes = true
                        }
                    }
                }
            case .remove(let index, let offsetDirection):
                let apparentFrame = self.itemNodes[index].apparentFrame
                let height = apparentFrame.size.height
                switch offsetDirection {
                case .up:
                    if index != self.itemNodes.count - 1 {
                        for i in index + 1..<self.itemNodes.count {
                            var frame = self.itemNodes[i].frame
                            frame.origin.y -= height
                            self.itemNodes[i].updateFrame(frame, within: self.visibleSize)
                            if let accessoryItemNode = self.itemNodes[i].accessoryItemNode {
                                self.itemNodes[i].layoutAccessoryItemNode(
                                    accessoryItemNode, leftInset: listInsets.left,
                                    rightInset: listInsets.right)
                            }
                        }
                    }
                case .down:
                    if index != 0 {
                        for i in (0..<index).reversed() {
                            var frame = self.itemNodes[i].frame
                            frame.origin.y += height
                            self.itemNodes[i].updateFrame(frame, within: self.visibleSize)
                            if let accessoryItemNode = self.itemNodes[i].accessoryItemNode {
                                self.itemNodes[i].layoutAccessoryItemNode(
                                    accessoryItemNode, leftInset: listInsets.left,
                                    rightInset: listInsets.right)
                            }
                        }
                    }
                }

                if animateFullTransition {
                    for (previousNode, previousFrame) in previousApparentFrames {
                        if previousNode === self.itemNodes[index] {
                            removedPreviousNodes.insert(previousNode)
                            self.itemNodes[index].frame = previousFrame.frame
                            break
                        }
                    }
                }

                self.removeItemNodeAtIndex(index, animateFullTransition: animateFullTransition)
                hadChangesToItemNodes = true
            case .updateLayout(let index, let layout, let apply):
                let node = self.itemNodes[index]

                let previousApparentHeight = node.apparentHeight
                let previousInsets = node.insets

                node.contentSize = layout.contentSize
                node.insets = layout.insets

                let updatedApparentHeight = node.bounds.size.height
                let updatedInsets = node.insets

                let applyContext = HYListViewItemApply(timestamp: timestamp)
                apply().1(applyContext)
                let invertOffsetDirection =
                    applyContext.invertOffsetDirection || forceInvertOffsetDirection

                var offsetRanges = HYListViewOffsetRanges()

                if let customAnimationTransition {
                    node.apparentHeight = updatedApparentHeight

                    let apparentHeightDelta = updatedApparentHeight - previousApparentHeight
                    if apparentHeightDelta != 0.0 {
                        var apparentFrame = node.apparentFrame
                        apparentFrame.origin.y += offsetRanges.offsetForIndex(index)
                        if apparentFrame.maxY < self.insets.top {
                            offsetRanges.offset(
                                HYListViewIndexRange(first: 0, last: index),
                                offset: -apparentHeightDelta)
                        } else {
                            offsetRanges.offset(
                                HYListViewIndexRange(first: index + 1, last: Int.max),
                                offset: apparentHeightDelta)
                        }
                    }

                    if previousApparentHeight != updatedApparentHeight {
                        // 只等待本次多选实际改变高度的行，快速反向切换导致的中断也要配对结束。
                        if scrollToItem?.followsLayoutTransition == true,
                            updateSizeAndInsets?.onAnimationCompleted != nil,
                            selectionHeightAnimations == nil
                        {
                            selectionHeightAnimations = DispatchGroup()
                        }
                        // 捕获当前事务的组，避免后续布局影响已登记的动画。
                        let group = selectionHeightAnimations
                        group?.enter()
                        customAnimationTransition.legacyAnimator.transition.animateOffsetAdditive(
                            node: node, offset: previousApparentHeight - updatedApparentHeight,
                            completion: group.map { group in { _ in group.leave() } })
                    }
                } else if animated {
                    if updatedInsets != previousInsets {
                        node.insets = previousInsets
                        node.addInsetsAnimationToValue(
                            updatedInsets,
                            duration: insertionAnimationDuration * animationDurationFactorImpl(),
                            beginAt: timestamp)
                    }

                    if !abs(updatedApparentHeight - previousApparentHeight).isZero {
                        let currentAnimation = node.animationForKey("apparentHeight")
                        if let currentAnimation = currentAnimation,
                            let toFloat = currentAnimation.to as? CGFloat,
                            toFloat.isEqual(to: updatedApparentHeight)
                        {

                        } else {
                            node.apparentHeight = previousApparentHeight
                            node.animateFrameTransition(0.0, previousApparentHeight)
                            node.addApparentHeightAnimation(
                                updatedApparentHeight,
                                duration: insertionAnimationDuration
                                    * animationDurationFactorImpl(), beginAt: timestamp,
                                invertOffsetDirection: invertOffsetDirection,
                                update: { [weak node] progress, currentValue in
                                    if let node = node {
                                        node.animateFrameTransition(progress, currentValue)
                                    }
                                })

                            if node.rotated {
                                if currentAnimation == nil {
                                    let insetPart: CGFloat =
                                        previousInsets.bottom - layout.insets.bottom
                                    node.transitionOffset +=
                                        previousApparentHeight - layout.size.height - insetPart
                                    node.addTransitionOffsetAnimation(
                                        0.0,
                                        duration: insertionAnimationDuration
                                            * animationDurationFactorImpl(), beginAt: timestamp)
                                } else {
                                    let insetPart: CGFloat =
                                        previousInsets.bottom - layout.insets.bottom
                                    node.transitionOffset =
                                        previousApparentHeight - layout.size.height - insetPart
                                    node.addTransitionOffsetAnimation(
                                        0.0,
                                        duration: insertionAnimationDuration
                                            * animationDurationFactorImpl(), beginAt: timestamp)
                                }
                            }
                        }
                    } else {
                        if node.shouldAnimateHorizontalFrameTransition() {
                            node.addApparentHeightAnimation(
                                updatedApparentHeight,
                                duration: insertionAnimationDuration
                                    * animationDurationFactorImpl(), beginAt: timestamp,
                                update: { [weak node] progress, currentValue in
                                    if let node = node {
                                        node.animateFrameTransition(progress, currentValue)
                                    }
                                })
                        }
                    }
                } else {
                    node.apparentHeight = updatedApparentHeight

                    let apparentHeightDelta = updatedApparentHeight - previousApparentHeight
                    if apparentHeightDelta != 0.0 {
                        var apparentFrame = node.apparentFrame
                        apparentFrame.origin.y += offsetRanges.offsetForIndex(index)
                        if apparentFrame.maxY < self.insets.top {
                            offsetRanges.offset(
                                HYListViewIndexRange(first: 0, last: index),
                                offset: -apparentHeightDelta)
                        } else {
                            offsetRanges.offset(
                                HYListViewIndexRange(first: index + 1, last: Int.max),
                                offset: apparentHeightDelta)
                        }
                    }
                }

                if let accessoryItemNode = node.accessoryItemNode {
                    node.layoutAccessoryItemNode(
                        accessoryItemNode, leftInset: listInsets.left, rightInset: listInsets.right)
                }

                var index = 0
                for itemNode in self.itemNodes {
                    let offset = offsetRanges.offsetForIndex(index)
                    if offset != 0.0 {
                        var frame = itemNode.frame
                        frame.origin.y += offset
                        itemNode.updateFrame(
                            frame, within: self.visibleSize, transition: customAnimationTransition)
                    }

                    index += 1
                }
            }

        }

        for itemNode in self.itemNodes {
            itemNode.beginPendingControlledTransitions(beginAt: timestamp, forceRestart: false)
        }

        if hadInserts, let reorderNode = self.reorderNode, reorderNode.supernode != nil {
            self.view.bringSubviewToFront(reorderNode.view)
            if let verticalScrollIndicator = self.verticalScrollIndicator {
                verticalScrollIndicator.view.superview?.bringSubviewToFront(
                    verticalScrollIndicator.view)
            }
        }

        if hadChangesToItemNodes {
            self.assignHeaderSpaceAffinities()
        }

        // 多选消息按本次事务的最终边距定位，只有实际找到锚点才跳过后续的整列补移。
        var appliedLayoutAnchor = false
        if let scrollToItem = scrollToItem, !self.areAllItemsOnScreen() || !sizeOrInsetsUpdated {
            self.stopScrolling()

            for itemNode in self.itemNodes {
                if let index = itemNode.index, index == scrollToItem.index {
                    // 多选的目标偏移由新边距计算，普通滚动仍沿用当前视口。
                    appliedLayoutAnchor =
                        scrollToItem.followsLayoutTransition && updateSizeAndInsets != nil
                    let insets =
                        appliedLayoutAnchor
                        ? (updateSizeAndInsets?.insets ?? self.insets) : self.insets

                    var isPinToEdgeTarget = false
                    if index >= 0, index < self.items.count, self.items[index].pinToEdgeWithInset {
                        let pinExtension = self.pinToEdgeBottomExtension(
                            forPinnedHeight: itemNode.apparentBounds.height)
                        if self.calculatePinToEdgeTopInset() > 0.0 || pinExtension > 0.0 {
                            isPinToEdgeTarget = true
                            for otherNode in self.itemNodes {
                                guard let otherIndex = otherNode.index else { continue }
                                guard otherIndex >= 0, otherIndex < self.items.count else {
                                    continue
                                }
                                if otherIndex < index, self.items[otherIndex].pinToEdgeWithInset {
                                    isPinToEdgeTarget = false
                                    break
                                }
                            }
                        }
                    }

                    var offset: CGFloat
                    if isPinToEdgeTarget {
                        let extensionOffset = self.pinToEdgeBottomExtension(
                            forPinnedHeight: itemNode.apparentBounds.height)
                        offset =
                            (self.visibleSize.height - insets.bottom + extensionOffset)
                            - itemNode.apparentFrame.maxY + itemNode.scrollPositioningInsets.bottom
                    } else {
                        switch scrollToItem.position {
                        case .bottom(let additionalOffset):
                            offset =
                                (self.visibleSize.height - insets.bottom)
                                - itemNode.apparentFrame.maxY
                                + itemNode.scrollPositioningInsets.bottom + additionalOffset
                        case .top(let additionalOffset):
                            offset =
                                (insets.top + additionalOffset
                                    + itemNode.scrollPositioningInsets.top)
                                - itemNode.apparentFrame.minY
                        case .centerOrBottom(let inset):
                            let height = self.visibleSize.height - insets.top - insets.bottom
                            offset =
                                insets.top
                                + HYListViewScrollPosition.centerOrBottomMinY(
                                    itemHeight: itemNode.apparentFrame.height,
                                    viewportHeight: height, inset: inset
                                ) - itemNode.apparentFrame.minY
                        case .center(let overflow):
                            let contentAreaHeight =
                                self.visibleSize.height - insets.bottom - insets.top
                            if itemNode.apparentFrame.size.height <= contentAreaHeight
                                + CGFloat.ulpOfOne
                            {
                                offset =
                                    insets.top
                                    + floor(
                                        ((self.visibleSize.height - insets.bottom - insets.top)
                                            - itemNode.frame.size.height) / 2.0)
                                    - itemNode.apparentFrame.minY
                            } else {
                                switch overflow {
                                case .top:
                                    offset = insets.top - itemNode.apparentFrame.minY
                                case .bottom:
                                    offset =
                                        (self.visibleSize.height - insets.bottom)
                                        - itemNode.apparentFrame.maxY
                                case .custom(let getOverflow):
                                    let overflow = getOverflow(itemNode)
                                    offset =
                                        (self.visibleSize.height - insets.bottom)
                                        - itemNode.apparentFrame.maxY + itemNode.insets.top
                                    offset += overflow
                                    offset -= floor(
                                        (self.visibleSize.height - insets.bottom - insets.top) * 0.5
                                    )
                                }
                            }
                        case .visible:
                            if itemNode.apparentFrame.size.height > self.visibleSize.height
                                - insets.top - insets.bottom
                            {
                                if itemNode.apparentFrame.maxY > self.visibleSize.height
                                    - insets.bottom
                                {
                                    offset =
                                        (self.visibleSize.height - insets.bottom)
                                        - itemNode.apparentFrame.maxY
                                        + itemNode.scrollPositioningInsets.bottom
                                } else {
                                    offset = 0.0
                                }
                            } else {
                                if itemNode.apparentFrame.maxY > self.visibleSize.height
                                    - insets.bottom
                                {
                                    offset =
                                        (self.visibleSize.height - insets.bottom)
                                        - itemNode.apparentFrame.maxY
                                        + itemNode.scrollPositioningInsets.bottom
                                } else if itemNode.apparentFrame.minY < insets.top {
                                    offset =
                                        insets.top - itemNode.apparentFrame.minY
                                        - itemNode.scrollPositioningInsets.top
                                } else {
                                    offset = 0.0
                                }
                            }
                        }
                    }

                    let anchorTransition =
                        scrollToItem.followsLayoutTransition ? customAnimationTransition : nil
                    for itemNode in self.itemNodes {
                        var frame = itemNode.frame
                        frame.origin.y += offset
                        itemNode.updateFrame(
                            frame, within: self.visibleSize, transition: anchorTransition)
                        self.didScrollWithOffset?(
                            -offset, .immediate, itemNode, self.isTrackingOrDecelerating)
                        if let accessoryItemNode = itemNode.accessoryItemNode {
                            itemNode.layoutAccessoryItemNode(
                                accessoryItemNode, leftInset: listInsets.left,
                                rightInset: listInsets.right)
                        }
                    }
                    if !scrollToItem.animated, !offset.isZero {
                        self.programmaticScrollChanged?(.movedImmediately)
                    }

                    break
                }
            }
        } else if let stationaryItemIndex = stationaryItemIndex {
            for itemNode in self.itemNodes {
                if let index = itemNode.index, index == stationaryItemIndex {
                    for (previousNode, previousFrame) in previousApparentFrames {
                        if previousNode === itemNode {
                            let offset = previousFrame.frame.minY - itemNode.frame.minY

                            if abs(offset) > CGFloat.ulpOfOne {
                                for itemNode in self.itemNodes {
                                    var frame = itemNode.frame
                                    frame.origin.y += offset
                                    itemNode.updateFrame(frame, within: self.visibleSize)
                                    if let accessoryItemNode = itemNode.accessoryItemNode {
                                        itemNode.layoutAccessoryItemNode(
                                            accessoryItemNode, leftInset: listInsets.left,
                                            rightInset: listInsets.right)
                                    }
                                }
                            }

                            break
                        }
                    }
                    break
                }
            }
        } else if !additionalScrollDistance.isZero {
            if !self.ignoreStopScrolling {
                self.stopScrolling()
            }
        }

        self.debugCheckMonotonity()

        var sizeAndInsetsOffset: CGFloat = 0.0

        var headerNodesTransition: (HYContainedViewLayoutTransition, Bool, CGFloat) = (
            .immediate, false, 0.0
        )

        var offsetTransition: HYContainedViewLayoutTransition = .immediate
        if let scrollToItem = scrollToItem, scrollToItem.animated {
            offsetTransition = .animated(duration: 0.3, curve: .easeInOut)
        }

        var deferredUpdateVisible = false
        /// 区分布局已提交与尺寸位移已结束，回调只由其中一个出口交付。
        var didScheduleSizeAnimation = false

        if let updateSizeAndInsets = updateSizeAndInsets {
            if self.insets != updateSizeAndInsets.insets
                || self.headerInsets != updateSizeAndInsets.headerInsets
                || !self.visibleSize.height.isEqual(to: updateSizeAndInsets.size.height)
            {
                let previousPinToEdgeTopInset = self.calculatePinToEdgeTopInset()
                let previousVisibleSize = self.visibleSize
                let previousInsets = self.insets
                self.visibleSize = updateSizeAndInsets.size

                var offsetFix: CGFloat
                var offsetFixUsesEffectiveTopInset = false
                let insetDeltaOffsetFix: CGFloat = 0.0
                if appliedLayoutAnchor || (self.isTracking && !self.allowInsetFixWhileTracking)
                    || isExperimentalSnapToScrollToItem
                {
                    offsetFix = 0.0
                } else if self.snapToBottomInsetUntilFirstInteraction {
                    offsetFix = -updateSizeAndInsets.insets.bottom + self.insets.bottom
                } else {
                    offsetFix = updateSizeAndInsets.insets.top - self.insets.top
                    offsetFixUsesEffectiveTopInset = true
                }

                offsetFix += additionalScrollDistance

                self.insets = updateSizeAndInsets.insets
                self.headerInsets = updateSizeAndInsets.headerInsets ?? self.insets
                self.scrollIndicatorInsets =
                    updateSizeAndInsets.scrollIndicatorInsets ?? self.insets
                self.itemOffsetInsets = updateSizeAndInsets.itemOffsetInsets
                self.ensureTopInsetForOverlayHighlightedItems =
                    updateSizeAndInsets.ensureTopInsetForOverlayHighlightedItems
                self.visibleSize = updateSizeAndInsets.size

                if offsetFixUsesEffectiveTopInset {
                    let updatedPinToEdgeTopInset = self.calculatePinToEdgeTopInset()
                    offsetFix += updatedPinToEdgeTopInset - previousPinToEdgeTopInset
                }

                for itemNode in self.itemNodes {
                    itemNode.updateFrame(
                        itemNode.frame.offsetBy(dx: 0.0, dy: offsetFix), within: self.visibleSize,
                        transition: customAnimationTransition)
                }

                let layoutAnchor =
                    scrollToItem?.followsLayoutTransition == true ? scrollToItem : nil
                let (snappedTopInset, snapToBoundsOffset) = self.snapToBounds(
                    snapTopItem: snapTopItemAfterScroll, stackFromBottom: self.stackFromBottom,
                    updateSizeAndInsets: updateSizeAndInsets, scrollToItem: layoutAnchor,
                    isExperimentalSnapToScrollToItem: isExperimentalSnapToScrollToItem,
                    insetDeltaOffsetFix: insetDeltaOffsetFix)

                if !snappedTopInset.isZero
                    && (previousVisibleSize.height.isZero || previousApparentFrames.isEmpty)
                {
                    offsetFix += snappedTopInset

                    for itemNode in self.itemNodes {
                        itemNode.updateFrame(
                            itemNode.frame.offsetBy(dx: 0.0, dy: snappedTopInset),
                            within: self.visibleSize)
                    }
                }

                var completeOffset = offsetFix

                if !snapToBoundsOffset.isZero {
                    self.updateVisibleContentOffset(transition: offsetTransition)
                }

                sizeAndInsetsOffset = offsetFix
                completeOffset += snapToBoundsOffset

                if !updateSizeAndInsets.duration.isZero && !isExperimentalSnapToScrollToItem {
                    var contentOffsetForHeaders = completeOffset
                    if updateSizeAndInsets.animatesFromPreviousViewport,
                        let (node, previous) = previousApparentFrames.first(where: {
                            node, position in
                            node.supernode === self && node.index != nil
                                && position.frame.maxY > previousInsets.top
                                && position.frame.minY < previousVisibleSize.height
                                    - previousInsets.bottom
                        })
                    {
                        // Header 的新旧 frame 都在列表内，只扣除锚点在列表内的位移。
                        contentOffsetForHeaders = node.apparentFrame.minY - previous.frame.minY
                        // 整张倒置列表从底部展开，气泡的屏幕位移还包含视口原点的变化。
                        let originDelta =
                            self.rotated ? previousVisibleSize.height - self.visibleSize.height : 0
                        completeOffset = contentOffsetForHeaders + originDelta
                    }
                    for i in 0..<previousApparentFrames.count {
                        previousApparentFrames[i].1.frame.origin.y += completeOffset - offsetFix
                    }

                    let animation: CABasicAnimation
                    let animationCurve: HYContainedViewLayoutTransitionCurve
                    let animationDuration: Double
                    switch updateSizeAndInsets.curve {
                    case .spring(let duration):
                        headerNodesTransition = (
                            .animated(duration: duration, curve: .spring), false,
                            -contentOffsetForHeaders
                        )
                        animationCurve = .spring
                        let hyListViewSpringAnimation = hyListViewMakeSpringAnimation(
                            "sublayerTransform", duration: duration)
                        hyListViewSpringAnimation.fromValue = NSValue(
                            caTransform3D: CATransform3DMakeTranslation(0.0, -completeOffset, 0.0))
                        hyListViewSpringAnimation.toValue = NSValue(
                            caTransform3D: CATransform3DIdentity)
                        hyListViewSpringAnimation.isRemovedOnCompletion = true

                        let k = Float(animationDurationFactorImpl())
                        var speed: Float = 1.0
                        if k != 0 && k != 1 {
                            speed = Float(1.0) / k
                        }
                        if !duration.isZero {
                            hyListViewSpringAnimation.speed =
                                speed * Float(hyListViewSpringAnimation.duration / duration)
                        }
                        animationDuration = duration

                        hyListViewSpringAnimation.isAdditive = true
                        animation = hyListViewSpringAnimation
                    case .customSpring(
                        let duration, let mass, let stiffness, let damping, let initialVelocity):
                        let curve: HYContainedViewLayoutTransitionCurve = .customSpring(
                            mass: mass, stiffness: stiffness, damping: damping,
                            initialVelocity: initialVelocity)
                        headerNodesTransition = (
                            .animated(duration: duration, curve: curve), false,
                            -contentOffsetForHeaders
                        )
                        animationCurve = curve
                        animationDuration = duration
                        animation = makeCustomSpringSublayerTransformAnimation(
                            layer: self.layer, curve: curve, duration: duration,
                            offset: -completeOffset)
                    case .custom(let duration, let cp1x, let cp1y, let cp2x, let cp2y):
                        headerNodesTransition = (
                            .animated(duration: duration, curve: .custom(cp1x, cp1y, cp2x, cp2y)),
                            false, -contentOffsetForHeaders
                        )
                        animationCurve = .custom(cp1x, cp1y, cp2x, cp2y)
                        let hyListViewSpringAnimation = CABasicAnimation(
                            keyPath: "sublayerTransform")
                        hyListViewSpringAnimation.timingFunction = CAMediaTimingFunction(
                            controlPoints: cp1x, cp1y, cp2x, cp2y)
                        hyListViewSpringAnimation.duration =
                            duration * animationDurationFactorImpl()
                        hyListViewSpringAnimation.fromValue = NSValue(
                            caTransform3D: CATransform3DMakeTranslation(0.0, -completeOffset, 0.0))
                        hyListViewSpringAnimation.toValue = NSValue(
                            caTransform3D: CATransform3DIdentity)
                        hyListViewSpringAnimation.isRemovedOnCompletion = true

                        animationDuration = duration

                        hyListViewSpringAnimation.isAdditive = true
                        animation = hyListViewSpringAnimation
                    case .standard(let duration):
                        headerNodesTransition = (
                            .animated(
                                duration: max(duration ?? 0.3, updateSizeAndInsets.duration),
                                curve: .easeInOut), false, -contentOffsetForHeaders
                        )
                        animationCurve = .easeInOut
                        animationDuration = duration ?? 0.3
                        let basicAnimation = CABasicAnimation(keyPath: "sublayerTransform")
                        basicAnimation.timingFunction = CAMediaTimingFunction(
                            name: CAMediaTimingFunctionName.easeInEaseOut)
                        basicAnimation.duration =
                            updateSizeAndInsets.duration * animationDurationFactorImpl()
                        basicAnimation.fromValue = NSValue(
                            caTransform3D: CATransform3DMakeTranslation(0.0, -completeOffset, 0.0))
                        basicAnimation.toValue = NSValue(caTransform3D: CATransform3DIdentity)
                        basicAnimation.isRemovedOnCompletion = true
                        basicAnimation.isAdditive = true
                        animation = basicAnimation
                    }

                    if customAnimationTransition == nil {
                        deferredUpdateVisible = true
                        didScheduleSizeAnimation = true
                        animation.completion = { [weak self] _ in
                            self?.updateItemNodesVisibilities(onlyPositive: false)
                            updateSizeAndInsets.onAnimationCompleted?()
                        }
                        self.layer.add(animation, forKey: "animation-\(self.takeNextAnimationId())")
                        if !completeOffset.isZero {
                            self.didScrollWithOffset?(
                                -completeOffset,
                                HYContainedViewLayoutTransition.animated(
                                    duration: animationDuration, curve: animationCurve), nil,
                                self.isTrackingOrDecelerating)
                        }
                    }
                } else {
                    self.didScrollWithOffset?(
                        -completeOffset, .immediate, nil, self.isTrackingOrDecelerating)
                }
            } else {
                self.visibleSize = updateSizeAndInsets.size

                let layoutAnchor =
                    scrollToItem?.followsLayoutTransition == true ? scrollToItem : nil
                if !self.snapToBounds(
                    snapTopItem: snapTopItemAfterScroll, stackFromBottom: self.stackFromBottom,
                    updateSizeAndInsets: layoutAnchor == nil ? nil : updateSizeAndInsets,
                    scrollToItem: layoutAnchor,
                    insetDeltaOffsetFix: 0.0
                ).offset.isZero {
                    self.updateVisibleContentOffset(transition: .immediate)
                }
            }

            if let updatedTopItemVerticalOrigin = self.topItemVerticalOrigin(),
                let previousTopItemVerticalOrigin = previousTopItemVerticalOrigin,
                animateTopItemVerticalOrigin,
                !updatedTopItemVerticalOrigin.isEqual(to: previousTopItemVerticalOrigin)
            {
                self.stopScrolling()

                let completeOffset = updatedTopItemVerticalOrigin - previousTopItemVerticalOrigin
                let duration: Double = 0.4

                if let snapshotView = snapshotView {
                    snapshotView.frame = CGRect(
                        origin: CGPoint(x: 0.0, y: completeOffset), size: snapshotView.frame.size)
                    self.view.addSubview(snapshotView)
                    snapshotView.layer.hyListViewAnimateAlpha(
                        from: 1.0, to: 0.0, duration: 0.12, removeOnCompletion: false,
                        completion: { [weak snapshotView] _ in
                            snapshotView?.removeFromSuperview()
                        })
                }

                let hyListViewSpringAnimation = hyListViewMakeSpringAnimation(
                    "sublayerTransform", duration: duration)
                hyListViewSpringAnimation.fromValue = NSValue(
                    caTransform3D: CATransform3DMakeTranslation(0.0, -completeOffset, 0.0))
                hyListViewSpringAnimation.toValue = NSValue(caTransform3D: CATransform3DIdentity)
                hyListViewSpringAnimation.isRemovedOnCompletion = true

                let k = Float(animationDurationFactorImpl())
                var speed: Float = 1.0
                if k != 0 && k != 1 {
                    speed = Float(1.0) / k
                }
                hyListViewSpringAnimation.speed =
                    speed * Float(hyListViewSpringAnimation.duration / duration)

                hyListViewSpringAnimation.isAdditive = true
                self.layer.add(hyListViewSpringAnimation, forKey: nil)

                if !completeOffset.isZero {
                    self.didScrollWithOffset?(
                        -completeOffset, .animated(duration: duration, curve: .spring), nil,
                        self.isTrackingOrDecelerating)
                }
            } else {
                if let snapshotView = snapshotView {
                    snapshotView.frame = CGRect(
                        origin: CGPoint(x: 0.0, y: 0.0), size: snapshotView.frame.size)
                    self.view.addSubview(snapshotView)
                    snapshotView.layer.hyListViewAnimateAlpha(
                        from: 1.0, to: 0.0, duration: 0.12, removeOnCompletion: false,
                        completion: { [weak snapshotView] _ in
                            snapshotView?.removeFromSuperview()
                        })
                }
            }

            let wasIgnoringScrollingEvents = self.ignoreScrollingEvents
            self.ignoreScrollingEvents = true
            if self.scroller.bounds.size != self.visibleSize {
                self.scroller.frame = CGRect(origin: CGPoint(), size: self.visibleSize)
            }

            self.ignoreScrollingEvents = wasIgnoringScrollingEvents
        } else {
            let (snappedTopInset, snapToBoundsOffset) = self.snapToBounds(
                snapTopItem: snapTopItemAfterScroll, stackFromBottom: self.stackFromBottom,
                updateSizeAndInsets: updateSizeAndInsets, scrollToItem: scrollToItem,
                insetDeltaOffsetFix: 0.0)

            if !snappedTopInset.isZero && previousApparentFrames.isEmpty {
                self.didScrollWithOffset?(
                    -snappedTopInset, .immediate, nil, self.isTrackingOrDecelerating)

                for itemNode in self.itemNodes {
                    itemNode.updateFrame(
                        itemNode.frame.offsetBy(dx: 0.0, dy: snappedTopInset),
                        within: self.visibleSize)
                }
            }

            if !snapToBoundsOffset.isZero {
                self.updateVisibleContentOffset(transition: offsetTransition)
            }

            if let snapshotView = snapshotView {
                snapshotView.frame = CGRect(
                    origin: CGPoint(x: 0.0, y: 0.0), size: snapshotView.frame.size)
                self.view.addSubview(snapshotView)
                snapshotView.layer.hyListViewAnimateAlpha(
                    from: 1.0, to: 0.0, duration: 0.12, removeOnCompletion: false,
                    completion: { [weak snapshotView] _ in
                        snapshotView?.removeFromSuperview()
                    })
            }
        }

        var accessoryNodesTransition: HYContainedViewLayoutTransition = .immediate
        if let scrollToItem = scrollToItem, scrollToItem.animated {
            accessoryNodesTransition = .animated(duration: 0.3, curve: .easeInOut)
        }

        self.updateAccessoryNodes(
            transition: accessoryNodesTransition, synchronous: synchronous,
            currentTimestamp: timestamp, leftInset: listInsets.left, rightInset: listInsets.right)

        if let highlightedItemNode = highlightedItemNode {
            if highlightedItemNode.index != self.highlightedItemIndex {
                highlightedItemNode.setHighlighted(false, at: CGPoint(), animated: false)
                self.highlightedItemIndex = nil
                self.selectionTouchLocation = nil
            }
        } else if self.highlightedItemIndex != nil {
            self.highlightedItemIndex = nil
        }

        if animateFullTransition {
            for (previousNode, previousFrame) in previousApparentFrames {
                if !takenPreviousNodes.contains(previousNode)
                    && !removedPreviousNodes.contains(previousNode)
                {
                    if previousFrame.frame.maxY < self.insets.top
                        || previousFrame.frame.minY > self.visibleSize.height - self.insets.bottom
                    {
                        previousNode.layer.hyListViewAnimateAlpha(from: 0.0, to: 1.0, duration: 0.1)
                        previousNode.layer.hyListViewAnimateScale(
                            from: 0.7, to: 1.0, duration: 0.3,
                            timingFunction: hyCAMediaTimingFunctionSpring)
                    } else {
                        let boundsOffset: CGFloat
                        if self.rotated {
                            boundsOffset = previousFrame.insets.bottom - previousNode.insets.bottom
                        } else {
                            boundsOffset = previousFrame.insets.top - previousNode.insets.top
                        }
                        previousNode.layer.hyListViewAnimatePosition(
                            from: CGPoint(
                                x: 0.0,
                                y: previousFrame.frame.minY - previousNode.frame.minY + boundsOffset
                            ), to: CGPoint(), duration: 0.3,
                            timingFunction: hyCAMediaTimingFunctionSpring, additive: true)
                    }
                }
            }
        }

        let applyHeaderNodesFullTransition: () -> Void = {
            if animateFullTransition {
                for (_, itemHeaderNode) in self.itemHeaderNodes {
                    var found = false
                    inner: for (previousHeaderNode, previousFrame) in previousHeaderNodeFrames {
                        if itemHeaderNode === previousHeaderNode
                            && previousHeaderNode.supernode === self
                        {
                            found = true

                            if previousFrame.frame.maxY < self.insets.top
                                || previousFrame.frame.minY > self.visibleSize.height
                                    - self.insets.bottom
                                || previousFrame.alpha == 0.0
                            {
                                itemHeaderNode.layer.hyListViewAnimateAlpha(
                                    from: 0.0, to: 1.0, duration: 0.1)
                                itemHeaderNode.layer.hyListViewAnimateScale(
                                    from: 0.7, to: 1.0, duration: 0.3,
                                    timingFunction: hyCAMediaTimingFunctionSpring)
                            } else {
                                itemHeaderNode.layer.hyListViewAnimatePosition(
                                    from: CGPoint(
                                        x: 0.0,
                                        y: previousFrame.frame.minY - itemHeaderNode.frame.minY),
                                    to: CGPoint(), duration: 0.3,
                                    timingFunction: hyCAMediaTimingFunctionSpring, additive: true)
                            }

                            break inner
                        }
                    }

                    if !found {
                        itemHeaderNode.layer.hyListViewAnimateAlpha(
                            from: 0.0, to: 1.0, duration: 0.1)
                        itemHeaderNode.layer.hyListViewAnimateScale(
                            from: 0.7, to: 1.0, duration: 0.3,
                            timingFunction: hyCAMediaTimingFunctionSpring)
                    }
                }
            }
        }

        // 事务完成表示最终几何已提交，位移动画可能仍在播放。
        var didScheduleScrollAnimation = false
        if let scrollToItem = scrollToItem, scrollToItem.animated {
            if self.itemNodes.count != 0 {
                var offset: CGFloat?

                var temporaryPreviousNodes: [HYListViewItemNode] = []
                var previousUpperBound: CGFloat?
                var previousLowerBound: CGFloat?
                if case .visible = scrollToItem.position {
                    for (previousNode, previousFrame) in previousApparentFrames {
                        if previousNode.supernode == nil {
                            temporaryPreviousNodes.append(previousNode)
                            previousNode.updateFrame(previousFrame.frame, within: self.visibleSize)
                            if previousUpperBound == nil
                                || previousUpperBound! > previousFrame.frame.minY
                            {
                                previousUpperBound = previousFrame.frame.minY
                            }
                            if previousLowerBound == nil
                                || previousLowerBound! < previousFrame.frame.maxY
                            {
                                previousLowerBound = previousFrame.frame.maxY
                            }
                        } else {
                            if previousNode.canBeUsedAsScrollToItemAnchor {
                                offset = previousNode.apparentFrame.minY - previousFrame.frame.minY
                                break
                            }
                        }
                    }
                } else {
                    for (previousNode, previousFrame) in previousApparentFrames {
                        if previousNode.supernode == nil {
                            temporaryPreviousNodes.append(previousNode)
                            previousNode.updateFrame(previousFrame.frame, within: self.visibleSize)
                            if previousUpperBound == nil
                                || previousUpperBound! > previousFrame.frame.minY
                            {
                                previousUpperBound = previousFrame.frame.minY
                            }
                            if previousLowerBound == nil
                                || previousLowerBound! < previousFrame.frame.maxY
                            {
                                previousLowerBound = previousFrame.frame.maxY
                            }
                        } else {
                            if previousNode.canBeUsedAsScrollToItemAnchor {
                                offset = previousNode.apparentFrame.minY - previousFrame.frame.minY
                            }
                        }
                    }

                    if offset == nil {
                        let updatedUpperBound = self.itemNodes[0].apparentFrame.minY
                        let updatedLowerBound = max(
                            self.itemNodes[self.itemNodes.count - 1].apparentFrame.maxY,
                            self.visibleSize.height)

                        switch scrollToItem.directionHint {
                        case .up:
                            if let previousUpperBound = previousUpperBound {
                                offset = updatedLowerBound - previousUpperBound
                            }
                        case .down:
                            offset =
                                updatedUpperBound - (previousLowerBound ?? self.visibleSize.height)
                        }
                    }
                }

                if let offsetValue = offset {
                    offset = offsetValue - sizeAndInsetsOffset
                }

                var previousItemHeaderNodes: [HYListViewItemHeaderNode] = []
                let offsetOrZero: CGFloat = offset ?? 0.0
                switch scrollToItem.curve {
                case .spring(let duration):
                    headerNodesTransition = (
                        .animated(duration: duration, curve: .spring), headerNodesTransition.1,
                        headerNodesTransition.2 - offsetOrZero
                    )
                case .standard(let duration):
                    headerNodesTransition = (
                        .animated(duration: duration ?? 0.3, curve: .easeInOut), true,
                        headerNodesTransition.2 - offsetOrZero
                    )
                case .custom(let duration, let cp1x, let cp1y, let cp2x, let cp2y):
                    headerNodesTransition = (
                        .animated(duration: duration, curve: .custom(cp1x, cp1y, cp2x, cp2y)),
                        headerNodesTransition.1, headerNodesTransition.2 - offsetOrZero
                    )
                case .customSpring(
                    let duration, let mass, let stiffness, let damping, let initialVelocity):
                    headerNodesTransition = (
                        .animated(
                            duration: duration,
                            curve: .customSpring(
                                mass: mass, stiffness: stiffness, damping: damping,
                                initialVelocity: initialVelocity)), headerNodesTransition.1,
                        headerNodesTransition.2 - offsetOrZero
                    )
                }
                for (_, headerNode) in self.itemHeaderNodes {
                    previousItemHeaderNodes.append(headerNode)
                }

                self.updateItemHeaders(
                    leftInset: listInsets.left, rightInset: listInsets.right,
                    synchronousLoad: synchronousLoads, transition: headerNodesTransition,
                    animateInsertion: animated || !requestItemInsertionAnimationsIndices.isEmpty,
                    animateFullTransition: animateFullTransition)
                self.onContentsUpdated?(headerNodesTransition.0)

                if let offset = offset, !offset.isZero {
                    didScheduleScrollAnimation = true
                    // 只有实际位移才开启显示层取样。
                    self.programmaticScrollChanged?(.startedMoving)
                    /// 尺寸变化若借用定位位移，等实际定位动画结束再交付尺寸完成回调。
                    let sizeCompletion =
                        didScheduleSizeAnimation ? nil : updateSizeAndInsets?.onAnimationCompleted
                    if sizeCompletion != nil { didScheduleSizeAnimation = true }
                    let lowestNodeToInsertBelow = self.lowestNodeToInsertBelow()
                    for itemNode in temporaryPreviousNodes {
                        itemNode.updateFrame(
                            itemNode.frame.offsetBy(dx: 0.0, dy: offset), within: self.visibleSize)
                        if let lowestNodeToInsertBelow = lowestNodeToInsertBelow {
                            self.insertSubnode(itemNode, belowSubnode: lowestNodeToInsertBelow)
                        } else if let verticalScrollIndicator = self.verticalScrollIndicator {
                            self.insertSubnode(itemNode, belowSubnode: verticalScrollIndicator)
                        } else {
                            self.addSubnode(itemNode)
                        }
                        if let extractedBackgroundsNode = itemNode.extractedBackgroundNode {
                            self.extractedBackgroundsContainerNode?.addSubnode(
                                extractedBackgroundsNode)
                        }
                    }

                    var temporaryHeaderNodes: [HYListViewItemHeaderNode] = []
                    for headerNode in previousItemHeaderNodes {
                        if headerNode.supernode == nil {
                            headerNode.frame = headerNode.frame.offsetBy(dx: 0.0, dy: offset)
                            temporaryHeaderNodes.append(headerNode)
                            if let verticalScrollIndicator = self.verticalScrollIndicator {
                                self.insertSubnode(
                                    headerNode, belowSubnode: verticalScrollIndicator)
                            } else {
                                self.addSubnode(headerNode)
                            }
                        }
                    }

                    let animation: CABasicAnimation
                    let reverseAnimation: CABasicAnimation
                    let animationCurve: HYContainedViewLayoutTransitionCurve
                    let animationDuration: Double
                    switch scrollToItem.curve {
                    case .spring(let duration):
                        animationCurve = .spring
                        animationDuration = duration
                        let hyListViewSpringAnimation = hyListViewMakeSpringAnimation(
                            "sublayerTransform", duration: duration)
                        hyListViewSpringAnimation.fromValue = NSValue(
                            caTransform3D: CATransform3DMakeTranslation(0.0, -offset, 0.0))
                        hyListViewSpringAnimation.toValue = NSValue(
                            caTransform3D: CATransform3DIdentity)
                        hyListViewSpringAnimation.isRemovedOnCompletion = true
                        hyListViewSpringAnimation.isAdditive = true
                        hyListViewSpringAnimation.fillMode = CAMediaTimingFillMode.forwards
                        if #available(iOS 15.0, *) {
                            hyListViewSpringAnimation.preferredFrameRateRange = CAFrameRateRange(
                                minimum: Float(UIScreen.main.maximumFramesPerSecond),
                                maximum: Float(UIScreen.main.maximumFramesPerSecond),
                                preferred: Float(UIScreen.main.maximumFramesPerSecond))
                        }

                        let k = Float(animationDurationFactorImpl())
                        var speed: Float = 1.0
                        if k != 0 && k != 1 {
                            speed = Float(1.0) / k
                        }
                        if !duration.isZero {
                            hyListViewSpringAnimation.speed =
                                speed * Float(hyListViewSpringAnimation.duration / duration)
                        }

                        let reverseSpringAnimation = hyListViewMakeSpringAnimation(
                            "sublayerTransform", duration: duration)
                        reverseSpringAnimation.fromValue = NSValue(
                            caTransform3D: CATransform3DMakeTranslation(0.0, offset, 0.0))
                        reverseSpringAnimation.toValue = NSValue(
                            caTransform3D: CATransform3DIdentity)
                        reverseSpringAnimation.isRemovedOnCompletion = true
                        reverseSpringAnimation.isAdditive = true
                        reverseSpringAnimation.fillMode = CAMediaTimingFillMode.forwards

                        reverseSpringAnimation.speed =
                            speed * Float(reverseSpringAnimation.duration / duration)

                        animation = hyListViewSpringAnimation
                        reverseAnimation = reverseSpringAnimation
                    case .customSpring(
                        let duration, let mass, let stiffness, let damping, let initialVelocity):
                        let curve: HYContainedViewLayoutTransitionCurve = .customSpring(
                            mass: mass, stiffness: stiffness, damping: damping,
                            initialVelocity: initialVelocity)
                        animationCurve = curve
                        animationDuration = duration
                        animation = makeCustomSpringSublayerTransformAnimation(
                            layer: self.layer, curve: curve, duration: duration, offset: -offset)
                        reverseAnimation = makeCustomSpringSublayerTransformAnimation(
                            layer: self.layer, curve: curve, duration: duration, offset: offset)
                    case .custom(let duration, let cp1x, let cp1y, let cp2x, let cp2y):
                        animationCurve = .custom(cp1x, cp1y, cp2x, cp2y)
                        animationDuration = duration
                        let basicAnimation = CABasicAnimation(keyPath: "sublayerTransform")
                        basicAnimation.timingFunction = CAMediaTimingFunction(
                            controlPoints: cp1x, cp1y, cp2x, cp2y)
                        basicAnimation.duration = duration * animationDurationFactorImpl()
                        basicAnimation.fromValue = NSValue(
                            caTransform3D: CATransform3DMakeTranslation(0.0, -offset, 0.0))
                        basicAnimation.toValue = NSValue(caTransform3D: CATransform3DIdentity)
                        basicAnimation.isRemovedOnCompletion = true
                        basicAnimation.isAdditive = true
                        if #available(iOS 15.0, *) {
                            basicAnimation.preferredFrameRateRange = CAFrameRateRange(
                                minimum: Float(UIScreen.main.maximumFramesPerSecond),
                                maximum: Float(UIScreen.main.maximumFramesPerSecond),
                                preferred: Float(UIScreen.main.maximumFramesPerSecond))
                        }

                        let reverseBasicAnimation = CABasicAnimation(keyPath: "sublayerTransform")
                        reverseBasicAnimation.timingFunction = CAMediaTimingFunction(
                            controlPoints: cp1x, cp1y, cp2x, cp2y)
                        reverseBasicAnimation.duration = duration * animationDurationFactorImpl()
                        reverseBasicAnimation.fromValue = NSValue(
                            caTransform3D: CATransform3DMakeTranslation(0.0, offset, 0.0))
                        reverseBasicAnimation.toValue = NSValue(
                            caTransform3D: CATransform3DIdentity)
                        reverseBasicAnimation.isRemovedOnCompletion = true
                        reverseBasicAnimation.isAdditive = true
                        if #available(iOS 15.0, *) {
                            reverseBasicAnimation.preferredFrameRateRange = CAFrameRateRange(
                                minimum: Float(UIScreen.main.maximumFramesPerSecond),
                                maximum: Float(UIScreen.main.maximumFramesPerSecond),
                                preferred: Float(UIScreen.main.maximumFramesPerSecond))
                        }

                        animation = basicAnimation
                        reverseAnimation = reverseBasicAnimation
                    case .standard(let duration):
                        if let duration = duration {
                            animationCurve = .easeInOut
                            animationDuration = duration
                            let basicAnimation = CABasicAnimation(keyPath: "sublayerTransform")
                            basicAnimation.timingFunction = CAMediaTimingFunction(
                                name: CAMediaTimingFunctionName.easeInEaseOut)
                            basicAnimation.duration = duration * animationDurationFactorImpl()
                            basicAnimation.fromValue = NSValue(
                                caTransform3D: CATransform3DMakeTranslation(0.0, -offset, 0.0))
                            basicAnimation.toValue = NSValue(caTransform3D: CATransform3DIdentity)
                            basicAnimation.isRemovedOnCompletion = true
                            basicAnimation.isAdditive = true
                            if #available(iOS 15.0, *) {
                                basicAnimation.preferredFrameRateRange = CAFrameRateRange(
                                    minimum: Float(UIScreen.main.maximumFramesPerSecond),
                                    maximum: Float(UIScreen.main.maximumFramesPerSecond),
                                    preferred: Float(UIScreen.main.maximumFramesPerSecond))
                            }

                            let reverseBasicAnimation = CABasicAnimation(
                                keyPath: "sublayerTransform")
                            reverseBasicAnimation.timingFunction = CAMediaTimingFunction(
                                name: CAMediaTimingFunctionName.easeInEaseOut)
                            reverseBasicAnimation.duration =
                                duration * animationDurationFactorImpl()
                            reverseBasicAnimation.fromValue = NSValue(
                                caTransform3D: CATransform3DMakeTranslation(0.0, offset, 0.0))
                            reverseBasicAnimation.toValue = NSValue(
                                caTransform3D: CATransform3DIdentity)
                            reverseBasicAnimation.isRemovedOnCompletion = true
                            reverseBasicAnimation.isAdditive = true
                            if #available(iOS 15.0, *) {
                                reverseBasicAnimation.preferredFrameRateRange = CAFrameRateRange(
                                    minimum: Float(UIScreen.main.maximumFramesPerSecond),
                                    maximum: Float(UIScreen.main.maximumFramesPerSecond),
                                    preferred: Float(UIScreen.main.maximumFramesPerSecond))
                            }

                            animation = basicAnimation
                            reverseAnimation = reverseBasicAnimation
                        } else {
                            animationCurve = .slide
                            animationDuration = duration ?? 0.3

                            let basicAnimation = CABasicAnimation(keyPath: "sublayerTransform")
                            basicAnimation.timingFunction =
                                HYContainedViewLayoutTransitionCurve.slide.mediaTimingFunction
                            basicAnimation.duration =
                                (duration ?? 0.3) * animationDurationFactorImpl()
                            basicAnimation.fromValue = NSValue(
                                caTransform3D: CATransform3DMakeTranslation(0.0, -offset, 0.0))
                            basicAnimation.toValue = NSValue(caTransform3D: CATransform3DIdentity)
                            basicAnimation.isRemovedOnCompletion = true
                            basicAnimation.isAdditive = true
                            if #available(iOS 15.0, *) {
                                basicAnimation.preferredFrameRateRange = CAFrameRateRange(
                                    minimum: Float(UIScreen.main.maximumFramesPerSecond),
                                    maximum: Float(UIScreen.main.maximumFramesPerSecond),
                                    preferred: Float(UIScreen.main.maximumFramesPerSecond))
                            }

                            let reverseBasicAnimation = CABasicAnimation(
                                keyPath: "sublayerTransform")
                            reverseBasicAnimation.timingFunction =
                                HYContainedViewLayoutTransitionCurve.slide.mediaTimingFunction
                            reverseBasicAnimation.duration =
                                (duration ?? 0.3) * animationDurationFactorImpl()
                            reverseBasicAnimation.fromValue = NSValue(
                                caTransform3D: CATransform3DMakeTranslation(0.0, offset, 0.0))
                            reverseBasicAnimation.toValue = NSValue(
                                caTransform3D: CATransform3DIdentity)
                            reverseBasicAnimation.isRemovedOnCompletion = true
                            reverseBasicAnimation.isAdditive = true
                            if #available(iOS 15.0, *) {
                                reverseBasicAnimation.preferredFrameRateRange = CAFrameRateRange(
                                    minimum: Float(UIScreen.main.maximumFramesPerSecond),
                                    maximum: Float(UIScreen.main.maximumFramesPerSecond),
                                    preferred: Float(UIScreen.main.maximumFramesPerSecond))
                            }

                            animation = basicAnimation
                            reverseAnimation = reverseBasicAnimation
                        }
                    }

                    if scrollToItem.displayLink {
                        self.layer.sublayerTransform = CATransform3DMakeTranslation(
                            0.0, -offset, 0.0)
                        let offsetAnimation = HYListViewAnimation(
                            from: -offset, to: 0.0,
                            duration: insertionAnimationDuration * animationDurationFactorImpl(),
                            curve: hyListViewAnimationCurveSystem, beginAt: timestamp,
                            update: { [weak self] progress, currentValue in
                                if let strongSelf = self {
                                    strongSelf.layer.sublayerTransform =
                                        CATransform3DMakeTranslation(0.0, currentValue, 0.0)

                                    if progress == 1.0 {
                                        for itemNode in temporaryPreviousNodes {
                                            itemNode.visibility = .none
                                            itemNode.removeFromSupernode()
                                            itemNode.extractedBackgroundNode?.removeFromSupernode()
                                        }
                                        for headerNode in temporaryHeaderNodes {
                                            headerNode.removeFromSupernode()
                                        }
                                        strongSelf.programmaticScrollChanged?(
                                            .finished(moved: true))
                                        scrollToItem.onAnimationCompleted?(
                                            strongSelf.immediateDisplayedItemRange())
                                        sizeCompletion?()
                                    }
                                }
                            })
                        self.animations.append(offsetAnimation)
                    } else {
                        animation.completion = { [weak self] _ in
                            for itemNode in temporaryPreviousNodes {
                                itemNode.visibility = .none
                                itemNode.removeFromSupernode()
                                itemNode.extractedBackgroundNode?.removeFromSupernode()
                            }
                            for headerNode in temporaryHeaderNodes {
                                headerNode.removeFromSupernode()
                            }
                            self?.programmaticScrollChanged?(.finished(moved: true))
                            if let self {
                                scrollToItem.onAnimationCompleted?(
                                    self.immediateDisplayedItemRange())
                            }
                            sizeCompletion?()
                        }
                        self.layer.add(
                            animation, forKey: "animation-\(self.takeNextAnimationId()))")
                    }

                    self.didScrollWithOffset?(
                        -offset, .animated(duration: animationDuration, curve: animationCurve), nil,
                        self.isTrackingOrDecelerating)
                    if let verticalScrollIndicator = self.verticalScrollIndicator {
                        verticalScrollIndicator.layer.add(reverseAnimation, forKey: nil)
                    }
                }
            }

            self.updateItemNodesVisibilities(onlyPositive: deferredUpdateVisible)

            self.updateScroller(transition: headerNodesTransition.0)

            if let topItemOverscrollBackground = self.topItemOverscrollBackground {
                headerNodesTransition.0.animatePositionAdditive(
                    node: topItemOverscrollBackground,
                    offset: CGPoint(x: 0.0, y: -headerNodesTransition.2))
            }

            applyHeaderNodesFullTransition()

            self.setNeedsAnimations()

            self.updateVisibleContentOffset(transition: offsetTransition)

            completion()
        } else {
            self.updateItemHeaders(
                leftInset: listInsets.left, rightInset: listInsets.right,
                synchronousLoad: synchronousLoads, transition: headerNodesTransition,
                animateInsertion: animated || !requestItemInsertionAnimationsIndices.isEmpty,
                animateFullTransition: animateFullTransition)
            self.updateItemNodesVisibilities(onlyPositive: deferredUpdateVisible)
            self.onContentsUpdated?(headerNodesTransition.0)

            applyHeaderNodesFullTransition()

            if animated {
                self.setNeedsAnimations()
            }

            self.updateScroller(transition: headerNodesTransition.0)

            if let topItemOverscrollBackground = self.topItemOverscrollBackground {
                headerNodesTransition.0.animatePositionAdditive(
                    node: topItemOverscrollBackground,
                    offset: CGPoint(x: 0.0, y: -headerNodesTransition.2))
            }

            if !self.useMainQueueTransactions {
                self.updateVisibleContentOffset(transition: offsetTransition)
            }

            completion()

            if self.useMainQueueTransactions {
                self.updateVisibleContentOffset(transition: offsetTransition)
            }
        }
        if !didScheduleSizeAnimation {
            if let selectionHeightAnimations,
                let completion = updateSizeAndInsets?.onAnimationCompleted
            {
                selectionHeightAnimations.notify(queue: .main, execute: completion)
            } else {
                updateSizeAndInsets?.onAnimationCompleted?()
            }
        }
        if !didScheduleScrollAnimation {
            if preparesAnimatedScroll { self.programmaticScrollChanged?(.finished(moved: false)) }
            scrollToItem?.onAnimationCompleted?(self.immediateDisplayedItemRange())
        }
    }

    private func debugCheckMonotonity() {
        if self.debugInfo {
            var previousMaxY: CGFloat?
            for node in self.itemNodes {
                if let previousMaxY = previousMaxY,
                    abs(previousMaxY - node.apparentFrame.minY) > CGFloat.ulpOfOne
                {
                    hyListTrace("monotonity violated")
                    break
                }
                previousMaxY = node.apparentFrame.maxY
            }
        }
    }

    private func removeItemNodeAtIndex(_ index: Int, animateFullTransition: Bool) {
        let node = self.itemNodes[index]
        self.itemNodes.remove(at: index)

        if animateFullTransition {
            node.layer.hyListViewAnimateAlpha(
                from: 1.0, to: 0.0, duration: 0.1, removeOnCompletion: false,
                completion: { [weak node] _ in
                    guard let node else {
                        return
                    }
                    node.visibility = .none
                    node.removeFromSupernode()
                    node.extractedBackgroundNode?.removeFromSupernode()
                    node.accessoryItemNode?.removeFromSupernode()
                    node.setAccessoryItemNode(
                        nil, leftInset: self.insets.left, rightInset: self.insets.right)
                    node.headerAccessoryItemNode?.removeFromSupernode()
                    node.headerAccessoryItemNode = nil
                })
            node.layer.hyListViewAnimateScale(
                from: 1.0, to: 0.001, duration: 0.3, timingFunction: hyCAMediaTimingFunctionSpring,
                removeOnCompletion: false)
        } else {
            node.visibility = .none
            node.removeFromSupernode()
            node.extractedBackgroundNode?.removeFromSupernode()
            node.accessoryItemNode?.removeFromSupernode()
            node.setAccessoryItemNode(
                nil, leftInset: self.insets.left, rightInset: self.insets.right)
            node.headerAccessoryItemNode?.removeFromSupernode()
            node.headerAccessoryItemNode = nil
        }
    }

    private var nextHeaderSpaceAffinity: Int = 0

    private func assignHeaderSpaceAffinities() {
        var nextTempAffinity = 0

        var existingAffinityIdByAffinity: [Int: Int] = [:]

        for i in 0..<self.itemNodes.count {
            let currentItemNode = self.itemNodes[i]

            if let currentItemHeaders = currentItemNode.headers() {
                currentHeadersLoop: for currentHeader in currentItemHeaders {
                    let currentId = currentHeader.id
                    if let currentAffinity = currentItemNode.tempHeaderSpaceAffinities[currentId] {
                        if let existingAffinity = currentItemNode.headerSpaceAffinities[currentId] {
                            // 已随收拢退场的头像不替换下方头像的身份。
                            let id = VisibleHeaderNodeId(id: currentId, affinity: existingAffinity)
                            if self.itemHeaderNodes[id]?.isFadingForDeletionMerge == true,
                                existingAffinityIdByAffinity[currentAffinity] != nil
                            {
                                continue currentHeadersLoop
                            }
                            existingAffinityIdByAffinity[currentAffinity] = existingAffinity
                        }

                        continue currentHeadersLoop
                    }

                    let currentAffinity = nextTempAffinity
                    nextTempAffinity += 1

                    currentItemNode.tempHeaderSpaceAffinities[currentId] = currentAffinity

                    if let existingAffinity = currentItemNode.headerSpaceAffinities[currentId] {
                        existingAffinityIdByAffinity[currentAffinity] = existingAffinity
                    }

                    groupSearch: for nextIndex in (i + 1)..<self.itemNodes.count {
                        let nextItemNode = self.itemNodes[nextIndex]

                        var containsSameHeader = false
                        if let nextHeaders = nextItemNode.headers() {
                            nextHeaderSearch: for nextHeader in nextHeaders {
                                if nextHeader.id == currentId
                                    && nextHeader.combinesWith(other: currentHeader)
                                {
                                    containsSameHeader = true
                                    break nextHeaderSearch
                                }
                            }
                        }

                        if containsSameHeader {
                            nextItemNode.tempHeaderSpaceAffinities[currentId] = currentAffinity
                        } else {
                            break groupSearch
                        }
                    }
                }
            }
        }

        for i in 0..<self.itemNodes.count {
            let itemNode = self.itemNodes[i]
            for (headerId, tempAffinity) in itemNode.tempHeaderSpaceAffinities {
                let affinity: Int
                if let existing = existingAffinityIdByAffinity[tempAffinity] {
                    affinity = existing
                } else {
                    affinity = self.nextHeaderSpaceAffinity
                    existingAffinityIdByAffinity[tempAffinity] = affinity
                    self.nextHeaderSpaceAffinity += 1
                }

                itemNode.headerSpaceAffinities[headerId] = affinity
                itemNode.tempHeaderSpaceAffinities = [:]
            }
        }
    }

    /// 根据删行占位的实际高度计算即将并入下方分组的头像透明度，供当前 Header 布局提交。
    private func avatarMergeOpacities() -> [VisibleHeaderNodeId: CGFloat] {
        // 每个退场头像的透明度按其旧分组身份保存。
        var opacities: [VisibleHeaderNodeId: CGFloat] = [:]
        // 倒序列表中，视觉上方的行位于占位之后。
        var lowerRow: HYListViewItemNode?
        // 相邻删行的剩余高度及收拢起始高度。
        var remainingHeight: CGFloat?
        var initialHeight: CGFloat = 0
        for row in self.itemNodes {
            if row.index == nil {
                remainingHeight = (remainingHeight ?? 0) + max(0, row.apparentHeight)
                if let animation = row.animationForKey("apparentHeight"),
                    let height = animation.from as? CGFloat
                {
                    initialHeight += height
                }
                continue
            }
            if let remainingHeight, initialHeight > 0 || remainingHeight <= CGFloat.ulpOfOne,
                let lowerRow, let upperHeaders = row.headers()
            {
                for header in upperHeaders {
                    guard let upperAffinity = row.headerSpaceAffinities[header.id],
                        let lowerAffinity = lowerRow.headerSpaceAffinities[header.id],
                        upperAffinity != lowerAffinity
                    else { continue }
                    let id = VisibleHeaderNodeId(id: header.id, affinity: upperAffinity)
                    let lowerID = VisibleHeaderNodeId(id: header.id, affinity: lowerAffinity)
                    guard self.itemHeaderNodes[id]?.animatesMergeDuringDeletion == true,
                        let lowerHeader = self.itemHeaderNodes[lowerID]?.item,
                        header.combinesWith(other: lowerHeader)
                    else { continue }
                    // 最后一个头像高度内随消息收拢淡出，长删除区域的头像先保持可见。
                    let fadeDistance = min(initialHeight, header.height)
                    let progress = fadeDistance > 0 ? 1 - min(1, remainingHeight / fadeDistance) : 1
                    opacities[id] = 1 - hyListViewAnimationCurveEaseIn(progress)
                }
            }
            lowerRow = row
            remainingHeight = nil
            initialHeight = 0
        }
        return opacities
    }

    private func updateItemHeaders(
        leftInset: CGFloat, rightInset: CGFloat, synchronousLoad: Bool,
        transition: (HYContainedViewLayoutTransition, Bool, CGFloat) = (.immediate, false, 0.0),
        animateInsertion: Bool = false, animateFullTransition: Bool = false
    ) {
        self.assignHeaderSpaceAffinities()

        // 位移和透明度都用当前列表几何，分组完成时直接显示合并后的头像。
        let mergeOpacities = self.rotated ? self.avatarMergeOpacities() : [:]
        let upperDisplayBound = self.headerInsets.top
        let lowerDisplayBound = self.visibleSize.height - self.insets.bottom
        var visibleHeaderNodes: [VisibleHeaderNodeId] = []

        let flashing = self.headerItemsAreFlashing()

        var maxEdgeEffectExtension: CGFloat = 0.0

        func addHeader(
            id: VisibleHeaderNodeId, upperBound: CGFloat, upperIndex: Int, upperBoundEdge: CGFloat,
            lowerBound: CGFloat, lowerIndex: Int, item: HYListViewItemHeader, hasValidNodes: Bool
        ) {
            let itemHeaderHeight: CGFloat = item.height

            var insertItemBelowOtherHeaders = false
            var offsetByHeaderNodeId: HYListViewItemNode.HeaderId?
            var didOffsetByHeaderNode = false

            var headerFrame: CGRect
            let naturalY: CGFloat
            var stickLocationDistanceFactor: CGFloat = 0.0
            var stickLocationDistance: CGFloat
            switch item.stickDirection {
            case .top:
                naturalY = lowerBound
                if item.isSticky {
                    headerFrame = CGRect(
                        origin: CGPoint(
                            x: 0.0,
                            y: min(
                                max(upperDisplayBound, upperBound), lowerBound - itemHeaderHeight)),
                        size: CGSize(width: self.visibleSize.width, height: itemHeaderHeight))
                } else {
                    headerFrame = CGRect(
                        origin: CGPoint(x: 0.0, y: min(upperBound, lowerBound - itemHeaderHeight)),
                        size: CGSize(width: self.visibleSize.width, height: itemHeaderHeight))
                }
                stickLocationDistance = headerFrame.minY - upperBound
                stickLocationDistanceFactor = max(
                    0.0, min(1.0, stickLocationDistance / itemHeaderHeight))
            case .topEdge:
                naturalY = lowerBound
                headerFrame = CGRect(
                    origin: CGPoint(
                        x: 0.0,
                        y: min(
                            max(upperDisplayBound, upperBoundEdge - itemHeaderHeight),
                            lowerBound - itemHeaderHeight)),
                    size: CGSize(width: self.visibleSize.width, height: itemHeaderHeight))
                stickLocationDistance = headerFrame.minY - upperBoundEdge + itemHeaderHeight
                stickLocationDistanceFactor = max(
                    0.0, min(1.0, stickLocationDistance / itemHeaderHeight))
            case .bottom:
                naturalY = lowerBound
                headerFrame = CGRect(
                    origin: CGPoint(
                        x: 0.0,
                        y: max(upperBound, min(lowerBound, lowerDisplayBound) - itemHeaderHeight)),
                    size: CGSize(width: self.visibleSize.width, height: itemHeaderHeight))
                stickLocationDistance = lowerBound - headerFrame.maxY
                stickLocationDistanceFactor = max(
                    0.0, min(1.0, stickLocationDistance / itemHeaderHeight))

                if let stackingId = item.stackingId {
                    insertItemBelowOtherHeaders = true

                    var naturalHeaderY = naturalY - itemHeaderHeight
                    do {
                        for (otherId, otherNode) in self.itemHeaderNodes {
                            if otherId.id.space == stackingId.space {
                                if !visibleHeaderNodes.contains(otherId) {
                                    continue
                                }
                                if let otherNaturalOriginY = otherNode.naturalOriginY,
                                    otherNaturalOriginY == naturalY
                                {
                                    // 同一条消息同时开始日期和话题时，从日期行自然摆放的位置算起。
                                    // 两行高度可能不同，日期行多出的留白不属于话题的吸顶位移。
                                    naturalHeaderY =
                                        otherNaturalOriginY - otherNode.bounds.height
                                        - item.stackingDistance
                                    break
                                }
                            }
                        }
                    }

                    if let inset = item.fixedStackingInset {
                        // 正文按消息分组摆放，吸顶使用固定位置，分组结束时随消息从日期后方推出。
                        headerFrame.origin.y = max(
                            upperBound, min(naturalHeaderY, lowerDisplayBound - inset))
                    } else {
                        for _ in 0..<2 {
                            var mostOverlap: (CGRect, CGFloat, HYListViewItemHeaderNode)?
                            for (otherId, otherNode) in self.itemHeaderNodes {
                                if otherId.id.space == stackingId.space {
                                    if !visibleHeaderNodes.contains(otherId) {
                                        continue
                                    }
                                    if headerFrame.intersects(otherNode.frame) {
                                        let intersectionHeight = headerFrame.intersection(
                                            otherNode.frame
                                        ).height
                                        if intersectionHeight > 0.0 {
                                            if let (currentOverlapFrame, _, _) = mostOverlap {
                                                if headerFrame.minY < currentOverlapFrame.minY {
                                                    mostOverlap = (
                                                        otherNode.frame, intersectionHeight,
                                                        otherNode
                                                    )
                                                }
                                            } else {
                                                mostOverlap = (
                                                    otherNode.frame, intersectionHeight, otherNode
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                            if let (mostOverlap, _, otherNode) = mostOverlap {
                                let originalY = headerFrame.origin.y
                                headerFrame.origin.y = min(
                                    headerFrame.origin.y, mostOverlap.minY - item.stackingDistance)
                                headerFrame.origin.y = max(upperBound, headerFrame.origin.y)
                                offsetByHeaderNodeId = otherNode.item?.id
                                didOffsetByHeaderNode = originalY != headerFrame.origin.y
                            }
                        }
                    }

                    stickLocationDistance = naturalHeaderY - headerFrame.minY
                    stickLocationDistanceFactor = max(
                        0.0, min(1.0, stickLocationDistance / itemHeaderHeight))
                }
            }

            visibleHeaderNodes.append(id)

            let initialHeaderNodeAlpha = self.itemHeaderNodesAlpha
            let headerNode: HYListViewItemHeaderNode
            if let current = self.itemHeaderNodes[id] {
                headerNode = current
                switch transition.0 {
                case .immediate:
                    let previousFrame = headerNode.frame
                    headerNode.updateFrame(headerFrame, within: self.visibleSize)
                    if headerNode.offsetByHeaderNodeId != nil && offsetByHeaderNodeId != nil
                        && headerNode.offsetByHeaderNodeId != offsetByHeaderNodeId
                    {
                        let _ = didOffsetByHeaderNode
                        if !previousFrame.isEmpty {
                            HYContainedViewLayoutTransition.animated(duration: 0.35, curve: .spring)
                                .animatePositionAdditive(
                                    node: headerNode,
                                    offset: CGPoint(
                                        x: 0.0, y: previousFrame.minY - headerFrame.minY))
                        }
                    }
                case .animated(let duration, let curve):
                    let previousFrame = headerNode.frame
                    headerNode.updateFrame(headerFrame, within: self.visibleSize)
                    var offsetY = headerFrame.minY - previousFrame.minY + transition.2
                    var offsetX: CGFloat = 0.0
                    if headerNode.isRotated {
                        offsetY = -offsetY
                        // 外框随事务一起变宽时，头像的横坐标已随页面移动，无需叠加宽度差。
                        if !self.synchronizesFrameWithLayout {
                            offsetX = headerFrame.width - previousFrame.width
                        }
                    }
                    let offset = CGPoint(x: offsetX, y: offsetY)
                    switch curve {
                    case .linear:
                        headerNode.layer.hyListViewAnimateBoundsOriginAdditive(
                            from: offset, to: CGPoint(), duration: duration,
                            mediaTimingFunction: CAMediaTimingFunction(
                                name: CAMediaTimingFunctionName.linear))
                    case .spring, .customSpring:
                        transition.0.animateOffsetAdditive(node: headerNode, offset: offset)
                    case .custom(let p1, let p2, let p3, let p4):
                        headerNode.layer.hyListViewAnimateBoundsOriginAdditive(
                            from: offset, to: CGPoint(), duration: duration,
                            mediaTimingFunction: CAMediaTimingFunction(
                                controlPoints: p1, p2, p3, p4))
                    case .easeInOut:
                        if transition.1 {
                            headerNode.layer.hyListViewAnimateBoundsOriginAdditive(
                                from: offset, to: CGPoint(), duration: duration,
                                mediaTimingFunction: HYContainedViewLayoutTransitionCurve.slide
                                    .mediaTimingFunction)
                        } else {
                            headerNode.layer.hyListViewAnimateBoundsOriginAdditive(
                                from: offset, to: CGPoint(), duration: duration,
                                mediaTimingFunction: CAMediaTimingFunction(
                                    name: CAMediaTimingFunctionName.easeInEaseOut))
                        }
                    case .easeIn:
                        if transition.1 {
                            headerNode.layer.hyListViewAnimateBoundsOriginAdditive(
                                from: offset, to: CGPoint(), duration: duration,
                                mediaTimingFunction: HYContainedViewLayoutTransitionCurve.slide
                                    .mediaTimingFunction)
                        } else {
                            headerNode.layer.hyListViewAnimateBoundsOriginAdditive(
                                from: offset, to: CGPoint(), duration: duration,
                                mediaTimingFunction: CAMediaTimingFunction(
                                    name: CAMediaTimingFunctionName.easeIn))
                        }
                    }
                }

                if headerNode.item !== item {
                    item.updateNode(headerNode, previous: nil, next: nil)
                    headerNode.item = item
                }
                headerNode.updateLayoutInternal(
                    size: headerFrame.size, leftInset: leftInset, rightInset: rightInset,
                    transition: animateInsertion ? .immediate : transition.0)
                headerNode.updateInternalStickLocationDistanceFactor(
                    stickLocationDistanceFactor, animated: true)
                headerNode.internalStickLocationDistance = stickLocationDistance
                if !hasValidNodes && !headerNode.alpha.isZero {
                    if animateInsertion {
                        headerNode.animateRemoved(duration: 0.2)
                    }
                } else if hasValidNodes && headerNode.alpha.isZero {
                    headerNode.alpha = initialHeaderNodeAlpha
                    if animateInsertion {
                        headerNode.animateAdded(duration: 0.2)
                    }
                }
                headerNode.updateStickDistanceFactor(
                    stickLocationDistanceFactor, distance: stickLocationDistance,
                    transition: transition.0)
            } else {
                headerNode = item.node(synchronousLoad: synchronousLoad)
                headerNode.alpha = initialHeaderNodeAlpha
                if headerNode.item !== item {
                    item.updateNode(headerNode, previous: nil, next: nil)
                    headerNode.item = item
                }
                headerNode.updateFlashingOnScrolling(flashing, animated: false)
                headerNode.frame = headerFrame
                headerNode.updateLayoutInternal(
                    size: headerFrame.size, leftInset: leftInset, rightInset: rightInset,
                    transition: .immediate)
                headerNode.updateInternalStickLocationDistanceFactor(
                    stickLocationDistanceFactor, animated: false)
                self.itemHeaderNodes[id] = headerNode
                if insertItemBelowOtherHeaders {
                    var lowestHeaderNode: ASDisplayNode?
                    var lowestHeaderNodeIndex: Int?
                    for (_, headerNode) in self.itemHeaderNodes {
                        if let index = self.view.subviews.firstIndex(of: headerNode.view) {
                            if lowestHeaderNodeIndex == nil || index < lowestHeaderNodeIndex! {
                                lowestHeaderNodeIndex = index
                                lowestHeaderNode = headerNode
                            }
                        }
                    }
                    if let lowestHeaderNode {
                        self.insertSubnode(headerNode, belowSubnode: lowestHeaderNode)
                    } else if let verticalScrollIndicator = self.verticalScrollIndicator {
                        self.insertSubnode(headerNode, belowSubnode: verticalScrollIndicator)
                    } else {
                        self.addSubnode(headerNode)
                    }
                } else if let verticalScrollIndicator = self.verticalScrollIndicator {
                    self.insertSubnode(headerNode, belowSubnode: verticalScrollIndicator)
                } else {
                    self.addSubnode(headerNode)
                }
                if animateInsertion {
                    headerNode.alpha = initialHeaderNodeAlpha
                    headerNode.animateAdded(duration: 0.2)
                }
                headerNode.updateStickDistanceFactor(
                    stickLocationDistanceFactor, distance: stickLocationDistance,
                    transition: .immediate)
            }
            if headerNode.animatesMergeDuringDeletion {
                headerNode.updateDeletionMergeOpacity(mergeOpacities[id] ?? 1)
            }

            if headerNode.contributesToEdgeEffect && stickLocationDistance > 0.0 {
                maxEdgeEffectExtension = max(
                    maxEdgeEffectExtension, upperDisplayBound + headerFrame.height + 8.0)
            }

            headerNode.offsetByHeaderNodeId = offsetByHeaderNodeId
            headerNode.naturalOriginY = naturalY
            var maxIntersectionHeight: (CGFloat, Int)?
            for i in upperIndex...lowerIndex {
                let itemNode = self.itemNodes[i]
                let itemNodeFrame = itemNode.apparentFrame
                let intersectionHeight: CGFloat = itemNodeFrame.intersection(headerFrame).height

                if let (currentMaxIntersectionHeight, _) = maxIntersectionHeight {
                    if currentMaxIntersectionHeight < intersectionHeight {
                        maxIntersectionHeight = (intersectionHeight, i)
                    }
                } else {
                    maxIntersectionHeight = (intersectionHeight, i)
                }
            }
            if let (_, i) = maxIntersectionHeight {
                let itemNode = self.itemNodes[i]
                let itemNodeFrame = itemNode.apparentFrame

                if itemNodeFrame.intersects(headerFrame) {
                    var updated = false
                    if let previousItemNode = headerNode.attachedToItemNode {
                        if previousItemNode !== itemNode {
                            previousItemNode.attachedHeaderNodes.removeAll(where: {
                                $0 === headerNode
                            })
                            updated = true
                        }
                    } else {
                        updated = true
                    }
                    if updated {
                        headerNode.attachedToItemNode = itemNode
                        itemNode.attachedHeaderNodes.append(headerNode)
                        itemNode.attachedHeaderNodesUpdated()
                    }
                }
            } else {
                if let previousItemNode = headerNode.attachedToItemNode {
                    previousItemNode.attachedHeaderNodes.removeAll(where: { $0 === headerNode })
                    headerNode.attachedToItemNode = nil
                }
            }
        }

        var previousHeaderBySpace:
            [AnyHashable: (
                id: VisibleHeaderNodeId, upperBound: CGFloat, upperBoundIndex: Int,
                upperBoundEdge: CGFloat, lowerBound: CGFloat, lowerBoundIndex: Int,
                item: HYListViewItemHeader, hasValidNodes: Bool
            )] = [:]

        for phase in 0..<2 {
            for i in 0..<self.itemNodes.count {
                let itemNode = self.itemNodes[i]
                let itemFrame = itemNode.apparentFrame
                let itemTopInset = itemNode.insets.top
                var validItemHeaderSpaces: [AnyHashable] = []
                if let itemHeaders = itemNode.headers() {
                    outerItemHeaders: for itemHeader in itemHeaders {
                        if phase == 0 {
                            if itemHeader.stackingId != nil {
                                continue outerItemHeaders
                            }
                        } else {
                            if itemHeader.stackingId == nil {
                                continue outerItemHeaders
                            }
                        }

                        guard let affinity = itemNode.headerSpaceAffinities[itemHeader.id] else {
                            assertionFailure()
                            continue
                        }

                        let headerId = VisibleHeaderNodeId(id: itemHeader.id, affinity: affinity)

                        validItemHeaderSpaces.append(itemHeader.id.space)

                        var itemMaxY: CGFloat
                        if itemHeader.stickOverInsets {
                            itemMaxY = itemFrame.maxY
                        } else {
                            itemMaxY =
                                itemFrame.maxY
                                - (self.rotated ? itemNode.insets.top : itemNode.insets.bottom)
                        }

                        if let (
                            previousHeaderId, previousUpperBound, previousUpperIndex,
                            previousUpperBoundEdge, previousLowerBound, previousLowerIndex,
                            previousHeaderItem, hasValidNodes
                        ) = previousHeaderBySpace[itemHeader.id.space] {
                            if previousHeaderId == headerId {
                                previousHeaderBySpace[itemHeader.id.space] = (
                                    previousHeaderId, previousUpperBound, previousUpperIndex,
                                    previousUpperBoundEdge, itemMaxY, i, previousHeaderItem,
                                    hasValidNodes || itemNode.index != nil
                                )
                            } else {
                                addHeader(
                                    id: previousHeaderId, upperBound: previousUpperBound,
                                    upperIndex: previousUpperIndex,
                                    upperBoundEdge: previousUpperBoundEdge,
                                    lowerBound: previousLowerBound, lowerIndex: previousLowerIndex,
                                    item: previousHeaderItem, hasValidNodes: hasValidNodes)

                                previousHeaderBySpace[itemHeader.id.space] = (
                                    headerId, itemFrame.minY, i, itemFrame.minY + itemTopInset,
                                    itemMaxY, i, itemHeader, itemNode.index != nil
                                )
                            }
                        } else {
                            previousHeaderBySpace[itemHeader.id.space] = (
                                headerId, itemFrame.minY, i, itemFrame.minY + itemTopInset,
                                itemMaxY, i, itemHeader, itemNode.index != nil
                            )
                        }
                    }
                }

                for (space, previousHeader) in previousHeaderBySpace {
                    if validItemHeaderSpaces.contains(space) {
                        continue
                    }

                    let (
                        previousHeaderId, previousUpperBound, previousUpperIndex,
                        previousUpperBoundEdge, previousLowerBound, previousLowerIndex,
                        previousHeaderItem, hasValidNodes
                    ) = previousHeader

                    addHeader(
                        id: previousHeaderId, upperBound: previousUpperBound,
                        upperIndex: previousUpperIndex, upperBoundEdge: previousUpperBoundEdge,
                        lowerBound: previousLowerBound, lowerIndex: previousLowerIndex,
                        item: previousHeaderItem, hasValidNodes: hasValidNodes)

                    previousHeaderBySpace.removeValue(forKey: space)
                }
            }
        }

        for (space, previousHeader) in previousHeaderBySpace {
            let (
                previousHeaderId, previousUpperBound, previousUpperIndex, previousUpperBoundEdge,
                previousLowerBound, previousLowerIndex, previousHeaderItem, hasValidNodes
            ) = previousHeader

            addHeader(
                id: previousHeaderId, upperBound: previousUpperBound,
                upperIndex: previousUpperIndex, upperBoundEdge: previousUpperBoundEdge,
                lowerBound: previousLowerBound, lowerIndex: previousLowerIndex,
                item: previousHeaderItem, hasValidNodes: hasValidNodes)

            previousHeaderBySpace.removeValue(forKey: space)
        }

        let currentIds = Set(self.itemHeaderNodes.keys)
        for id in currentIds.subtracting(Set(visibleHeaderNodes)) {
            if let headerNode = self.itemHeaderNodes.removeValue(forKey: id) {
                if headerNode.animatesMergeDuringDeletion, let row = headerNode.attachedToItemNode {
                    row.attachedHeaderNodes.removeAll { $0 === headerNode }
                    headerNode.attachedToItemNode = nil
                }
                if animateFullTransition {
                    headerNode.layer.hyListViewAnimateAlpha(
                        from: 1.0, to: 0.0, duration: 0.1, removeOnCompletion: false,
                        completion: { [weak headerNode] _ in
                            guard let headerNode else {
                                return
                            }
                            headerNode.removeFromSupernode()
                        })
                    headerNode.layer.hyListViewAnimateScale(
                        from: 1.0, to: 0.001, duration: 0.3,
                        timingFunction: hyCAMediaTimingFunctionSpring, removeOnCompletion: false)
                } else {
                    headerNode.removeFromSupernode()
                }
            }
        }

        if self.edgeEffectExtension != maxEdgeEffectExtension {
            self.edgeEffectExtension = maxEdgeEffectExtension
            self.onEdgeEffectExtensionUpdated?(transition.0)
        }
    }

    private func updateItemNodesVisibilities(onlyPositive: Bool, scrolling: Bool = false) {
        let insets: UIEdgeInsets = self.visualInsets ?? self.insets
        let visibilityRect = CGRect(
            origin: CGPoint(x: 0.0, y: insets.top),
            size: CGSize(
                width: self.visibleSize.width,
                height: self.visibleSize.height - insets.top - insets.bottom))
        for itemNode in self.itemNodes {
            let itemFrame = itemNode.apparentFrame
            var visibility: HYListViewItemNodeVisibility = .none
            if visibilityRect.intersects(itemFrame) {
                let itemContentFrame = itemNode.apparentContentFrame
                let intersection = itemContentFrame.intersection(visibilityRect)
                let fraction = intersection.height / itemContentFrame.height

                let subRect = visibilityRect.intersection(itemFrame).offsetBy(
                    dx: 0.0, dy: -itemFrame.minY)

                visibility = .visible(fraction, subRect)
            }
            var updateVisibility = false
            if !onlyPositive {
                updateVisibility = true
            }
            if case .visible = visibility {
                updateVisibility = true
            }
            if updateVisibility {
                if visibility != itemNode.visibility {
                    itemNode.visibility = visibility
                }
            }
        }
        onViewportUpdated?(!scrolling)
    }

    private func updateAccessoryNodes(
        transition: HYContainedViewLayoutTransition, synchronous: Bool, currentTimestamp: Double,
        leftInset: CGFloat, rightInset: CGFloat
    ) {
        var totalVisibleHeight: CGFloat = 0.0
        var index = -1
        let count = self.itemNodes.count
        for itemNode in self.itemNodes {
            index += 1
            totalVisibleHeight += itemNode.apparentHeight

            guard let itemNodeIndex = itemNode.index else {
                continue
            }

            if let accessoryItem = self.items[itemNodeIndex].accessoryItem {
                let previousItem: HYListViewItem? =
                    itemNodeIndex == 0 ? nil : self.items[itemNodeIndex - 1]
                let previousAccessoryItem = previousItem?.accessoryItem

                if previousAccessoryItem == nil
                    || !previousAccessoryItem!.isEqualToItem(accessoryItem)
                {
                    if itemNode.accessoryItemNode == nil {
                        var didStealAccessoryNode = false
                        if index != count - 1 {
                            for i in index + 1..<count {
                                let nextItemNode = self.itemNodes[i]
                                if let nextItemNodeIndex = nextItemNode.index {
                                    let nextItem = self.items[nextItemNodeIndex]
                                    if let nextAccessoryItem = nextItem.accessoryItem,
                                        nextAccessoryItem.isEqualToItem(accessoryItem)
                                    {
                                        if let nextAccessoryItemNode = nextItemNode
                                            .accessoryItemNode
                                        {
                                            didStealAccessoryNode = true

                                            var previousAccessoryItemNodeOrigin =
                                                nextAccessoryItemNode.frame.origin
                                            let previousParentOrigin = nextItemNode.frame.origin
                                            previousAccessoryItemNodeOrigin.x +=
                                                previousParentOrigin.x
                                            previousAccessoryItemNodeOrigin.y +=
                                                previousParentOrigin.y
                                            previousAccessoryItemNodeOrigin.y -=
                                                nextItemNode.bounds.origin.y
                                            previousAccessoryItemNodeOrigin.y -=
                                                nextAccessoryItemNode.transitionOffset.y
                                            nextAccessoryItemNode.transitionOffset = CGPoint()

                                            nextAccessoryItemNode.removeFromSupernode()
                                            itemNode.addAccessoryItemNode(nextAccessoryItemNode)

                                            itemNode.setAccessoryItemNode(
                                                nextAccessoryItemNode, leftInset: leftInset,
                                                rightInset: rightInset)
                                            self.itemNodes[i].setAccessoryItemNode(
                                                nil, leftInset: leftInset, rightInset: rightInset)

                                            var updatedAccessoryItemNodeOrigin =
                                                nextAccessoryItemNode.frame.origin
                                            let updatedParentOrigin = itemNode.apparentFrame.origin
                                            updatedAccessoryItemNodeOrigin.x +=
                                                updatedParentOrigin.x
                                            updatedAccessoryItemNodeOrigin.y +=
                                                updatedParentOrigin.y
                                            updatedAccessoryItemNodeOrigin.y -=
                                                itemNode.bounds.origin.y

                                            let deltaHeight =
                                                itemNode.frame.size.height
                                                - nextItemNode.frame.size.height
                                            nextAccessoryItemNode.animateTransitionOffset(
                                                CGPoint(
                                                    x: 0.0,
                                                    y: updatedAccessoryItemNodeOrigin.y
                                                        - previousAccessoryItemNodeOrigin.y
                                                        - deltaHeight), beginAt: currentTimestamp,
                                                duration: insertionAnimationDuration
                                                    * animationDurationFactorImpl(),
                                                curve: hyListViewAnimationCurveSystem)

                                        }
                                    } else {
                                        break
                                    }
                                }
                            }
                        }

                        if !didStealAccessoryNode {
                            let accessoryNode = accessoryItem.node(synchronous: synchronous)
                            itemNode.addAccessoryItemNode(accessoryNode)
                            itemNode.setAccessoryItemNode(
                                accessoryNode, leftInset: leftInset, rightInset: rightInset)
                        }
                    }
                } else {
                    itemNode.accessoryItemNode?.removeFromSupernode()
                    itemNode.setAccessoryItemNode(nil, leftInset: leftInset, rightInset: rightInset)
                }
            }

            if let headerAccessoryItem = self.items[itemNodeIndex].headerAccessoryItem {
                let previousItem: HYListViewItem? =
                    itemNodeIndex == 0 ? nil : self.items[itemNodeIndex - 1]
                let previousHeaderAccessoryItem = previousItem?.headerAccessoryItem

                if previousHeaderAccessoryItem == nil
                    || !previousHeaderAccessoryItem!.isEqualToItem(headerAccessoryItem)
                {
                    if itemNode.headerAccessoryItemNode == nil {
                        var didStealHeaderAccessoryNode = false
                        if index != count - 1 {
                            for i in index + 1..<count {
                                let nextItemNode = self.itemNodes[i]
                                if let nextItemNodeIndex = nextItemNode.index {
                                    let nextItem = self.items[nextItemNodeIndex]
                                    if let nextHeaderAccessoryItem = nextItem.headerAccessoryItem,
                                        nextHeaderAccessoryItem.isEqualToItem(headerAccessoryItem)
                                    {
                                        if let nextHeaderAccessoryItemNode = nextItemNode
                                            .headerAccessoryItemNode
                                        {
                                            didStealHeaderAccessoryNode = true

                                            var previousHeaderAccessoryItemNodeOrigin =
                                                nextHeaderAccessoryItemNode.frame.origin
                                            let previousParentOrigin = nextItemNode.frame.origin
                                            previousHeaderAccessoryItemNodeOrigin.x +=
                                                previousParentOrigin.x
                                            previousHeaderAccessoryItemNodeOrigin.y +=
                                                previousParentOrigin.y
                                            previousHeaderAccessoryItemNodeOrigin.y -=
                                                nextItemNode.bounds.origin.y
                                            previousHeaderAccessoryItemNodeOrigin.y -=
                                                nextHeaderAccessoryItemNode.transitionOffset.y
                                            nextHeaderAccessoryItemNode.transitionOffset = CGPoint()

                                            nextHeaderAccessoryItemNode.removeFromSupernode()
                                            itemNode.addSubnode(nextHeaderAccessoryItemNode)
                                            itemNode.headerAccessoryItemNode =
                                                nextHeaderAccessoryItemNode
                                            self.itemNodes[i].headerAccessoryItemNode = nil

                                            var updatedHeaderAccessoryItemNodeOrigin =
                                                nextHeaderAccessoryItemNode.frame.origin
                                            let updatedParentOrigin = itemNode.frame.origin
                                            updatedHeaderAccessoryItemNodeOrigin.x +=
                                                updatedParentOrigin.x
                                            updatedHeaderAccessoryItemNodeOrigin.y +=
                                                updatedParentOrigin.y
                                            updatedHeaderAccessoryItemNodeOrigin.y -=
                                                itemNode.bounds.origin.y

                                            let deltaHeight =
                                                itemNode.frame.size.height
                                                - nextItemNode.frame.size.height

                                            nextHeaderAccessoryItemNode.animateTransitionOffset(
                                                CGPoint(
                                                    x: 0.0,
                                                    y: updatedHeaderAccessoryItemNodeOrigin.y
                                                        - previousHeaderAccessoryItemNodeOrigin.y
                                                        - deltaHeight), beginAt: currentTimestamp,
                                                duration: insertionAnimationDuration
                                                    * animationDurationFactorImpl(),
                                                curve: hyListViewAnimationCurveSystem)
                                        }
                                    } else {
                                        break
                                    }
                                }
                            }
                        }

                        if !didStealHeaderAccessoryNode {
                            let headerAccessoryNode = headerAccessoryItem.node(
                                synchronous: synchronous)
                            itemNode.addSubnode(headerAccessoryNode)
                            itemNode.headerAccessoryItemNode = headerAccessoryNode
                        }
                    }
                } else {
                    itemNode.headerAccessoryItemNode?.removeFromSupernode()
                    itemNode.headerAccessoryItemNode = nil
                }
            }
        }

        if let verticalScrollIndicator = self.verticalScrollIndicator {
            var topIndexAndBoundary: (Int, CGFloat, CGFloat)?
            var bottomIndexAndBoundary: (Int, CGFloat, CGFloat)?
            for itemNode in self.itemNodes {
                if itemNode.apparentFrame.maxY >= self.insets.top, let index = itemNode.index {
                    topIndexAndBoundary = (
                        index, itemNode.apparentFrame.minY, itemNode.apparentFrame.height
                    )
                    break
                }
            }
            for itemNode in self.itemNodes.reversed() {
                if itemNode.apparentFrame.minY <= self.visibleSize.height - self.insets.bottom,
                    let index = itemNode.index
                {
                    bottomIndexAndBoundary = (
                        index, itemNode.apparentFrame.maxY, itemNode.apparentFrame.height
                    )
                    break
                }
            }

            var scrollingIndicatorStateValue: ScrollingIndicatorState?
            if let topIndexAndBoundaryValue = topIndexAndBoundary,
                let bottomIndexAndBoundaryValue = bottomIndexAndBoundary
            {
                let scrollingIndicatorState = ScrollingIndicatorState(
                    insets: self.insets,
                    topItem: ScrollingIndicatorState.Item(
                        index: topIndexAndBoundaryValue.0,
                        offset: topIndexAndBoundaryValue.1,
                        height: topIndexAndBoundaryValue.2
                    ),
                    bottomItem: ScrollingIndicatorState.Item(
                        index: bottomIndexAndBoundaryValue.0,
                        offset: bottomIndexAndBoundaryValue.1,
                        height: bottomIndexAndBoundaryValue.2
                    ),
                    itemCount: self.items.count
                )
                scrollingIndicatorStateValue = scrollingIndicatorState

                let averageRangeItemHeight: CGFloat = 44.0

                var upperItemsHeight = floor(
                    averageRangeItemHeight * CGFloat(scrollingIndicatorState.topItem.index))
                var approximateContentHeight =
                    CGFloat(scrollingIndicatorState.itemCount) * averageRangeItemHeight
                if scrollingIndicatorState.topItem.index >= 0
                    && self.items[scrollingIndicatorState.topItem.index].approximateHeight.isZero
                {
                    upperItemsHeight -= averageRangeItemHeight
                    approximateContentHeight -= averageRangeItemHeight
                }

                var convertedTopBoundary: CGFloat
                if scrollingIndicatorState.topItem.offset < self.insets.top {
                    convertedTopBoundary =
                        (scrollingIndicatorState.topItem.offset - scrollingIndicatorState.insets.top)
                        * averageRangeItemHeight / scrollingIndicatorState.topItem.height
                } else {
                    convertedTopBoundary =
                        scrollingIndicatorState.topItem.offset - scrollingIndicatorState.insets.top
                }
                convertedTopBoundary -= upperItemsHeight

                let approximateOffset = -convertedTopBoundary

                var convertedBottomBoundary: CGFloat = 0.0
                if scrollingIndicatorState.bottomItem.offset > self.visibleSize.height
                    - self.insets.bottom
                {
                    convertedBottomBoundary =
                        ((self.visibleSize.height - scrollingIndicatorState.insets.bottom)
                            - scrollingIndicatorState.bottomItem.offset) * averageRangeItemHeight
                        / scrollingIndicatorState.bottomItem.height
                } else {
                    convertedBottomBoundary =
                        (self.visibleSize.height - scrollingIndicatorState.insets.bottom)
                        - scrollingIndicatorState.bottomItem.offset
                }
                convertedBottomBoundary +=
                    CGFloat(scrollingIndicatorState.bottomItem.index + 1) * averageRangeItemHeight

                let approximateVisibleHeight = max(0.0, convertedBottomBoundary - approximateOffset)

                let approximateScrollingProgress =
                    approximateOffset / (approximateContentHeight - approximateVisibleHeight)

                var indicatorSideInset: CGFloat = 3.0
                if self.verticalScrollIndicatorRespectsSideInsets {
                    indicatorSideInset +=
                        self.rotated
                        ? self.scrollIndicatorInsets.left : self.scrollIndicatorInsets.right
                }
                var indicatorTopInset: CGFloat = 3.0
                if self.verticalScrollIndicatorFollowsOverscroll {
                    if scrollingIndicatorState.topItem.index == 0 {
                        indicatorTopInset = max(
                            scrollingIndicatorState.topItem.offset + 3.0 - self.insets.top, 3.0)
                    }
                }
                let indicatorBottomInset: CGFloat = 3.0
                let minIndicatorContentHeight: CGFloat = 12.0
                let minIndicatorHeight: CGFloat = 6.0

                let visibleHeightWithoutIndicatorInsets =
                    self.visibleSize.height - self.scrollIndicatorInsets.top
                    - self.scrollIndicatorInsets.bottom - indicatorTopInset - indicatorBottomInset
                let indicatorHeight: CGFloat
                if approximateContentHeight <= 0 {
                    indicatorHeight = 0.0
                } else {
                    indicatorHeight = max(
                        minIndicatorContentHeight,
                        floor(
                            visibleHeightWithoutIndicatorInsets
                                * (self.visibleSize.height - scrollingIndicatorState.insets.top
                                    - scrollingIndicatorState.insets.bottom)
                                / approximateContentHeight))
                }

                let upperBound = self.scrollIndicatorInsets.top + indicatorTopInset
                let lowerBound =
                    self.visibleSize.height - self.scrollIndicatorInsets.bottom - indicatorTopInset
                    - indicatorBottomInset - indicatorHeight

                let scale = max(1, self.view.traitCollection.displayScale)
                let position =
                    upperBound * (1.0 - approximateScrollingProgress)
                    + lowerBound * approximateScrollingProgress
                let indicatorOffset = ceil(position * scale) / scale

                var indicatorFrame = CGRect(
                    origin: CGPoint(
                        x: self.rotated
                            ? indicatorSideInset
                            : (self.visibleSize.width - 3.0 - indicatorSideInset),
                        y: indicatorOffset), size: CGSize(width: 3.0, height: indicatorHeight))
                if indicatorFrame.minY < self.scrollIndicatorInsets.top + indicatorTopInset {
                    indicatorFrame.size.height -=
                        self.scrollIndicatorInsets.top + indicatorTopInset - indicatorFrame.minY
                    indicatorFrame.origin.y = self.scrollIndicatorInsets.top + indicatorTopInset
                    indicatorFrame.size.height = max(minIndicatorHeight, indicatorFrame.height)
                }
                if indicatorFrame.maxY > self.visibleSize.height
                    - (self.scrollIndicatorInsets.bottom + indicatorTopInset + indicatorBottomInset)
                {
                    indicatorFrame.size.height -=
                        indicatorFrame.maxY
                        - (self.visibleSize.height
                            - (self.scrollIndicatorInsets.bottom + indicatorTopInset))
                    indicatorFrame.size.height = max(minIndicatorHeight, indicatorFrame.height)
                    indicatorFrame.origin.y =
                        self.visibleSize.height
                        - (self.scrollIndicatorInsets.bottom + indicatorBottomInset)
                        - indicatorFrame.height
                }

                if indicatorFrame.origin.y.isNaN {
                    indicatorFrame.origin.y = indicatorTopInset
                }

                if indicatorHeight >= visibleHeightWithoutIndicatorInsets {
                    verticalScrollIndicator.isHidden = true
                    verticalScrollIndicator.frame = indicatorFrame
                } else {
                    if verticalScrollIndicator.isHidden {
                        verticalScrollIndicator.isHidden = false
                        verticalScrollIndicator.frame = indicatorFrame
                    } else {
                        verticalScrollIndicator.frame = indicatorFrame
                    }
                }
            } else {
                verticalScrollIndicator.isHidden = true
            }

            self.updateScrollingIndicator?(scrollingIndicatorStateValue, transition)
        }
    }

    private func enqueueUpdateVisibleItems(synchronous: Bool) {
        if !self.enqueuedUpdateVisibleItems {
            self.enqueuedUpdateVisibleItems = true

            self.transactionQueue.addTransaction({ [weak self] completion in
                if let strongSelf = self {
                    strongSelf.transactionOffset = 0.0
                    strongSelf.updateVisibleItemsTransaction(
                        synchronous: synchronous,
                        completion: {
                            var repeatUpdate = false
                            if let strongSelf = self {
                                repeatUpdate = abs(strongSelf.transactionOffset) > 0.00001
                                strongSelf.transactionOffset = 0.0
                                strongSelf.enqueuedUpdateVisibleItems = false
                            }

                            completion()

                            if repeatUpdate {
                                strongSelf.enqueueUpdateVisibleItems(synchronous: false)
                            }
                        })
                }
            })
        }
    }

    /// 删除占位隔开尚在收拢的消息组。弹簧可能提前采样到零高度，等高度动画结束才合并头像。
    private func canRemoveDisappearingPlaceholder(_ node: HYListViewItemNode) -> Bool {
        node.index == nil && node.apparentHeight <= CGFloat.ulpOfOne
            && node.animationForKey("apparentHeight") == nil
    }

    /// 倒置聊天首屏按整页绘制，导航占位只影响定位和可见判定。历史已到头时保留自然留白。
    private var needsInitialHistoryFill: Bool {
        guard synchronizesFrameWithLayout, rotated, !preloadPages,
            let oldest = itemNodes.last, let index = oldest.index, index < items.count - 1
        else { return false }
        return oldest.apparentFrame.maxY < visibleSize.height
    }

    private func updateVisibleItemsTransaction(synchronous: Bool, completion: @escaping () -> Void)
    {
        if self.items.count == 0 && self.itemNodes.count == 0 {
            completion()
            return
        }
        var i = 0
        while i < self.itemNodes.count {
            let node = self.itemNodes[i]
            if self.canRemoveDisappearingPlaceholder(node) {
                self.removeItemNodeAtIndex(i, animateFullTransition: false)
            } else {
                i += 1
            }
        }

        let state = self.currentState()

        let begin: () -> Void = {
            self.fillMissingNodes(
                synchronous: synchronous, synchronousLoads: false, animated: false,
                customAnimationTransition: nil, inputAnimatedInsertIndices: [],
                insertDirectionHints: [:], inputState: state, inputPreviousNodes: [:],
                inputOperations: []
            ) { state, operations in
                var updatedState = state
                var updatedOperations = operations
                updatedState.removeInvisibleNodes(&updatedOperations)
                let replay = {
                    self.replayOperations(
                        animated: false, hyListViewAnimateAlpha: false, animateCrossfade: false,
                        animateFullTransition: false,
                        customAnimationTransition: nil, synchronous: false, synchronousLoads: false,
                        animateTopItemVerticalOrigin: false,
                        operations: updatedOperations, requestItemInsertionAnimationsIndices: [],
                        scrollToItem: nil, additionalScrollDistance: 0.0,
                        updateSizeAndInsets: nil, stationaryItemIndex: nil, updateOpaqueState: nil,
                        completion: completion)
                }
                if synchronous {
                    replay()
                } else {
                    self.dispatchOnVSync(action: replay)
                }
            }
        }
        if synchronous {
            begin()
        } else {
            self.async {
                begin()
            }
        }
    }

    public func updateVisibleItemRange(force: Bool = false) {
        let currentRange = self.immediateDisplayedItemRange()

        if currentRange != self.internalDisplayedItemRange || force {
            self.displayedItemRange = currentRange
            self.internalDisplayedItemRange = currentRange
            self.displayedItemRangeChanged(currentRange, self.opaqueTransactionState)
        }
    }

    private func immediateDisplayedItemRange() -> HYListViewDisplayedItemRange {
        var loadedRange: HYListViewItemRange?
        var visibleRange: HYListViewVisibleItemRange?
        if self.itemNodes.count != 0 {
            var firstIndex: (nodeIndex: Int, index: Int)?
            var lastIndex: (nodeIndex: Int, index: Int)?

            var i = 0
            while i < self.itemNodes.count {
                if let index = self.itemNodes[i].index {
                    firstIndex = (i, index)
                    break
                }
                i += 1
            }
            i = self.itemNodes.count - 1
            while i >= 0 {
                if let index = self.itemNodes[i].index {
                    lastIndex = (i, index)
                    break
                }
                i -= 1
            }
            if let firstIndex = firstIndex, let lastIndex = lastIndex {
                var firstVisibleIndex: (Int, Bool)?
                for i in firstIndex.nodeIndex...lastIndex.nodeIndex {
                    if let index = self.itemNodes[i].index {
                        let frame = self.itemNodes[i].apparentFrame
                        if frame.maxY >= self.insets.top
                            && frame.minY < self.visibleSize.height + self.insets.bottom
                        {
                            firstVisibleIndex = (index, frame.minY >= self.insets.top - 10.0)
                            break
                        }
                    }
                }

                if let firstVisibleIndex = firstVisibleIndex {
                    var lastVisibleIndex: Int?
                    for i in (firstIndex.nodeIndex...lastIndex.nodeIndex).reversed() {
                        if let index = self.itemNodes[i].index {
                            let frame = self.itemNodes[i].apparentFrame
                            if frame.maxY >= self.insets.top
                                && frame.minY < self.visibleSize.height - self.insets.bottom
                            {
                                lastVisibleIndex = index
                                break
                            }
                        }
                    }

                    if let lastVisibleIndex = lastVisibleIndex {
                        visibleRange = HYListViewVisibleItemRange(
                            firstIndex: firstVisibleIndex.0,
                            firstIndexFullyVisible: firstVisibleIndex.1, lastIndex: lastVisibleIndex
                        )
                    }
                }

                loadedRange = HYListViewItemRange(
                    firstIndex: firstIndex.index, lastIndex: lastIndex.index)
            }
        }

        return HYListViewDisplayedItemRange(loadedRange: loadedRange, visibleRange: visibleRange)
    }

    private func updateAnimations() {
        self.inVSync = true
        let actionsForVSync = self.actionsForVSync
        self.actionsForVSync.removeAll()
        for action in actionsForVSync {
            action()
        }
        self.inVSync = false

        let timestamp: Double = CACurrentMediaTime()

        var continueAnimations = false

        if !self.actionsForVSync.isEmpty {
            continueAnimations = true
        }

        var i = 0
        var animationCount = self.animations.count
        while i < animationCount {
            let animation = self.animations[i]
            animation.applyAt(timestamp)

            if animation.completeAt(timestamp) {
                self.animations.remove(at: i)
                animationCount -= 1
                i -= 1
            } else {
                continueAnimations = true
            }

            i += 1
        }

        var offsetRanges = HYListViewOffsetRanges()

        var scrollingForReorder = false
        if self.autoScrollWhenReordering, let reorderOffset = self.reorderNode?.currentOffset(),
            !self.itemNodes.isEmpty
        {
            let effectiveInsets = self.visualInsets ?? self.insets

            var offset: CGFloat = 6.0
            if let reorderScrollStartTimestamp = self.reorderScrollStartTimestamp,
                reorderScrollStartTimestamp + 2.0 < timestamp
            {
                offset *= 1.5
            }
            if reorderOffset < effectiveInsets.top + 10.0 {
                if self.itemNodes[0].apparentFrame.minY < effectiveInsets.top {
                    continueAnimations = true
                    offsetRanges.offset(
                        HYListViewIndexRange(first: 0, last: Int.max), offset: offset)
                    scrollingForReorder = true
                }
            } else if reorderOffset > self.visibleSize.height - effectiveInsets.bottom - 10.0 {
                if self.itemNodes[self.itemNodes.count - 1].apparentFrame.maxY > self.visibleSize
                    .height - effectiveInsets.bottom
                {
                    continueAnimations = true
                    if self.reorderScrollStartTimestamp == nil {
                        self.reorderScrollStartTimestamp = timestamp
                    }
                    offsetRanges.offset(
                        HYListViewIndexRange(first: 0, last: Int.max), offset: -offset)
                    scrollingForReorder = true
                }
            }
        }
        if scrollingForReorder {
            if self.reorderScrollStartTimestamp == nil {
                self.reorderScrollStartTimestamp = timestamp
            }
        } else {
            self.reorderScrollStartTimestamp = nil
        }

        var requestUpdateVisibleItems = false
        // 末帧也要在占位被移除之前提交，确保合并时延续未退场的头像身份。
        var updatesCollapsingAvatars = false
        var index = 0
        while index < self.itemNodes.count {
            let itemNode = self.itemNodes[index]

            let previousApparentHeight = itemNode.apparentHeight
            var invertOffsetDirection = false
            if itemNode.animate(timestamp: timestamp, invertOffsetDirection: &invertOffsetDirection)
            {
                continueAnimations = true
            }
            let updatedApparentHeight = itemNode.apparentHeight
            let apparentHeightDelta = updatedApparentHeight - previousApparentHeight
            if abs(apparentHeightDelta) > CGFloat.ulpOfOne {
                if itemNode.index == nil { updatesCollapsingAvatars = true }
                itemNode.updateFrame(itemNode.frame, within: self.visibleSize)

                let visualInsets = self.dynamicVisualInsets?() ?? self.visualInsets ?? self.insets

                if itemNode.apparentFrame.maxY <= visualInsets.top {
                    offsetRanges.offset(
                        HYListViewIndexRange(first: 0, last: index), offset: -apparentHeightDelta)
                } else if invertOffsetDirection {
                    if self.scroller.contentOffset.y < 1.0 {

                        var offsetDelta = apparentHeightDelta
                        if offsetDelta < 0.0 {
                            let maxDelta = visualInsets.top - itemNode.apparentFrame.maxY
                            if maxDelta > offsetDelta {
                                let remainingOffset = maxDelta - offsetDelta
                                offsetRanges.offset(
                                    HYListViewIndexRange(first: 0, last: index),
                                    offset: remainingOffset)
                                offsetDelta = maxDelta
                            }
                        }

                        offsetRanges.offset(
                            HYListViewIndexRange(first: index + 1, last: Int.max),
                            offset: offsetDelta)
                    } else {
                        offsetRanges.offset(
                            HYListViewIndexRange(first: 0, last: index),
                            offset: -apparentHeightDelta)
                    }
                } else {
                    var offsetDelta = apparentHeightDelta
                    if offsetDelta < 0.0 {
                        let maxDelta = visualInsets.top - itemNode.apparentFrame.maxY
                        if maxDelta > offsetDelta {
                            let remainingOffset = maxDelta - offsetDelta
                            offsetRanges.offset(
                                HYListViewIndexRange(first: 0, last: index), offset: remainingOffset
                            )
                            offsetDelta = maxDelta
                        }
                    }

                    offsetRanges.offset(
                        HYListViewIndexRange(first: index + 1, last: Int.max), offset: offsetDelta)
                }

                if let accessoryItemNode = itemNode.accessoryItemNode {
                    itemNode.layoutAccessoryItemNode(
                        accessoryItemNode, leftInset: self.insets.left,
                        rightInset: self.insets.right)
                }
            }

            if self.canRemoveDisappearingPlaceholder(itemNode) {
                requestUpdateVisibleItems = true
                updatesCollapsingAvatars = true
            }

            index += 1
        }

        for (_, headerNode) in self.itemHeaderNodes {
            if headerNode.animate(timestamp) {
                continueAnimations = true
            }
        }

        if !offsetRanges.offsets.isEmpty {
            requestUpdateVisibleItems = true
            var index = 0
            for itemNode in self.itemNodes {
                let offset = offsetRanges.offsetForIndex(index)
                if offset != 0.0 {
                    itemNode.updateFrame(
                        itemNode.frame.offsetBy(dx: 0.0, dy: offset), within: self.visibleSize)
                    self.didScrollWithOffset?(
                        -offset, .immediate, itemNode, self.isTrackingOrDecelerating)
                }

                index += 1
            }

            if !self.snapToBounds(
                snapTopItem: false, stackFromBottom: self.stackFromBottom, insetDeltaOffsetFix: 0.0
            ).offset.isZero {
                self.updateVisibleContentOffset(transition: .immediate)
            }
        }

        if updatesCollapsingAvatars, self.rotated,
            self.itemHeaderNodes.values.contains(where: { $0.animatesMergeDuringDeletion })
        {
            self.updateItemHeaders(
                leftInset: self.insets.left, rightInset: self.insets.right, synchronousLoad: false)
        }

        self.debugCheckMonotonity()

        if !continueAnimations {
            self.pauseAnimations()
        }

        if requestUpdateVisibleItems {
            self.enqueueUpdateVisibleItems(synchronous: self.experimentalSnapScrollToPinnedItem)
        }

        if scrollingForReorder {
            if let reorderScrollUpdateTimestamp = self.reorderScrollUpdateTimestamp,
                timestamp < reorderScrollUpdateTimestamp + 0.05
            {
                return
            }
            self.reorderScrollUpdateTimestamp = timestamp
            self.checkItemReordering(force: true)
        }
    }

    override open func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let touchesPosition = touches.first!.location(in: self.view)

        if let index = self.itemIndexAtPoint(touchesPosition) {
            for i in 0..<self.itemNodes.count {
                if self.itemNodes[i].preventsTouchesToOtherItems {
                    if index != self.itemNodes[i].index {
                        self.itemNodes[i].touchesToOtherItemsPrevented()
                        return
                    }
                    break
                }
            }
        }

        let offset = self.visibleContentOffset()
        switch offset {
        case .known(let value) where value <= 10.0:
            self.beganTrackingAtTopOrigin = true
        default:
            self.beganTrackingAtTopOrigin = false
        }

        self.touchesPosition = touchesPosition

        var processSelection = self.allowsItemTouches
        if let itemNodeHitTest = self.itemNodeHitTest, !itemNodeHitTest(touchesPosition) {
            processSelection = false
        }

        if processSelection {
            self.selectionTouchLocation = touches.first!.location(in: self.view)
            self.selectionTouchDelayTimer?.invalidate()
            self.selectionLongTapDelayTimer?.invalidate()
            self.selectionLongTapDelayTimer = nil
            let timer = Foundation.Timer(
                timeInterval: 0.08,
                target: HYListViewTimerProxy { [weak self] in
                    if let strongSelf = self, strongSelf.selectionTouchLocation != nil {
                        strongSelf.clearHighlightAnimated(false)

                        if let index = strongSelf.itemIndexAtPoint(strongSelf.touchesPosition) {
                            var canBeSelectedOrLongTapped = false
                            for itemNode in strongSelf.itemNodes {
                                var canBeSelected = itemNode.canBeSelected
                                if canBeSelected {
                                    if !itemNode.isLayerBacked {
                                        if !itemNode.visibleForSelection(
                                            at: strongSelf.view.convert(
                                                strongSelf.touchesPosition, to: itemNode.view))
                                        {
                                            canBeSelected = false
                                        }
                                    }
                                }
                                if itemNode.index == index
                                    && (strongSelf.items[index].selectable && canBeSelected)
                                    || itemNode.canBeLongTapped
                                {
                                    canBeSelectedOrLongTapped = true
                                }
                            }

                            if canBeSelectedOrLongTapped {
                                strongSelf.highlightedItemIndex = index
                                for itemNode in strongSelf.itemNodes {
                                    let itemPoint = strongSelf.touchesPosition.relativeToItem(
                                        frame: itemNode.frame, boundsOrigin: itemNode.bounds.origin)

                                    var canBeSelected = itemNode.canBeSelected
                                    if canBeSelected {
                                        if !itemNode.isLayerBacked {
                                            if !itemNode.visibleForSelection(at: itemPoint) {
                                                canBeSelected = false
                                            }
                                        }
                                    }

                                    if itemNode.index == index && canBeSelected {
                                        if true {
                                            if !itemNode.isLayerBacked {
                                                strongSelf.reorderItemNodeToFront(itemNode)
                                                for (_, headerNode) in strongSelf.itemHeaderNodes {
                                                    strongSelf.reorderHeaderNodeToFront(headerNode)
                                                }
                                            }
                                            if strongSelf.items[index].selectable {
                                                itemNode.setHighlighted(
                                                    true, at: itemPoint, animated: false)
                                            }

                                            if itemNode.canBeLongTapped {
                                                let timer = Foundation.Timer(
                                                    timeInterval: 0.3,
                                                    target: HYListViewTimerProxy {
                                                        if let strongSelf = self,
                                                            strongSelf.highlightedItemIndex == index
                                                        {
                                                            for itemNode in strongSelf.itemNodes {
                                                                if itemNode.index == index
                                                                    && itemNode.canBeLongTapped
                                                                {
                                                                    itemNode.longTapped()
                                                                    strongSelf
                                                                        .clearHighlightAnimated(
                                                                            true)
                                                                    strongSelf
                                                                        .selectionTouchLocation =
                                                                        nil
                                                                    break
                                                                }
                                                            }
                                                        }
                                                    },
                                                    selector: #selector(
                                                        HYListViewTimerProxy.timerEvent),
                                                    userInfo: nil, repeats: false)
                                                strongSelf.selectionLongTapDelayTimer = timer
                                                RunLoop.main.add(
                                                    timer, forMode: RunLoop.Mode.common)
                                            }
                                        }
                                        break
                                    }
                                }
                            }
                        }
                    }
                }, selector: #selector(HYListViewTimerProxy.timerEvent), userInfo: nil,
                repeats: false)
            self.selectionTouchDelayTimer = timer
            RunLoop.main.add(timer, forMode: RunLoop.Mode.common)
        }
        super.touchesBegan(touches, with: event)

        self.updateScroller(transition: .immediate)
    }

    public func clearHighlightAnimated(_ animated: Bool) {
        if let highlightedItemIndex = self.highlightedItemIndex {
            for itemNode in self.itemNodes {
                if itemNode.index == highlightedItemIndex {
                    itemNode.setHighlighted(false, at: CGPoint(), animated: animated)
                    break
                }
            }
        }
        self.highlightedItemIndex = nil
    }

    public func updateNodeHighlightsAnimated(_ animated: Bool) {
        let transition: HYContainedViewLayoutTransition =
            animated ? .animated(duration: 0.35, curve: .spring) : .immediate
        self.updateOverlayHighlight(transition: transition)
    }

    public func itemIndexAtPoint(_ point: CGPoint) -> Int? {
        var point = point
        if self.useSingleDimensionTouchPoint {
            point.x = 0.0
        }
        for itemNode in self.itemNodes {
            if itemNode.apparentContentFrame.contains(point) {
                return itemNode.index
            }
        }
        return nil
    }

    public func itemNodeAtIndex(_ index: Int) -> HYListViewItemNode? {
        for itemNode in self.itemNodes {
            if itemNode.index == index {
                return itemNode
            }
        }
        return nil
    }

    public func indexOf(itemNode: HYListViewItemNode) -> Int? {
        for listItemNode in self.itemNodes {
            if itemNode === listItemNode {
                return listItemNode.index
            }
        }
        return nil
    }

    public func forEachItemNode(_ f: (ASDisplayNode) -> Void) {
        for itemNode in self.itemNodes {
            if itemNode.index != nil {
                f(itemNode)
            }
        }
    }

    public func forEachRemovedItemNode(_ f: (ASDisplayNode) -> Void) {
        for itemNode in self.itemNodes {
            if itemNode.index == nil {
                f(itemNode)
            }
        }
    }

    public func enumerateItemNodes(_ f: (ASDisplayNode) -> Bool) {
        for itemNode in self.itemNodes {
            if itemNode.index != nil {
                if !f(itemNode) {
                    break
                }
            }
        }
    }

    public func forEachVisibleItemNode(_ f: (ASDisplayNode) -> Void) {
        for itemNode in self.itemNodes {
            if itemNode.index != nil && itemNode.frame.maxY > self.insets.top
                && itemNode.frame.minY < self.visibleSize.height - self.insets.bottom
            {
                f(itemNode)
            }
        }
    }

    /// 启动当前视口内待处理的绘制，再等待这些节点完成，保留离屏节点的常规绘制时序。
    func ensureVisibleItemDrawing() {
        forEachVisibleItemNode { $0.recursivelyEnsureDisplaySynchronously(false) }
        forEachVisibleItemNode { $0.recursivelyEnsureDisplaySynchronously(true) }
    }

    public func forEachItemHeaderNode(_ f: (HYListViewItemHeaderNode) -> Void) {
        for (_, itemNode) in self.itemHeaderNodes {
            f(itemNode)
        }
    }

    public func forEachAccessoryItemNode(_ f: (HYListViewAccessoryItemNode) -> Void) {
        for itemNode in self.itemNodes {
            if let accessoryItemNode = itemNode.accessoryItemNode {
                f(accessoryItemNode)
            }
        }
    }

    public func ensureItemNodeVisible(
        _ node: HYListViewItemNode, animated: Bool = true, overflow: CGFloat = 0.0,
        allowIntersection: Bool = false, atTop: Bool = false,
        curve: HYListViewAnimationCurve = .standard(duration: 0.25)
    ) {
        if let index = node.index {
            if node.apparentHeight > self.visibleSize.height - self.insets.top - self.insets.bottom
            {
                if atTop {
                    if node.frame.maxY > self.visibleSize.height - self.insets.bottom {
                        self.transaction(
                            deleteIndices: [], insertIndicesAndItems: [], updateIndicesAndItems: [],
                            options: HYListViewDeleteAndInsertOptions(),
                            scrollToItem: HYListViewScrollToItem(
                                index: index, position: HYListViewScrollPosition.top(-overflow),
                                animated: animated, curve: curve,
                                directionHint: HYListViewScrollToItemDirectionHint.down),
                            updateSizeAndInsets: nil, stationaryItemRange: nil,
                            updateOpaqueState: nil, completion: { _ in })
                    } else if node.frame.minY < self.insets.top && overflow > 0.0 {
                        self.transaction(
                            deleteIndices: [], insertIndicesAndItems: [], updateIndicesAndItems: [],
                            options: HYListViewDeleteAndInsertOptions(),
                            scrollToItem: HYListViewScrollToItem(
                                index: index, position: HYListViewScrollPosition.top(-overflow),
                                animated: animated, curve: curve,
                                directionHint: HYListViewScrollToItemDirectionHint.up),
                            updateSizeAndInsets: nil, stationaryItemRange: nil,
                            updateOpaqueState: nil, completion: { _ in })
                    }
                } else {
                    if node.frame.maxY > self.visibleSize.height - self.insets.bottom {
                        self.transaction(
                            deleteIndices: [], insertIndicesAndItems: [], updateIndicesAndItems: [],
                            options: HYListViewDeleteAndInsertOptions(),
                            scrollToItem: HYListViewScrollToItem(
                                index: index, position: HYListViewScrollPosition.bottom(-overflow),
                                animated: animated, curve: curve,
                                directionHint: HYListViewScrollToItemDirectionHint.down),
                            updateSizeAndInsets: nil, stationaryItemRange: nil,
                            updateOpaqueState: nil, completion: { _ in })
                    } else if node.frame.minY < self.insets.top && overflow > 0.0 {
                        self.transaction(
                            deleteIndices: [], insertIndicesAndItems: [], updateIndicesAndItems: [],
                            options: HYListViewDeleteAndInsertOptions(),
                            scrollToItem: HYListViewScrollToItem(
                                index: index, position: HYListViewScrollPosition.top(-overflow),
                                animated: animated, curve: curve,
                                directionHint: HYListViewScrollToItemDirectionHint.up),
                            updateSizeAndInsets: nil, stationaryItemRange: nil,
                            updateOpaqueState: nil, completion: { _ in })
                    }
                }
            } else {
                if self.experimentalSnapScrollToItem {
                    self.transaction(
                        deleteIndices: [], insertIndicesAndItems: [], updateIndicesAndItems: [],
                        options: HYListViewDeleteAndInsertOptions(),
                        scrollToItem: HYListViewScrollToItem(
                            index: index, position: HYListViewScrollPosition.visible,
                            animated: animated,
                            curve: HYListViewAnimationCurve.standard(duration: nil),
                            directionHint: HYListViewScrollToItemDirectionHint.up),
                        updateSizeAndInsets: nil, stationaryItemRange: nil, updateOpaqueState: nil,
                        completion: { _ in })
                } else {
                    if node.frame.minY < self.insets.top + overflow {
                        if !allowIntersection || node.frame.maxY < self.insets.top {
                            let position: HYListViewScrollPosition
                            if allowIntersection {
                                position = .center(.top)
                            } else {
                                position = .top(overflow)
                            }
                            self.transaction(
                                deleteIndices: [], insertIndicesAndItems: [],
                                updateIndicesAndItems: [],
                                options: HYListViewDeleteAndInsertOptions(),
                                scrollToItem: HYListViewScrollToItem(
                                    index: index, position: position, animated: animated,
                                    curve: curve,
                                    directionHint: HYListViewScrollToItemDirectionHint.up),
                                updateSizeAndInsets: nil, stationaryItemRange: nil,
                                updateOpaqueState: nil, completion: { _ in })
                        }
                    } else if node.frame.maxY > self.visibleSize.height - self.insets.bottom
                        - overflow
                    {
                        if !allowIntersection
                            || node.frame.minY > self.visibleSize.height - self.insets.bottom
                        {
                            let position: HYListViewScrollPosition
                            if allowIntersection {
                                position = .center(.bottom)
                            } else {
                                position = .bottom(-overflow)
                            }
                            self.transaction(
                                deleteIndices: [], insertIndicesAndItems: [],
                                updateIndicesAndItems: [],
                                options: HYListViewDeleteAndInsertOptions(),
                                scrollToItem: HYListViewScrollToItem(
                                    index: index, position: position, animated: animated,
                                    curve: curve,
                                    directionHint: HYListViewScrollToItemDirectionHint.down),
                                updateSizeAndInsets: nil, stationaryItemRange: nil,
                                updateOpaqueState: nil, completion: { _ in })
                        }
                    }
                }
            }
        }
    }

    public func ensureItemNodeVisibleAtTopInset(_ node: HYListViewItemNode) {
        if let index = node.index {
            if node.frame.minY != self.insets.top {
                self.transaction(
                    deleteIndices: [], insertIndicesAndItems: [], updateIndicesAndItems: [],
                    options: HYListViewDeleteAndInsertOptions(),
                    scrollToItem: HYListViewScrollToItem(
                        index: index, position: HYListViewScrollPosition.top(0.0), animated: true,
                        curve: HYListViewAnimationCurve.standard(duration: 0.25),
                        directionHint: HYListViewScrollToItemDirectionHint.up),
                    updateSizeAndInsets: nil, stationaryItemRange: nil, updateOpaqueState: nil,
                    completion: { _ in })
            }
        }
    }

    public func itemNodeRelativeOffset(_ node: HYListViewItemNode) -> CGFloat? {
        if node.index != nil {
            return node.frame.minY - self.insets.top
        }
        return nil
    }

    public func itemNodeVisibleInsideInsets(_ node: HYListViewItemNode) -> Bool {
        if node.index != nil {
            if node.frame.maxY > self.insets.top
                && node.frame.minY < self.visibleSize.height - self.insets.bottom
            {
                return true
            }
        }
        return false
    }

    override open func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let selectionTouchLocation = self.selectionTouchLocation {
            let location = touches.first!.location(in: self.view)
            let distance = CGPoint(
                x: selectionTouchLocation.x - location.x, y: selectionTouchLocation.y - location.y)
            let maxMovementDistance: CGFloat = 4.0
            if distance.x * distance.x + distance.y * distance.y > maxMovementDistance
                * maxMovementDistance
            {
                self.selectionTouchLocation = nil
                self.selectionTouchDelayTimer?.invalidate()
                self.selectionLongTapDelayTimer?.invalidate()
                self.selectionTouchDelayTimer = nil
                self.selectionLongTapDelayTimer = nil
                self.clearHighlightAnimated(false)
            }
        }

        super.touchesMoved(touches, with: event)
    }

    public func cancelSelection() {
        if self.selectionTouchLocation != nil {
            self.clearHighlightAnimated(true)
            self.selectionTouchLocation = nil
        }
    }

    override open func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        let isSecondary: Bool
        if #available(iOS 13.4, *) {
            isSecondary = event?.buttonMask == .secondary
        } else {
            isSecondary = false
        }

        if let selectionTouchLocation = self.selectionTouchLocation {
            let index = self.itemIndexAtPoint(selectionTouchLocation)

            if isSecondary {
                if let index = index {
                    if self.items[index].selectable {
                        self.highlightedItemIndex = index
                        for itemNode in self.itemNodes {
                            if itemNode.index == index {
                                itemNode.secondaryAction(at: selectionTouchLocation)
                                self.items[index].performSecondaryAction(listView: self)
                                break
                            }
                        }
                    }
                }
            } else {
                if index != self.highlightedItemIndex {
                    self.clearHighlightAnimated(false)
                }

                if let index = index {
                    if self.items[index].selectable {
                        self.highlightedItemIndex = index
                        for itemNode in self.itemNodes {
                            if itemNode.index == index {
                                if itemNode.canBeSelected {
                                    if !itemNode.isLayerBacked {
                                        self.reorderItemNodeToFront(itemNode)
                                        for (_, headerNode) in self.itemHeaderNodes {
                                            self.reorderHeaderNodeToFront(headerNode)
                                        }
                                    }
                                    itemNode.setHighlighted(
                                        true,
                                        at: selectionTouchLocation.relativeToItem(
                                            frame: itemNode.frame),
                                        animated: false)
                                } else {
                                    self.highlightedItemIndex = nil
                                    itemNode.tapped()
                                }
                                break
                            }
                        }
                    }
                }
            }
        }

        if !isSecondary, let highlightedItemIndex = self.highlightedItemIndex {
            for itemNode in self.itemNodes {
                if itemNode.index == highlightedItemIndex {
                    itemNode.selected()
                    break
                }
            }
            self.items[highlightedItemIndex].selected(listView: self)
        }
        self.selectionTouchLocation = nil

        super.touchesEnded(touches, with: event)
    }

    override open func touchesCancelled(_ touches: Set<UITouch>?, with event: UIEvent?) {
        self.selectionTouchLocation = nil
        self.selectionTouchDelayTimer?.invalidate()
        self.selectionTouchDelayTimer = nil
        self.selectionLongTapDelayTimer?.invalidate()
        self.selectionLongTapDelayTimer = nil
        self.clearHighlightAnimated(false)

        super.touchesCancelled(touches, with: event)
    }

    @objc func trackingGesture(_ recognizer: UIPanGestureRecognizer) {
        switch recognizer.state {
        case .began:
            self.isTracking = true
            self.trackingOffset = 0.0
        case .changed:
            self.touchesPosition = recognizer.location(in: self.view)
        case .ended, .cancelled:
            self.isTracking = false
        default:
            break
        }
    }

    /// 在命中测试时记录用于停止惯性的触摸，供同一次触摸的单击判定使用。
    fileprivate func recordScrollStoppingTouch(in event: UIEvent?) {
        guard suppressesTapsDuringScroll, scroller.isDecelerating,
            let touch = event?.allTouches?.first(where: { $0.phase == .began })
        else { return }
        scrollStoppingTouch = touch
    }

    /// 只过滤列表的单击，滚动和跟踪手势继续接收原始触摸。
    @objc(gestureRecognizer:shouldReceiveTouch:)
    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch
    ) -> Bool {
        guard gestureRecognizer === tapGestureRecognizer else { return true }
        if suppressesTapsDuringScroll, touch === scrollStoppingTouch || scroller.isDecelerating {
            return false
        }
        return shouldReceiveTap?(touch) ?? true
    }

    @objc(gestureRecognizer:shouldRequireFailureOfGestureRecognizer:)
    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        suppressesTapsDuringScroll && gestureRecognizer === tapGestureRecognizer
            && otherGestureRecognizer === scroller.panGestureRecognizer
    }

    @objc(gestureRecognizer:shouldRecognizeSimultaneouslyWithGestureRecognizer:)
    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        return true
    }

    public func withTransaction(_ f: @escaping () -> Void) {
        self.transactionQueue.addTransaction { completion in
            f()
            completion()
        }
    }

    fileprivate func internalHitTest(_ point: CGPoint, with event: UIEvent?) -> Bool {
        if self.limitHitTestToNodes {
            var foundHit = false
            for itemNode in self.itemNodes {
                if itemNode.frame.contains(point) {
                    foundHit = true
                    break
                }
            }
            if !foundHit {
                return false
            }
        }
        return true
    }

    fileprivate func headerHitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        for (_, headerNode) in self.itemHeaderNodes {
            let headerNodeFrame = headerNode.frame
            if headerNodeFrame.contains(point) {
                return headerNode.hitTest(
                    self.view.convert(point, to: headerNode.view), with: event)
            }
        }
        return nil
    }

    private func reorderItemNodeToFront(_ itemNode: HYListViewItemNode) {
        itemNode.view.superview?.bringSubviewToFront(itemNode.view)
        if let itemHighlightOverlayBackground = self.itemHighlightOverlayBackground {
            itemHighlightOverlayBackground.view.superview?.bringSubviewToFront(
                itemHighlightOverlayBackground.view)
        }
        if let verticalScrollIndicator = self.verticalScrollIndicator {
            verticalScrollIndicator.view.superview?.bringSubviewToFront(
                verticalScrollIndicator.view)
        }
    }

    private func reorderHeaderNodeToFront(_ headerNode: HYListViewItemHeaderNode) {
        headerNode.view.superview?.bringSubviewToFront(headerNode.view)
        if let itemHighlightOverlayBackground = self.itemHighlightOverlayBackground {
            itemHighlightOverlayBackground.view.superview?.bringSubviewToFront(
                itemHighlightOverlayBackground.view)
        }
        if let verticalScrollIndicator = self.verticalScrollIndicator {
            verticalScrollIndicator.view.superview?.bringSubviewToFront(
                verticalScrollIndicator.view)
        }
    }

    public func scrollToOffsetFromTop(_ offset: CGFloat, animated: Bool) -> Bool {
        for itemNode in self.itemNodes {
            if itemNode.index == 0 {
                if self.scroller.contentOffset.y != offset + self.tempTopInset {
                    self.stopScrolling()
                    if animated {
                        self.scroller.setContentOffset(
                            CGPoint(x: 0.0, y: offset + self.tempTopInset), animated: animated)
                    } else {
                        self.scroller.contentOffset = CGPoint(x: 0.0, y: offset + self.tempTopInset)
                    }
                }
                return true
            }
        }
        return false
    }

    public var accessibilityPageScrolledString: ((String, String) -> String)?

    public func scrollWithDirection(_ direction: HYListViewScrollDirection, distance: CGFloat)
        -> Bool
    {
        var accessibilityFocusedNode: (ASDisplayNode, CGRect)?
        for itemNode in self.itemNodes {
            if findAccessibilityFocus(itemNode) {
                accessibilityFocusedNode = (itemNode, itemNode.frame)
                break
            }
        }
        guard scrollBy(direction, distance: distance) else { return false }
        if let (_, frame) = accessibilityFocusedNode {
            for itemNode in self.itemNodes {
                if frame.intersects(itemNode.frame) {
                    UIAccessibility.post(
                        notification: UIAccessibility.Notification.layoutChanged,
                        argument: itemNode.view)
                    if let index = itemNode.index {
                        let scrollStatus: String
                        if let accessibilityPageScrolledString = self
                            .accessibilityPageScrolledString
                        {
                            scrollStatus = accessibilityPageScrolledString(
                                "\(index + 1)", "\(self.items.count)")
                        } else {
                            scrollStatus = "Row \(index + 1) of \(self.items.count)"
                        }
                        UIAccessibility.post(
                            notification: UIAccessibility.Notification.pageScrolled,
                            argument: scrollStatus)
                    }
                    break
                }
            }
        }
        return true
    }

    // 边缘跟滚复用同步加载路径，逐帧滚动时无需搜索无障碍焦点或播报翻页。
    func scrollForReordering(_ distance: CGFloat) -> Bool {
        scrollBy(distance < 0 ? .up : .down, distance: abs(distance))
    }

    private func scrollBy(_ direction: HYListViewScrollDirection, distance: CGFloat) -> Bool {
        let initialOffset = self.scroller.contentOffset
        switch direction {
        case .up:
            var contentOffset = initialOffset
            contentOffset.y -= distance
            contentOffset.y = max(-self.scroller.contentInset.top, contentOffset.y)
            if contentOffset.y < initialOffset.y {
                self.ignoreScrollingEvents = true
                self.scroller.setContentOffset(contentOffset, animated: false)
                self.ignoreScrollingEvents = false
                self.updateScrollViewDidScroll(self.scroller, synchronous: true)
            } else {
                return false
            }
        case .down:
            var contentOffset = initialOffset
            contentOffset.y += distance
            let bottom =
                scroller.contentSize.height - scroller.bounds.height
                + scroller.contentInset.bottom
            contentOffset.y = max(-scroller.contentInset.top, min(contentOffset.y, bottom))
            if contentOffset.y > initialOffset.y {
                self.ignoreScrollingEvents = true
                self.scroller.setContentOffset(contentOffset, animated: false)
                self.ignoreScrollingEvents = false
                self.updateScrollViewDidScroll(self.scroller, synchronous: true)
            } else {
                return false
            }
        }
        return true
    }

    override open func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
        let distance = floor((self.visibleSize.height - self.insets.top - self.insets.bottom))
        let scrollDirection: HYListViewScrollDirection
        switch direction {
        case .down:
            scrollDirection = self.rotated ? .up : .down
        default:
            scrollDirection = self.rotated ? .down : .up
        }
        return self.scrollWithDirection(scrollDirection, distance: distance)
    }

    open func customItemDeleteAnimationDuration(itemNode: HYListViewItemNode) -> Double? {
        return self.getCustomItemDeleteAnimationDuration?(itemNode)
    }
}

private func findAccessibilityFocus(_ node: ASDisplayNode) -> Bool {
    if node.view.accessibilityElementIsFocused() {
        return true
    }
    return false
}

/// Builds the additive `sublayerTransform` translation that scrolls the list with a `.customSpring` curve.
/// Goes through `CALayer.hyListViewMakeAnimation` so the spring is configured (settling duration, speed scaling,
/// duration factor, frame rate) exactly like every `HYContainedViewLayoutTransition` spring, which keeps the
/// list scroll in lockstep with content animated by the same curve.
private func makeCustomSpringSublayerTransformAnimation(
    layer: CALayer, curve: HYContainedViewLayoutTransitionCurve, duration: Double, offset: CGFloat
) -> CABasicAnimation {
    let fromValue = NSValue(caTransform3D: CATransform3DMakeTranslation(0.0, offset, 0.0))
    let toValue = NSValue(caTransform3D: CATransform3DIdentity)
    if let animation = layer.hyListViewMakeAnimation(
        from: fromValue, to: toValue, keyPath: "sublayerTransform",
        timingFunction: curve.timingFunction, duration: duration, additive: true)
        as? CABasicAnimation
    {
        return animation
    }
    let animation = CABasicAnimation(keyPath: "sublayerTransform")
    animation.fromValue = fromValue
    animation.toValue = toValue
    animation.duration = duration * animationDurationFactorImpl()
    animation.isRemovedOnCompletion = true
    animation.isAdditive = true
    return animation
}
