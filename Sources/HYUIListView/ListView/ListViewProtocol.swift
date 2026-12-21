import HYAsyncDisplayKit
import HYSwiftSignalKit
import UIKit

/// 节点列表的滚动、布局和事务接口。需要直接操作节点时使用 HYListViewNode。
public protocol HYListViewProtocol: ASDisplayNode {
    // MARK: - Configuration Properties (get/set)
    var scroller: HYListViewScroller { get }
    var scrollEnabled: Bool { get set }
    var preloadPages: Bool { get set }
    var rotated: Bool { get set }
    var experimentalSnapScrollToItem: Bool { get set }
    var useMainQueueTransactions: Bool { get set }
    var keepMinimalScrollHeightWithTopInset: CGFloat? { get set }
    var itemNodeHitTest: ((CGPoint) -> Bool)? { get set }
    var stackFromBottom: Bool { get set }
    var limitHitTestToNodes: Bool { get set }
    var keepTopItemOverscrollBackground: HYListViewKeepTopItemOverscrollBackground? { get set }
    var allowInsetFixWhileTracking: Bool { get set }
    var visualInsets: UIEdgeInsets? { get set }
    var dynamicVisualInsets: (() -> UIEdgeInsets)? { get set }
    var verticalScrollIndicatorColor: UIColor? { get set }
    var verticalScrollIndicatorFollowsOverscroll: Bool { get set }
    var defaultToSynchronousTransactionWhileScrolling: Bool { get set }
    var enableExtractedBackgrounds: Bool { get set }
    var autoScrollWhenReordering: Bool { get set }
    var reorderedItemHasShadow: Bool { get set }
    var reorderingRequiresLongPress: Bool { get set }
    var tempTopInset: CGFloat { get set }
    var accessibilityPageScrolledString: ((String, String) -> String)? { get set }

    // MARK: - Read-only State Properties
    var insets: UIEdgeInsets { get }
    var visibleSize: CGSize { get }
    var isTracking: Bool { get }
    var isDragging: Bool { get }
    var edgeEffectExtension: CGFloat { get }
    var displayedItemRange: HYListViewDisplayedItemRange { get }
    var opaqueTransactionState: Any? { get }

    // MARK: - Callbacks
    var displayedItemRangeChanged: (HYListViewDisplayedItemRange, Any?) -> Void { get set }
    var visibleContentOffsetChanged:
        (HYListViewVisibleContentOffset, HYContainedViewLayoutTransition) -> Void
    { get set }
    var visibleBottomContentOffsetChanged: (HYListViewVisibleContentOffset) -> Void { get set }
    var beganInteractiveDragging: (CGPoint) -> Void { get set }
    var endedInteractiveDragging: (CGPoint) -> Void { get set }
    var didEndScrolling: ((Bool) -> Void)? { get set }
    var didEndScrollingWithOverscroll: (() -> Void)? { get set }
    var updateFloatingHeaderOffset: ((CGFloat, HYContainedViewLayoutTransition) -> Void)? {
        get set
    }
    var didScrollWithOffset:
        ((CGFloat, HYContainedViewLayoutTransition, HYListViewItemNode?, Bool) -> Void)?
    { get set }
    var addContentOffset: ((CGFloat, HYListViewItemNode?) -> Void)? { get set }
    var shouldStopScrolling: ((CGFloat) -> Bool)? { get set }
    var onContentsUpdated: ((HYContainedViewLayoutTransition) -> Void)? { get set }
    var onEdgeEffectExtensionUpdated: ((HYContainedViewLayoutTransition) -> Void)? { get set }
    var tapped: (() -> Void)? { get set }
    var reorderItem: (Int, Int, Any?) -> Signal<Bool, NoError> { get set }
    var reorderCompleted: (Any?) -> Void { get set }

    // MARK: - Methods
    func transaction(
        deleteIndices: [HYListViewDeleteItem],
        insertIndicesAndItems: [HYListViewInsertItem],
        updateIndicesAndItems: [HYListViewUpdateItem],
        options: HYListViewDeleteAndInsertOptions,
        scrollToItem: HYListViewScrollToItem?,
        additionalScrollDistance: CGFloat,
        updateSizeAndInsets: HYListViewUpdateSizeAndInsets?,
        stationaryItemRange: (Int, Int)?,
        customAnimationTransition: HYControlledTransition?,
        updateOpaqueState: Any?,
        completion: @escaping (HYListViewDisplayedItemRange) -> Void
    )

    func addAfterTransactionsCompleted(_ f: @escaping () -> Void)
    func visibleContentOffset() -> HYListViewVisibleContentOffset
    func visibleBottomContentOffset() -> HYListViewVisibleContentOffset
    func stopScrolling()
    @discardableResult func scrollToOffsetFromTop(_ offset: CGFloat, animated: Bool) -> Bool
    func transferVelocity(_ velocity: CGFloat)
    func resetScrolledToItem()

    func forEachItemNode(_ f: (ASDisplayNode) -> Void)
    func forEachVisibleItemNode(_ f: (ASDisplayNode) -> Void)
    func enumerateItemNodes(_ f: (ASDisplayNode) -> Bool)
    func forEachItemHeaderNode(_ f: (HYListViewItemHeaderNode) -> Void)
    func forEachAccessoryItemNode(_ f: (HYListViewAccessoryItemNode) -> Void)

    func ensureItemNodeVisible(
        _ node: HYListViewItemNode, animated: Bool, overflow: CGFloat, allowIntersection: Bool,
        atTop: Bool, curve: HYListViewAnimationCurve)

    func clearHighlightAnimated(_ animated: Bool)
}

// MARK: - Default Parameter Values
// Swift protocols cannot have default parameter values, so we provide them via extensions.
extension HYListViewProtocol {
    public func transaction(
        deleteIndices: [HYListViewDeleteItem],
        insertIndicesAndItems: [HYListViewInsertItem],
        updateIndicesAndItems: [HYListViewUpdateItem],
        options: HYListViewDeleteAndInsertOptions,
        scrollToItem: HYListViewScrollToItem? = nil,
        additionalScrollDistance: CGFloat = 0.0,
        updateSizeAndInsets: HYListViewUpdateSizeAndInsets? = nil,
        stationaryItemRange: (Int, Int)? = nil,
        customAnimationTransition: HYControlledTransition? = nil,
        updateOpaqueState: Any?,
        completion: @escaping (HYListViewDisplayedItemRange) -> Void = { _ in }
    ) {
        self.transaction(
            deleteIndices: deleteIndices,
            insertIndicesAndItems: insertIndicesAndItems,
            updateIndicesAndItems: updateIndicesAndItems,
            options: options,
            scrollToItem: scrollToItem,
            additionalScrollDistance: additionalScrollDistance,
            updateSizeAndInsets: updateSizeAndInsets,
            stationaryItemRange: stationaryItemRange,
            customAnimationTransition: customAnimationTransition,
            updateOpaqueState: updateOpaqueState,
            completion: completion
        )
    }

    public func ensureItemNodeVisible(
        _ node: HYListViewItemNode, animated: Bool = true, overflow: CGFloat = 0.0,
        allowIntersection: Bool = false, atTop: Bool = false,
        curve: HYListViewAnimationCurve = .standard(duration: 0.25)
    ) {
        self.ensureItemNodeVisible(
            node, animated: animated, overflow: overflow, allowIntersection: allowIntersection,
            atTop: atTop, curve: curve)
    }
}
