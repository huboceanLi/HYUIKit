import Foundation
import HYAsyncDisplayKit
import UIKit

public enum HYListViewItemHeaderStickDirection {
    case top
    case topEdge
    case bottom
}

public protocol HYListViewItemHeader: AnyObject {
    var id: HYListViewItemNode.HeaderId { get }
    var stackingId: HYListViewItemNode.HeaderId? { get }
    /// 与被避让 Header 的原点距离；默认保持 TG 的 7 + 20，聊天 Header 可按 UU 字体适配。
    var stackingDistance: CGFloat { get }
    /// 倒置列表中，从吸顶边缘到本行原点的固定距离。为 nil 时随相交的 Header 避让。
    var fixedStackingInset: CGFloat? { get }
    var stickDirection: HYListViewItemHeaderStickDirection { get }
    var isSticky: Bool { get }
    var height: CGFloat { get }
    var stickOverInsets: Bool { get }

    func combinesWith(other: HYListViewItemHeader) -> Bool

    func node(synchronousLoad: Bool) -> HYListViewItemHeaderNode
    func updateNode(
        _ node: HYListViewItemHeaderNode, previous: HYListViewItemHeader?,
        next: HYListViewItemHeader?)
}

extension HYListViewItemHeader {
    /// TG ListView.updateItemHeaders 的默认叠放距离；示例：非聊天 Header 无需覆盖。
    public var stackingDistance: CGFloat { 27.0 }
    public var fixedStackingInset: CGFloat? { nil }
    public var isSticky: Bool {
        return true
    }
}

open class HYListViewItemHeaderNode: ASDisplayNode {
    let isRotated: Bool
    final private(set) var internalStickLocationDistanceFactor: CGFloat = 0.0
    final var internalStickLocationDistance: CGFloat = 0.0
    private var isFlashingOnScrolling = false
    weak var attachedToItemNode: HYListViewItemNode?
    public var contributesToEdgeEffect: Bool = false

    var offsetByHeaderNodeId: HYListViewItemNode.HeaderId?
    var naturalOriginY: CGFloat?

    public var item: HYListViewItemHeader?

    func updateInternalStickLocationDistanceFactor(_ factor: CGFloat, animated: Bool) {
        self.internalStickLocationDistanceFactor = factor
    }

    final func updateFlashingOnScrollingInternal(_ isFlashingOnScrolling: Bool, animated: Bool) {
        if self.isFlashingOnScrolling != isFlashingOnScrolling {
            self.isFlashingOnScrolling = isFlashingOnScrolling
            self.updateFlashingOnScrolling(isFlashingOnScrolling, animated: animated)
        }
    }

    open func updateFlashingOnScrolling(_ isFlashingOnScrolling: Bool, animated: Bool) {
    }

    open func getEffectiveAlpha() -> CGFloat {
        return self.alpha
    }

    public init(layerBacked: Bool = false, isRotated: Bool = false, seeThrough: Bool = false) {
        self.isRotated = isRotated

        super.init()

        self.isLayerBacked = layerBacked
    }

    open func updateStickDistanceFactor(
        _ factor: CGFloat, distance: CGFloat, transition: HYContainedViewLayoutTransition
    ) {
    }

    final func addScrollingOffset(_ scrollingOffset: CGFloat) {
    }

    public func animate(_ timestamp: Double) -> Bool {
        return false
    }

    /// 需要随删行收拢同步退场的 Header。
    var animatesMergeDuringDeletion: Bool { false }

    /// 合并时用于保留仍然可见的 Header 身份。
    var isFadingForDeletionMerge: Bool { false }

    /// 提交当前收拢位置对应的透明度。
    func updateDeletionMergeOpacity(_ opacity: CGFloat) {}

    open func animateRemoved(duration: Double) {
        self.alpha = 0.0
        self.layer.hyListViewAnimateAlpha(
            from: 1.0, to: 0.0, duration: duration, removeOnCompletion: false)
        self.layer.hyListViewAnimateScale(
            from: 1.0, to: 0.2, duration: duration, removeOnCompletion: false)
    }

    open func animateAdded(duration: Double) {
        self.layer.hyListViewAnimateAlpha(from: 0.0, to: self.alpha, duration: 0.2)
        self.layer.hyListViewAnimateScale(from: 0.2, to: 1.0, duration: 0.2)
    }

    private var cachedLayout: (CGSize, CGFloat, CGFloat)?

    /// 节点内容影响尺寸时，让下次列表布局即使在相同容器尺寸下也重新测量。
    func invalidateCachedLayout() {
        cachedLayout = nil
    }

    public func updateLayoutInternal(
        size: CGSize, leftInset: CGFloat, rightInset: CGFloat,
        transition: HYContainedViewLayoutTransition
    ) {
        var update = false
        if let cachedLayout = self.cachedLayout {
            if cachedLayout.0 != size || cachedLayout.1 != leftInset || cachedLayout.2 != rightInset
            {
                update = true
            }
        } else {
            update = true
        }
        if update {
            self.cachedLayout = (size, leftInset, rightInset)
            self.updateLayout(
                size: size, leftInset: leftInset, rightInset: rightInset, transition: transition)
        }
    }

    open func updateLayout(
        size: CGSize, leftInset: CGFloat, rightInset: CGFloat,
        transition: HYContainedViewLayoutTransition
    ) {
    }

    open func updateAbsoluteRect(_ rect: CGRect, within containerSize: CGSize) {
    }

    public func updateFrame(_ frame: CGRect, within containerSize: CGSize, updateFrame: Bool = true)
    {
        if updateFrame {
            self.frame = frame
        }
        if frame.maxY < 0.0 || frame.minY > containerSize.height {
        } else {
            self.updateAbsoluteRect(frame, within: containerSize)
        }
    }
}
