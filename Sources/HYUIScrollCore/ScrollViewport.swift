import UIKit

/// 以视口哪一端的行作为阅读位置。
public enum HYScrollAnchorEdge {
    /// 保留首个可见行的上边缘。
    case top
    /// 保留最后一个可见行的下边缘。
    case bottom
}

/// 以稳定 ID 保存阅读位置。可在重新创建列表后交给 restoreAnchor。
public struct HYScrollAnchor<ID: Hashable>: Equatable {
    /// 业务行的稳定标识。
    public let id: ID
    /// 定位时使用的视口边缘。
    public let edge: HYScrollAnchorEdge
    /// 行边缘相对视口同一边缘的位移，单位为点，向下为正。
    public let offset: CGFloat

    /// 创建一个锚点。默认将指定行对齐视口顶部，非有限位移视为零。
    public init(id: ID, edge: HYScrollAnchorEdge = .top, offset: CGFloat = 0) {
        self.id = id
        self.edge = edge
        self.offset = offset.isFinite ? offset : 0
    }
}

/// 预取已提交的数据所需的资源，例如缩略图。不会主动请求下一页。
public struct HYScrollPrefetch<Model> {
    @_spi(Engine) public let rows: Int
    @_spi(Engine) public let start: @MainActor ([Model]) -> Void
    @_spi(Engine) public let cancel: @MainActor ([Model]) -> Void

    /// 在视口前后各预取 rows 行，默认 6 行，非正数关闭。回调只包含发生变化的模型。
    /// 行变为可见、移出预取范围、内容改变或列表离窗时取消旧预取。可见行应独立持有其资源请求。
    public init(
        rows: Int = 6, start: @escaping @MainActor ([Model]) -> Void,
        cancel: @escaping @MainActor ([Model]) -> Void
    ) {
        self.rows = max(0, rows)
        self.start = start
        self.cancel = cancel
    }
}

/// 列表的滚动事件。原生偏移可能因虚拟化而重置，保存阅读位置请使用锚点。
public enum HYScrollEvent {
    /// 用户开始拖动。
    case willBeginDragging
    /// 原生滚动位置变化。deltaY 是引擎重设坐标之前的实际纵向位移，向上浏览旧位置时为负。
    case didScroll(contentOffset: CGPoint, deltaY: CGFloat)
    /// 即将松手。包含原生速度及考虑上下拉留位后的目标位置。
    case willEndDragging(velocity: CGPoint, targetContentOffset: CGPoint)
    /// 用户已松手。
    case didEndDragging(willDecelerate: Bool)
    /// 即将开始惯性滚动。
    case willBeginDecelerating
    /// 惯性滚动结束。
    case didEndDecelerating
    /// 原生或列表定位动画结束。
    case didEndScrollingAnimation
}
