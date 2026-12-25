import UIKit

/// 在当前容器坐标系里依次分配矩形。只计算 Frame，不持有视图，也不改变宿主布局。
public struct HYLayout {
    /// 未被占用的区域。所有分配都以剩余空间为上限。
    public private(set) var remaining: CGRect
    /// leading 和 trailing 的物理方向。
    public let direction: UIUserInterfaceLayoutDirection

    /// 裁掉方向性内边距。负数、非有限长度按零处理。
    public init(
        _ bounds: CGRect, insets: NSDirectionalEdgeInsets = .zero,
        direction: UIUserInterfaceLayoutDirection = .leftToRight
    ) {
        self.direction = direction
        if bounds.isNull || bounds.isInfinite || !bounds.origin.x.isFinite
            || !bounds.origin.y.isFinite
        {
            remaining = .zero
        } else {
            remaining = CGRect(
                origin: bounds.origin,
                size: CGSize(
                    width: Self.length(bounds.size.width), height: Self.length(bounds.size.height)))
        }
        takeTop(insets.top)
        takeBottom(insets.bottom)
        takeLeading(insets.leading)
        takeTrailing(insets.trailing)
    }

    /// 每次布局从容器读取方向和可用区域，安全区按需扣除一次。
    @MainActor public init(
        in view: UIView, safeArea: Bool = false, insets: NSDirectionalEdgeInsets = .zero
    ) {
        self.init(
            safeArea ? view.bounds.inset(by: view.safeAreaInsets) : view.bounds,
            insets: insets, direction: view.effectiveUserInterfaceLayoutDirection)
    }

    private static func length(_ value: CGFloat) -> CGFloat {
        value.isFinite ? max(0, value) : 0
    }

    private mutating func take(_ length: CGFloat, edge: CGRectEdge) -> CGRect {
        let vertical = edge == .minYEdge || edge == .maxYEdge
        let amount = min(Self.length(length), vertical ? remaining.height : remaining.width)
        let parts = remaining.divided(atDistance: amount, from: edge)
        remaining = parts.remainder
        return parts.slice
    }

    /// 从顶部取一行。忽略返回值即可留出间距。
    @discardableResult public mutating func takeTop(_ height: CGFloat) -> CGRect {
        take(height, edge: .minYEdge)
    }

    /// 从底部取一行。
    @discardableResult public mutating func takeBottom(_ height: CGFloat) -> CGRect {
        take(height, edge: .maxYEdge)
    }

    /// 从阅读起始侧取一列。
    @discardableResult public mutating func takeLeading(_ width: CGFloat) -> CGRect {
        take(width, edge: direction == .rightToLeft ? .maxXEdge : .minXEdge)
    }

    /// 从阅读结束侧取一列。
    @discardableResult public mutating func takeTrailing(_ width: CGFloat) -> CGRect {
        take(width, edge: direction == .rightToLeft ? .minXEdge : .maxXEdge)
    }

    /// 按剩余宽度测量视图，向上取整后分配高度。调用方负责设置视图 Frame。
    @MainActor public mutating func takeTop(fitting view: UIView) -> CGRect {
        guard !remaining.isEmpty else { return takeTop(0) }
        return takeTop(ceil(view.sizeThatFits(remaining.size).height))
    }

    /// 在剩余区域等分列，按阅读方向返回，保留原区域。间距过大时优先保证不越界。
    public func columns(_ count: Int, spacing: CGFloat = 0) -> [CGRect] {
        guard count > 0 else { return [] }
        let gaps = CGFloat(count - 1)
        let gap = min(Self.length(spacing), remaining.width / max(1, gaps))
        let width = max(0, (remaining.width - gap * gaps) / CGFloat(count))
        var row = self
        return (0..<count).map { index in
            if index > 0 { row.takeLeading(gap) }
            return index == count - 1 ? row.remaining : row.takeLeading(width)
        }
    }
}
