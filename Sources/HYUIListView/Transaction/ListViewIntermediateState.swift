import Foundation
import HYSwiftSignalKit
import UIKit

public enum HYListViewCenterScrollPositionOverflow: Equatable {
    case top
    case bottom
    case custom((HYListViewItemNode) -> CGFloat)

    public static func == (
        lhs: HYListViewCenterScrollPositionOverflow, rhs: HYListViewCenterScrollPositionOverflow
    ) -> Bool {
        switch lhs {
        case .top:
            if case .top = rhs {
                return true
            } else {
                return false
            }
        case .bottom:
            if case .bottom = rhs {
                return true
            } else {
                return false
            }
        case .custom:
            if case .custom = rhs {
                return true
            } else {
                return false
            }
        }
    }
}

public enum HYListViewScrollPosition: Equatable {
    case top(CGFloat)
    case bottom(CGFloat)
    case center(HYListViewCenterScrollPositionOverflow)
    /// 普通行居中，接近一屏高的行从列表末端留 inset，倒置时对应视觉顶部。
    case centerOrBottom(inset: CGFloat)
    case visible

    /// 返回行起点相对有效视口起点的位置；viewportHeight 已扣除上下遮挡。
    public static func centerOrBottomMinY(
        itemHeight: CGFloat, viewportHeight: CGFloat, inset: CGFloat
    ) -> CGFloat {
        let freeSpace = viewportHeight - itemHeight
        return freeSpace <= inset ? freeSpace - inset : freeSpace / 2
    }
}

public enum HYListViewScrollToItemDirectionHint {
    case up
    case down
}

public enum HYListViewAnimationCurve {
    case spring(duration: Double)
    case standard(duration: Double?)
    case custom(duration: Double, Float, Float, Float, Float)
    /// A `CASpringAnimation` with explicit parameters, time-scaled so that it settles within `duration`.
    /// Mirrors `HYContainedViewLayoutTransitionCurve.customSpring`, so list scrolling can share one spring with
    /// content that is animated through a `HYContainedViewLayoutTransition`.
    case customSpring(
        duration: Double, mass: CGFloat, stiffness: CGFloat, damping: CGFloat,
        initialVelocity: CGFloat)
}

public struct HYListViewScrollToItem {
    public let index: Int
    public let position: HYListViewScrollPosition
    public let animated: Bool
    public let curve: HYListViewAnimationCurve
    public let directionHint: HYListViewScrollToItemDirectionHint
    public let displayLink: Bool
    /// 贴合列表边界时优先保留可见的条目；滚动仍以 index 为定位目标。
    public var keepVisibleItemIndex: Int?
    /// 锚点的补偿位移跟随本次条目布局动画，供原地展开或收起时使用。
    public var followsLayoutTransition = false
    /// 真实位移动画结束后通知调用方；没有位移时在列表事务完成后调用。
    public var onAnimationCompleted: ((HYListViewDisplayedItemRange) -> Void)?

    public init(
        index: Int, position: HYListViewScrollPosition, animated: Bool,
        curve: HYListViewAnimationCurve, directionHint: HYListViewScrollToItemDirectionHint,
        displayLink: Bool = false
    ) {
        self.index = index
        self.position = position
        self.animated = animated
        self.curve = curve
        self.directionHint = directionHint
        self.displayLink = displayLink
    }

}

public enum HYListViewItemOperationDirectionHint {
    case up
    case down
}

public struct HYListViewDeleteItem {
    public let index: Int
    public let directionHint: HYListViewItemOperationDirectionHint?
    public enum Removal {
        case standard
        /// 旧内容立即消失，占用的行高仍由列表收拢。
        case collapseEmptySpace
        case immediate
    }
    let removal: Removal

    public var animatesRemoval: Bool { removal != .immediate }

    public init(
        index: Int, directionHint: HYListViewItemOperationDirectionHint?,
        animatesRemoval: Bool = true
    ) {
        self.init(
            index: index, directionHint: directionHint,
            removal: animatesRemoval ? .standard : .immediate)
    }

    public init(index: Int, directionHint: HYListViewItemOperationDirectionHint?, removal: Removal)
    {
        self.index = index
        self.directionHint = directionHint
        self.removal = removal
    }
}

public struct HYListViewInsertItem {
    public let index: Int
    public let previousIndex: Int?
    public let item: HYListViewItem
    public let directionHint: HYListViewItemOperationDirectionHint?
    public let forceAnimateInsertion: Bool

    public init(
        index: Int, previousIndex: Int?, item: HYListViewItem,
        directionHint: HYListViewItemOperationDirectionHint?, forceAnimateInsertion: Bool = false
    ) {
        self.index = index
        self.previousIndex = previousIndex
        self.item = item
        self.directionHint = directionHint
        self.forceAnimateInsertion = forceAnimateInsertion
    }
}

public struct HYListViewUpdateItem {
    public let index: Int
    public let previousIndex: Int
    public let item: HYListViewItem
    public let directionHint: HYListViewItemOperationDirectionHint?

    public init(
        index: Int, previousIndex: Int, item: HYListViewItem,
        directionHint: HYListViewItemOperationDirectionHint?
    ) {
        self.index = index
        self.previousIndex = previousIndex
        self.item = item
        self.directionHint = directionHint
    }
}

public struct HYListViewDeleteAndInsertOptions: OptionSet {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let animateInsertion = HYListViewDeleteAndInsertOptions(rawValue: 1)
    public static let animateAlpha = HYListViewDeleteAndInsertOptions(rawValue: 2)
    public static let lowLatency = HYListViewDeleteAndInsertOptions(rawValue: 4)
    public static let synchronous = HYListViewDeleteAndInsertOptions(rawValue: 8)
    public static let requestItemInsertionAnimations = HYListViewDeleteAndInsertOptions(
        rawValue: 16)
    public static let animateTopItemPosition = HYListViewDeleteAndInsertOptions(rawValue: 32)
    public static let preferSynchronousDrawing = HYListViewDeleteAndInsertOptions(rawValue: 64)
    public static let preferSynchronousResourceLoading = HYListViewDeleteAndInsertOptions(
        rawValue: 128)
    public static let animateCrossfade = HYListViewDeleteAndInsertOptions(rawValue: 256)
    public static let forceUpdate = HYListViewDeleteAndInsertOptions(rawValue: 512)
    public static let animateFullTransition = HYListViewDeleteAndInsertOptions(rawValue: 1024)
    public static let invertOffsetDirection = HYListViewDeleteAndInsertOptions(rawValue: 2048)
}

public struct HYListViewUpdateSizeAndInsets {
    public var size: CGSize
    public var insets: UIEdgeInsets
    public var headerInsets: UIEdgeInsets?
    public var scrollIndicatorInsets: UIEdgeInsets?
    public var itemOffsetInsets: UIEdgeInsets?
    public var duration: Double
    public var curve: HYListViewAnimationCurve
    public var ensureTopInsetForOverlayHighlightedItems: CGFloat?
    public var customAnimationTransition: HYControlledTransition?
    /// 键盘改变视口时，在同一尺寸事务内等可见节点画完。
    public var waitsForVisibleItemDrawing = false
    /// 预览放大时从原视口内的节点位置起步，同时计算尺寸和锚点重定位。
    public var animatesFromPreviousViewport = false
    /// 列表尺寸位移完成后通知调用方；没有位移时在布局提交后调用。
    public var onAnimationCompleted: (() -> Void)?

    public init(
        size: CGSize, insets: UIEdgeInsets, headerInsets: UIEdgeInsets? = nil,
        scrollIndicatorInsets: UIEdgeInsets? = nil, itemOffsetInsets: UIEdgeInsets? = nil,
        duration: Double, curve: HYListViewAnimationCurve,
        ensureTopInsetForOverlayHighlightedItems: CGFloat? = nil,
        customAnimationTransition: HYControlledTransition? = nil
    ) {
        self.size = size
        self.insets = insets
        self.headerInsets = headerInsets
        self.scrollIndicatorInsets = scrollIndicatorInsets
        self.itemOffsetInsets = itemOffsetInsets
        self.duration = duration
        self.curve = curve
        self.ensureTopInsetForOverlayHighlightedItems = ensureTopInsetForOverlayHighlightedItems
        self.customAnimationTransition = customAnimationTransition
    }
}

public struct HYListViewItemRange: Equatable {
    public let firstIndex: Int
    public let lastIndex: Int

    public init(firstIndex: Int, lastIndex: Int) {
        self.firstIndex = firstIndex
        self.lastIndex = lastIndex
    }
}

public struct HYListViewVisibleItemRange: Equatable {
    public let firstIndex: Int
    public let firstIndexFullyVisible: Bool
    public let lastIndex: Int

    public init(firstIndex: Int, firstIndexFullyVisible: Bool, lastIndex: Int) {
        self.firstIndex = firstIndex
        self.firstIndexFullyVisible = firstIndexFullyVisible
        self.lastIndex = lastIndex
    }
}

public struct HYListViewDisplayedItemRange: Equatable {
    public let loadedRange: HYListViewItemRange?
    public let visibleRange: HYListViewVisibleItemRange?

    public init(loadedRange: HYListViewItemRange?, visibleRange: HYListViewVisibleItemRange?) {
        self.loadedRange = loadedRange
        self.visibleRange = visibleRange
    }
}

struct HYListViewIndexRange {
    let first: Int
    let last: Int

    func contains(_ index: Int) -> Bool {
        return index >= first && index <= last
    }

    var empty: Bool {
        return first > last
    }
}

struct HYListViewOffsetRanges {
    var offsets: [(HYListViewIndexRange, CGFloat)] = []

    mutating func append(_ other: HYListViewOffsetRanges) {
        self.offsets.append(contentsOf: other.offsets)
    }

    mutating func offset(_ indexRange: HYListViewIndexRange, offset: CGFloat) {
        self.offsets.append((indexRange, offset))
    }

    func offsetForIndex(_ index: Int) -> CGFloat {
        var result: CGFloat = 0.0
        for offset in self.offsets {
            if offset.0.contains(index) {
                result += offset.1
            }
        }
        return result
    }
}

func binarySearch(_ inputArr: [Int], searchItem: Int) -> Int? {
    var lowerIndex = 0
    var upperIndex = inputArr.count - 1

    if lowerIndex > upperIndex {
        return nil
    }

    while true {
        let currentIndex = (lowerIndex + upperIndex) / 2
        if inputArr[currentIndex] == searchItem {
            return currentIndex
        } else if lowerIndex > upperIndex {
            return nil
        } else {
            if inputArr[currentIndex] > searchItem {
                upperIndex = currentIndex - 1
            } else {
                lowerIndex = currentIndex + 1
            }
        }
    }
}

struct HYListViewTransactionState {
    let visibleSize: CGSize
    let items: [HYListViewItem]
}

struct HYListViewPendingNode {
    let index: Int
    let node: QueueLocalObject<HYListViewItemNode>
    let apply: () -> (Signal<Void, NoError>?, () -> Void)
    let frame: CGRect
    let apparentHeight: CGFloat
}

enum HYListViewStateNode {
    case node(
        index: Int, frame: CGRect, referenceNode: QueueLocalObject<HYListViewItemNode>?,
        newNode: QueueLocalObject<HYListViewItemNode>?)
    case placeholder(frame: CGRect)

    var index: Int? {
        switch self {
        case .node(let index, _, _, _):
            return index
        case .placeholder(_):
            return nil
        }
    }

    var frame: CGRect {
        get {
            switch self {
            case .node(_, let frame, _, _):
                return frame
            case .placeholder(let frame):
                return frame
            }
        }
        set(value) {
            switch self {
            case .node(let index, _, let referenceNode, let newNode):
                self = .node(
                    index: index, frame: value, referenceNode: referenceNode, newNode: newNode)
            case .placeholder(_):
                self = .placeholder(frame: value)
            }
        }
    }
}

enum HYListViewInsertionOffsetDirection {
    case up
    case down

    init(_ hint: HYListViewItemOperationDirectionHint) {
        switch hint {
        case .up:
            self = .up
        case .down:
            self = .down
        }
    }

    func inverted() -> HYListViewInsertionOffsetDirection {
        switch self {
        case .up:
            return .down
        case .down:
            return .up
        }
    }
}

struct HYListViewInsertionPoint {
    let index: Int
    let point: CGPoint
    let direction: HYListViewInsertionOffsetDirection
}

struct HYListViewState {
    var insets: UIEdgeInsets
    var itemOffsetInsets: UIEdgeInsets
    var visibleSize: CGSize
    let invisibleInset: CGFloat
    var nodes: [HYListViewStateNode]
    var scrollPosition: (Int, HYListViewScrollPosition)?
    /// 行高变化时围绕已定位的消息补齐两侧，保留它在屏幕上的位置。
    public var followsLayoutTransition = false
    var stationaryOffset: (Int, CGFloat)?
    let stackFromBottom: Bool

    mutating func fixScrollPosition(_ itemCount: Int) {
        if let (fixedIndex, fixedPosition) = self.scrollPosition {
            for node in self.nodes {
                if let index = node.index, index == fixedIndex {
                    var offset: CGFloat
                    switch fixedPosition {
                    case .bottom(let additionalOffset):
                        offset =
                            (self.visibleSize.height - self.insets.bottom) - node.frame.maxY
                            + additionalOffset
                    case .top(let additionalOffset):
                        offset = self.insets.top - node.frame.minY + additionalOffset
                    case .centerOrBottom(let inset):
                        let height = self.visibleSize.height - self.insets.top - self.insets.bottom
                        offset =
                            self.insets.top
                            + HYListViewScrollPosition.centerOrBottomMinY(
                                itemHeight: node.frame.height, viewportHeight: height, inset: inset
                            ) - node.frame.minY
                    case .center(let overflow):
                        let contentAreaHeight =
                            self.visibleSize.height - self.insets.bottom - self.insets.top
                        if node.frame.size.height <= contentAreaHeight + CGFloat.ulpOfOne {
                            offset =
                                self.insets.top
                                + floor((contentAreaHeight - node.frame.size.height) / 2.0)
                                - node.frame.minY
                        } else {
                            switch overflow {
                            case .top:
                                offset = self.insets.top - node.frame.minY
                            case .bottom:
                                offset =
                                    (self.visibleSize.height - self.insets.bottom) - node.frame.maxY
                            case .custom(let getOverflow):
                                if Thread.isMainThread,
                                    case .node(_, _, let referenceNode, let newNode) = node,
                                    let listNode = referenceNode?.syncWith({ $0 })
                                        ?? newNode?.syncWith({ $0 })
                                {
                                    let overflow = getOverflow(listNode)
                                    if overflow == 0.0 {
                                        offset = self.insets.top - node.frame.minY
                                    } else {
                                        offset =
                                            (self.visibleSize.height - self.insets.bottom)
                                            - node.frame.maxY
                                        offset += overflow
                                        offset -= floor(
                                            (self.visibleSize.height - self.insets.bottom
                                                - self.insets.top) * 0.5)
                                    }
                                } else {
                                    offset = self.insets.top - node.frame.minY
                                }
                            }
                        }
                    case .visible:
                        if node.frame.maxY > self.visibleSize.height - self.insets.bottom {
                            offset =
                                (self.visibleSize.height - self.insets.bottom) - node.frame.maxY
                        } else if node.frame.minY < self.insets.top {
                            offset = self.insets.top - node.frame.minY
                        } else {
                            offset = 0.0
                        }
                    }

                    var minY: CGFloat = CGFloat.greatestFiniteMagnitude
                    var maxY: CGFloat = 0.0
                    for i in 0..<self.nodes.count {
                        var frame = self.nodes[i].frame
                        frame = frame.offsetBy(dx: 0.0, dy: offset)
                        self.nodes[i].frame = frame

                        minY = min(minY, frame.minY)
                        maxY = max(maxY, frame.maxY)
                    }

                    var additionalOffset: CGFloat = 0.0
                    // 收起后首个已加载节点前可能还有消息，只有到达真实边界才由 snapToBounds 贴边。
                    if !self.followsLayoutTransition && minY > self.insets.top {
                        additionalOffset = self.insets.top - minY
                    }

                    if abs(additionalOffset) > CGFloat.ulpOfOne {
                        for i in 0..<self.nodes.count {
                            var frame = self.nodes[i].frame
                            frame = frame.offsetBy(dx: 0.0, dy: additionalOffset)
                            self.nodes[i].frame = frame
                        }
                    }

                    self.snapToBounds(
                        itemCount, snapTopItem: true, stackFromBottom: self.stackFromBottom)

                    break
                }
            }
        } else if let (stationaryIndex, stationaryOffset) = self.stationaryOffset {
            for node in self.nodes {
                if node.index == stationaryIndex {
                    let offset = stationaryOffset - node.frame.minY

                    if abs(offset) > CGFloat.ulpOfOne {
                        for i in 0..<self.nodes.count {
                            var frame = self.nodes[i].frame
                            frame = frame.offsetBy(dx: 0.0, dy: offset)
                            self.nodes[i].frame = frame
                        }
                    }

                    break
                }
            }
        }
    }

    mutating func setupStationaryOffset(_ index: Int, boundary: Int, frames: [Int: CGRect]) {
        if index < boundary {
            for node in self.nodes {
                if let nodeIndex = node.index, nodeIndex >= index {
                    if let frame = frames[nodeIndex] {
                        self.stationaryOffset = (nodeIndex, frame.minY)
                        break
                    }
                }
            }
        } else {
            for node in self.nodes.reversed() {
                if let nodeIndex = node.index, nodeIndex <= index {
                    if let frame = frames[nodeIndex] {
                        self.stationaryOffset = (nodeIndex, frame.minY)
                        break
                    }
                }
            }
        }
    }

    mutating func snapToBounds(_ itemCount: Int, snapTopItem: Bool, stackFromBottom: Bool) {
        var completeHeight: CGFloat = 0.0
        var topItemFound = false
        var bottomItemFound = false
        var topItemEdge: CGFloat = 0.0
        var bottomItemEdge: CGFloat = 0.0

        for node in self.nodes {
            if let index = node.index {
                if index == 0 {
                    topItemFound = true
                    topItemEdge = node.frame.minY
                }
                break
            }
        }

        for node in self.nodes.reversed() {
            if let index = node.index {
                if index == itemCount - 1 {
                    bottomItemFound = true
                    bottomItemEdge = node.frame.maxY
                }
                break
            }
        }

        if topItemFound && bottomItemFound {
            for node in self.nodes {
                completeHeight += node.frame.size.height
            }
        }

        let overscroll: CGFloat = 0.0

        var offset: CGFloat = 0.0
        if topItemFound && bottomItemFound {
            let areaHeight = min(
                completeHeight, self.visibleSize.height - self.insets.bottom - self.insets.top)
            if bottomItemEdge < self.insets.top + areaHeight - overscroll {
                offset = self.insets.top + areaHeight - overscroll - bottomItemEdge
            } else if topItemEdge > self.insets.top - overscroll && snapTopItem {
                offset = (self.insets.top - overscroll) - topItemEdge
            }
        } else if topItemFound {
            if topItemEdge > self.insets.top - overscroll && snapTopItem {
                offset = (self.insets.top - overscroll) - topItemEdge
            }
        } else if bottomItemFound {
            if bottomItemEdge < self.visibleSize.height - self.insets.bottom - overscroll {
                offset = self.visibleSize.height - self.insets.bottom - overscroll - bottomItemEdge
            }
        }

        if abs(offset) > CGFloat.ulpOfOne {
            for i in 0..<self.nodes.count {
                var frame = self.nodes[i].frame
                frame.origin.y += offset
                self.nodes[i].frame = frame
            }
        }
    }

    func insertionPoint(
        _ insertDirectionHints: [Int: HYListViewItemOperationDirectionHint], itemCount: Int
    ) -> HYListViewInsertionPoint? {
        var fixedNode: (nodeIndex: Int, index: Int, frame: CGRect)?

        if let (fixedIndex, _) = self.scrollPosition {
            for i in 0..<self.nodes.count {
                let node = self.nodes[i]
                if let index = node.index, index == fixedIndex {
                    fixedNode = (i, index, node.frame)
                    break
                }
            }

            if fixedNode == nil {
                return HYListViewInsertionPoint(
                    index: fixedIndex, point: CGPoint(), direction: .down)
            }
        }

        // 固定消息前腾出的空间向外填充，避免每补一条消息就把已有节点整体推走。
        var fixedNodeIsStationary = self.followsLayoutTransition
        if fixedNode == nil {
            if let (fixedIndex, _) = self.stationaryOffset {
                for i in 0..<self.nodes.count {
                    let node = self.nodes[i]
                    if let index = node.index, index == fixedIndex {
                        fixedNode = (i, index, node.frame)
                        fixedNodeIsStationary = true
                        break
                    }
                }
            }
        }

        if fixedNode == nil {
            for i in 0..<self.nodes.count {
                let node = self.nodes[i]
                if let index = node.index, node.frame.maxY >= self.itemOffsetInsets.top {
                    fixedNode = (i, index, node.frame)
                    break
                }
            }
        }

        if fixedNode == nil && self.nodes.count != 0 {
            for i in (0..<self.nodes.count).reversed() {
                let node = self.nodes[i]
                if let index = node.index {
                    fixedNode = (i, index, node.frame)
                    break
                }
            }
        }

        if let fixedNode = fixedNode {
            var currentUpperNode = fixedNode
            for i in (0..<fixedNode.nodeIndex).reversed() {
                let node = self.nodes[i]
                if let index = node.index {
                    if index != currentUpperNode.index - 1 {
                        if currentUpperNode.frame.minY > -self.invisibleInset - CGFloat.ulpOfOne {
                            var directionHint: HYListViewInsertionOffsetDirection?
                            if let hint = insertDirectionHints[currentUpperNode.index - 1],
                                currentUpperNode.frame.minY > self.itemOffsetInsets.top
                                    - CGFloat.ulpOfOne
                            {
                                directionHint = HYListViewInsertionOffsetDirection(hint)
                            }
                            return HYListViewInsertionPoint(
                                index: currentUpperNode.index - 1,
                                point: CGPoint(x: 0.0, y: currentUpperNode.frame.minY),
                                direction: directionHint ?? .up)
                        } else {
                            break
                        }
                    }
                    currentUpperNode = (i, index, node.frame)
                }
            }

            if currentUpperNode.index != 0
                && currentUpperNode.frame.minY > -self.invisibleInset - CGFloat.ulpOfOne
            {
                var directionHint: HYListViewInsertionOffsetDirection?
                if let hint = insertDirectionHints[currentUpperNode.index - 1] {
                    if currentUpperNode.frame.minY >= self.itemOffsetInsets.top - CGFloat.ulpOfOne {
                        directionHint = HYListViewInsertionOffsetDirection(hint)
                    }
                } else if currentUpperNode.frame.minY >= self.itemOffsetInsets.top
                    - CGFloat.ulpOfOne && !fixedNodeIsStationary
                {
                    directionHint = .down
                }

                return HYListViewInsertionPoint(
                    index: currentUpperNode.index - 1,
                    point: CGPoint(x: 0.0, y: currentUpperNode.frame.minY),
                    direction: directionHint ?? .up)
            }

            var currentLowerNode = fixedNode
            if fixedNode.nodeIndex + 1 < self.nodes.count {
                for i in (fixedNode.nodeIndex + 1)..<self.nodes.count {
                    let node = self.nodes[i]
                    if let index = node.index {
                        if index != currentLowerNode.index + 1 {
                            if currentLowerNode.frame.maxY < self.visibleSize.height
                                + self.invisibleInset - CGFloat.ulpOfOne
                            {
                                var directionHint: HYListViewInsertionOffsetDirection?
                                if let hint = insertDirectionHints[currentLowerNode.index + 1],
                                    currentLowerNode.frame.maxY < self.visibleSize.height
                                        - self.itemOffsetInsets.bottom + CGFloat.ulpOfOne
                                {
                                    directionHint = HYListViewInsertionOffsetDirection(hint)
                                }
                                return HYListViewInsertionPoint(
                                    index: currentLowerNode.index + 1,
                                    point: CGPoint(x: 0.0, y: currentLowerNode.frame.maxY),
                                    direction: directionHint ?? .down)
                            } else {
                                break
                            }
                        }
                        currentLowerNode = (i, index, node.frame)
                    }
                }
            }

            if currentLowerNode.index != itemCount - 1
                && currentLowerNode.frame.maxY < self.visibleSize.height + self.invisibleInset
                    - CGFloat.ulpOfOne
            {
                var directionHint: HYListViewInsertionOffsetDirection?
                if let hint = insertDirectionHints[currentLowerNode.index + 1],
                    currentLowerNode.frame.maxY < self.visibleSize.height
                        - self.itemOffsetInsets.bottom + CGFloat.ulpOfOne
                {
                    directionHint = HYListViewInsertionOffsetDirection(hint)
                }
                return HYListViewInsertionPoint(
                    index: currentLowerNode.index + 1,
                    point: CGPoint(x: 0.0, y: currentLowerNode.frame.maxY),
                    direction: directionHint ?? .down)
            }
        } else if itemCount != 0 {
            return HYListViewInsertionPoint(
                index: 0, point: CGPoint(x: 0.0, y: self.insets.top), direction: .down)
        }

        return nil
    }

    mutating func removeInvisibleNodes(_ operations: inout [HYListViewStateOperation]) {
        var i = 0
        var visibleItemNodeHeight: CGFloat = 0.0
        while i < self.nodes.count {
            visibleItemNodeHeight += self.nodes[i].frame.height
            i += 1
        }

        if visibleItemNodeHeight
            > (self.visibleSize.height + self.invisibleInset + self.invisibleInset)
        {
            i = self.nodes.count - 1
            while i >= 0 {
                let itemNode = self.nodes[i]
                let frame = itemNode.frame
                //print("node \(i) frame \(frame)")
                if frame.maxY < -self.invisibleInset
                    || frame.origin.y > self.visibleSize.height + self.invisibleInset
                {
                    //print("remove invisible 1 \(i) frame \(frame)")
                    operations.append(
                        .remove(
                            index: i,
                            offsetDirection: frame.maxY < -self.invisibleInset ? .down : .up))
                    self.nodes.remove(at: i)
                }

                i -= 1
            }
        }

        let upperBound = -self.invisibleInset + CGFloat.ulpOfOne
        for i in 0..<self.nodes.count {
            let node = self.nodes[i]
            if let index = node.index, node.frame.maxY > upperBound {
                if i != 0 {
                    var previousIndex = index
                    for j in (0..<i).reversed() {
                        if self.nodes[j].frame.maxY < upperBound {
                            if let index = self.nodes[j].index {
                                if index != previousIndex - 1 {
                                    //print("remove monotonity \(j) (\(index))")
                                    operations.append(.remove(index: j, offsetDirection: .down))
                                    self.nodes.remove(at: j)
                                } else {
                                    previousIndex = index
                                }
                            }
                        }
                    }
                }
                break
            }
        }

        let lowerBound = self.visibleSize.height + self.invisibleInset - CGFloat.ulpOfOne
        for i in (0..<self.nodes.count).reversed() {
            let node = self.nodes[i]
            if let index = node.index, node.frame.minY < lowerBound {
                if i != self.nodes.count - 1 {
                    var previousIndex = index
                    var removeIndices: [Int] = []
                    for j in (i + 1)..<self.nodes.count {
                        if self.nodes[j].frame.minY > lowerBound {
                            if let index = self.nodes[j].index {
                                if index != previousIndex + 1 {
                                    removeIndices.append(j)
                                } else {
                                    previousIndex = index
                                }
                            }
                        }
                    }
                    if !removeIndices.isEmpty {
                        for i in removeIndices.reversed() {
                            //print("remove monotonity \(i) (\(self.nodes[i].index!))")
                            operations.append(.remove(index: i, offsetDirection: .up))
                            self.nodes.remove(at: i)
                        }
                    }
                }
                break
            }
        }
    }

    func nodeInsertionPointAndIndex(_ itemIndex: Int) -> (CGPoint, Int) {
        if self.nodes.count == 0 {
            return (CGPoint(x: 0.0, y: self.insets.top), 0)
        } else {
            var index = 0
            var lastNodeWithIndex = -1
            for node in self.nodes {
                if let nodeItemIndex = node.index {
                    if nodeItemIndex > itemIndex {
                        break
                    }
                    lastNodeWithIndex = index
                }
                index += 1
            }
            lastNodeWithIndex += 1
            return (
                CGPoint(
                    x: 0.0,
                    y: lastNodeWithIndex == 0
                        ? self.nodes[0].frame.minY : self.nodes[lastNodeWithIndex - 1].frame.maxY),
                lastNodeWithIndex
            )
        }
    }

    func continuousHeightRelativeToNodeIndex(_ fixedNodeIndex: Int) -> CGFloat {
        let fixedIndex = self.nodes[fixedNodeIndex].index!

        var height: CGFloat = 0.0

        if fixedNodeIndex != 0 {
            var upperIndex = fixedIndex
            for i in (0..<fixedNodeIndex).reversed() {
                if let index = self.nodes[i].index {
                    if index == upperIndex - 1 {
                        height += self.nodes[i].frame.size.height
                        upperIndex = index
                    } else {
                        break
                    }
                }
            }
        }

        if fixedNodeIndex != self.nodes.count - 1 {
            var lowerIndex = fixedIndex
            for i in (fixedNodeIndex + 1)..<self.nodes.count {
                if let index = self.nodes[i].index {
                    if index == lowerIndex + 1 {
                        height += self.nodes[i].frame.size.height
                        lowerIndex = index
                    } else {
                        break
                    }
                }
            }
        }

        return height
    }

    mutating func insertNode(
        _ itemIndex: Int, node: QueueLocalObject<HYListViewItemNode>,
        layout: HYListViewItemNodeLayout,
        apply: @escaping () -> (Signal<Void, NoError>?, (HYListViewItemApply) -> Void),
        offsetDirection: HYListViewInsertionOffsetDirection, animated: Bool,
        operations: inout [HYListViewStateOperation], itemCount: Int
    ) {
        let (insertionOrigin, insertionIndex) = self.nodeInsertionPointAndIndex(itemIndex)

        let nodeOrigin: CGPoint
        switch offsetDirection {
        case .up:
            nodeOrigin = CGPoint(
                x: insertionOrigin.x, y: insertionOrigin.y - (animated ? 0.0 : layout.size.height))
        case .down:
            nodeOrigin = insertionOrigin
        }

        let nodeFrame = CGRect(
            origin: nodeOrigin,
            size: CGSize(width: layout.size.width, height: animated ? 0.0 : layout.size.height))

        operations.append(
            .insertNode(
                index: insertionIndex, offsetDirection: offsetDirection, animated: animated,
                node: node, layout: layout, apply: apply))
        self.nodes.insert(
            .node(index: itemIndex, frame: nodeFrame, referenceNode: nil, newNode: node),
            at: insertionIndex)

        if !animated {
            switch offsetDirection {
            case .up:
                var i = insertionIndex - 1
                while i >= 0 {
                    var frame = self.nodes[i].frame
                    frame.origin.y -= nodeFrame.size.height
                    self.nodes[i].frame = frame
                    i -= 1
                }
            case .down:
                var i = insertionIndex + 1
                while i < self.nodes.count {
                    var frame = self.nodes[i].frame
                    frame.origin.y += nodeFrame.size.height
                    self.nodes[i].frame = frame
                    i += 1
                }
            }
        }

        var previousIndex: Int?
        for node in self.nodes {
            if let index = node.index {
                if let currentPreviousIndex = previousIndex {
                    if index <= currentPreviousIndex {
                        hyListTrace("index <= previousIndex + 1")
                        break
                    }
                    previousIndex = index
                } else {
                    previousIndex = index
                }
            }
        }

        if self.scrollPosition != nil {
            self.fixScrollPosition(itemCount)
        }
    }

    mutating func removeNodeAtIndex(
        _ index: Int, direction: HYListViewItemOperationDirectionHint?,
        removal: HYListViewDeleteItem.Removal, operations: inout [HYListViewStateOperation]
    ) {
        let node = self.nodes[index]
        if case .node(_, _, let referenceNode, _) = node {
            let nodeFrame = node.frame
            self.nodes.remove(at: index)
            let offsetDirection: HYListViewInsertionOffsetDirection
            if let direction = direction {
                offsetDirection = HYListViewInsertionOffsetDirection(direction)
            } else {
                if nodeFrame.maxY < self.itemOffsetInsets.top + CGFloat.ulpOfOne {
                    offsetDirection = .down
                } else {
                    offsetDirection = .up
                }
            }
            operations.append(.remove(index: index, offsetDirection: offsetDirection))

            if let referenceNode = referenceNode, removal != .immediate {
                self.nodes.insert(.placeholder(frame: nodeFrame), at: index)
                operations.append(
                    .insertDisappearingPlaceholder(
                        index: index, referenceNode: referenceNode,
                        offsetDirection: offsetDirection.inverted(),
                        empty: removal == .collapseEmptySpace))
            } else {
                if nodeFrame.maxY > self.itemOffsetInsets.top - CGFloat.ulpOfOne {
                    if let direction = direction,
                        direction == .down
                            && node.frame.minY < self.visibleSize.height
                                - self.itemOffsetInsets.bottom + CGFloat.ulpOfOne
                    {
                        for i in (0..<index).reversed() {
                            var frame = self.nodes[i].frame
                            frame.origin.y += nodeFrame.size.height
                            self.nodes[i].frame = frame
                        }
                    } else {
                        for i in index..<self.nodes.count {
                            var frame = self.nodes[i].frame
                            frame.origin.y -= nodeFrame.size.height
                            self.nodes[i].frame = frame
                        }
                    }
                } else if index != 0 {
                    for i in (0..<index).reversed() {
                        var frame = self.nodes[i].frame
                        frame.origin.y += nodeFrame.size.height
                        self.nodes[i].frame = frame
                    }
                }
            }
        } else {
            assertionFailure()
        }
    }

    mutating func updateNodeAtItemIndex(
        _ itemIndex: Int, layout: HYListViewItemNodeLayout,
        direction: HYListViewItemOperationDirectionHint?, isAnimated: Bool,
        apply: @escaping () -> (Signal<Void, NoError>?, (HYListViewItemApply) -> Void),
        operations: inout [HYListViewStateOperation]
    ) {
        var i = -1
        for node in self.nodes {
            i += 1
            if node.index == itemIndex {
                if !isAnimated {
                    let offsetDirection: HYListViewInsertionOffsetDirection
                    if let direction = direction {
                        offsetDirection = HYListViewInsertionOffsetDirection(direction)
                    } else {
                        // 与 replayOperations 一样按新行高判断。可见行变高时只移动后续行，
                        // 否则多张相册同时展开会把倒序列表中的最新消息误判为屏外节点。
                        offsetDirection =
                            node.frame.minY + layout.size.height < self.itemOffsetInsets.top
                            ? .up : .down
                    }

                    switch offsetDirection {
                    case .up:
                        let offsetDelta = -(layout.size.height - node.frame.size.height)
                        var updatedFrame = node.frame
                        updatedFrame.origin.y += offsetDelta
                        updatedFrame.size.height = layout.size.height
                        self.nodes[i].frame = updatedFrame

                        for j in 0..<i {
                            var frame = self.nodes[j].frame
                            frame.origin.y += offsetDelta
                            self.nodes[j].frame = frame
                        }
                    case .down:
                        let offsetDelta = layout.size.height - node.frame.size.height
                        var updatedFrame = node.frame
                        updatedFrame.size.height = layout.size.height
                        self.nodes[i].frame = updatedFrame

                        for j in i + 1..<self.nodes.count {
                            var frame = self.nodes[j].frame
                            frame.origin.y += offsetDelta
                            self.nodes[j].frame = frame
                        }
                    }

                    operations.append(.updateLayout(index: i, layout: layout, apply: apply))
                } else {
                    operations.append(.updateLayout(index: i, layout: layout, apply: apply))
                }

                break
            }
        }
    }
}

enum HYListViewStateOperation {
    case insertNode(
        index: Int, offsetDirection: HYListViewInsertionOffsetDirection, animated: Bool,
        node: QueueLocalObject<HYListViewItemNode>, layout: HYListViewItemNodeLayout,
        apply: () -> (Signal<Void, NoError>?, (HYListViewItemApply) -> Void))
    case insertDisappearingPlaceholder(
        index: Int, referenceNode: QueueLocalObject<HYListViewItemNode>,
        offsetDirection: HYListViewInsertionOffsetDirection, empty: Bool)
    case remove(index: Int, offsetDirection: HYListViewInsertionOffsetDirection)
    case remap([Int: Int])
    case updateLayout(
        index: Int, layout: HYListViewItemNodeLayout,
        apply: () -> (Signal<Void, NoError>?, (HYListViewItemApply) -> Void))
}
