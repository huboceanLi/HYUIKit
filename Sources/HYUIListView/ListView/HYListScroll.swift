@_spi(Engine) import HYUIScrollCore

/// 单向加载配置。
public typealias HYListRefresh = HYScrollRefresh
/// 自定义加载视图。
public typealias HYListRefreshIndicator = HYScrollRefreshIndicator
/// 加载指示器状态。
public typealias HYListRefreshState = HYScrollRefreshState
/// 单次加载凭据。
public typealias HYListRefreshRequest = HYScrollRefreshRequest
/// 加载结果。
public typealias HYListRefreshResult = HYScrollRefreshResult
/// 滚动锚点边缘。
public typealias HYListAnchorEdge = HYScrollAnchorEdge
/// 稳定标识与相对位移。
public typealias HYListAnchor<ID: Hashable> = HYScrollAnchor<ID>
/// 视口两端的资源预取。
public typealias HYListPrefetch<Model> = HYScrollPrefetch<Model>
/// 滚动事件。
public typealias HYListScrollEvent = HYScrollEvent
/// 选择规则。
public typealias HYListSelection<Model> = HYScrollSelection<Model>

typealias ListRefreshCoordinator = ScrollRefreshCoordinator
typealias ListRefreshEdge = ScrollRefreshEdge
typealias ListSelectionState<Model: Identifiable> = ScrollSelectionState<Model>
