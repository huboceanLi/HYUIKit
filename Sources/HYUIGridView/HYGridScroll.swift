@_spi(Engine) import HYUIScrollCore

/// 单向加载配置。
public typealias HYGridRefresh = HYScrollRefresh
/// 自定义加载视图。
public typealias HYGridRefreshIndicator = HYScrollRefreshIndicator
/// 加载指示器状态。
public typealias HYGridRefreshState = HYScrollRefreshState
/// 单次加载凭据。
public typealias HYGridRefreshRequest = HYScrollRefreshRequest
/// 加载结果。
public typealias HYGridRefreshResult = HYScrollRefreshResult
/// 滚动锚点边缘。
public typealias HYGridAnchorEdge = HYScrollAnchorEdge
/// 稳定标识与相对位移。
public typealias HYGridAnchor<ID: Hashable> = HYScrollAnchor<ID>
/// 视口两端的资源预取。
public typealias HYGridPrefetch<Model> = HYScrollPrefetch<Model>
/// 滚动事件。
public typealias HYGridScrollEvent = HYScrollEvent
/// 选择规则。
public typealias HYGridSelection<Model> = HYScrollSelection<Model>
