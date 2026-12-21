import Foundation
import HYSwiftSignalKit
import UIKit

public enum HYListViewItemUpdateAnimation {
    case none
    case system(duration: Double, transition: HYControlledTransition)
    case crossfade

    public var isAnimated: Bool {
        if case .none = self {
            return false
        } else {
            return true
        }
    }

    public var animator: HYControlledTransitionAnimator {
        switch self {
        case .none:
            return HYControlledTransition.LegacyAnimator(duration: 0.0, curve: .linear)
        case .system(_, let transition):
            return transition.animator
        case .crossfade:
            return HYControlledTransition.LegacyAnimator(duration: 0.0, curve: .linear)
        }
    }

    public var transition: HYContainedViewLayoutTransition {
        switch self {
        case .none, .crossfade:
            return .immediate
        case .system(_, let transition):
            return transition.legacyAnimator.transition
        }
    }
}

/// 布局结果应用到主线程时的时间信息与偏移方向。
public final class HYListViewItemApply {
    public let timestamp: Double?
    public private(set) var invertOffsetDirection: Bool = false

    public init(timestamp: Double? = nil) {
        self.timestamp = timestamp
    }

    public func setInvertOffsetDirection() {
        self.invertOffsetDirection = true
    }
}

/// 描述一行的测量与视图更新。仅在需要自行管理节点时实现此协议。
public protocol HYListViewItem: AnyObject {
    /// 相邻行布局依赖的所有字段。没有依赖时返回 `.noNeighborInfluence`。
    var neighborDescriptor: HYAnyEquatable { get }

    /// 创建并测量新节点。通过 completion 交回节点，UIKit 操作放入最后的应用闭包。
    func nodeConfiguredForParams(
        async: @escaping (@escaping () -> Void) -> Void, params: HYListViewItemLayoutParams,
        synchronousLoads: Bool, neighbors: HYListViewItemNeighbors,
        completion:
            @escaping (
                HYListViewItemNode,
                @escaping () -> (Signal<Void, NoError>?, (HYListViewItemApply) -> Void)
            ) -> Void)

    /// 重新测量已有节点。仅在主线程读取 node()，每次测量应恰好完成一次。
    func updateNode(
        async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> HYListViewItemNode,
        params: HYListViewItemLayoutParams, neighbors: HYListViewItemNeighbors,
        animation: HYListViewItemUpdateAnimation,
        completion:
            @escaping (HYListViewItemNodeLayout, @escaping (HYListViewItemApply) -> Void) -> Void)

    var accessoryItem: HYListViewAccessoryItem? { get }
    var headerAccessoryItem: HYListViewAccessoryItem? { get }
    var selectable: Bool { get }
    var approximateHeight: CGFloat { get }
    var pinToEdgeWithInset: Bool { get }

    func selected(listView: HYListViewProtocol)
}

extension HYListViewItem {
    public var accessoryItem: HYListViewAccessoryItem? {
        return nil
    }

    public var headerAccessoryItem: HYListViewAccessoryItem? {
        return nil
    }

    public var selectable: Bool {
        return false
    }

    public var approximateHeight: CGFloat {
        return 44.0
    }

    public var pinToEdgeWithInset: Bool {
        return false
    }

    public func selected(listView: HYListViewProtocol) {
    }

    public func performSecondaryAction(listView: HYListViewProtocol) {
    }
}
