import UIKit

/// 单个方向的加载配置。分别赋给列表的 pullToRefresh 或 loadMore 即可启用。
public struct HYScrollRefresh {
    let threshold: CGFloat
    let height: CGFloat
    let timeout: TimeInterval?
    let makeIndicator: (@MainActor () -> any HYScrollRefreshIndicator)?
    let action: @MainActor (HYScrollRefreshRequest) -> Void

    /// 创建一次松手触发的加载，也可以通过列表方法直接触发。
    ///
    /// - Parameters:
    ///   - threshold: 松手所需的实际越界距离，单位为点。非正值或非有限值回退到 60。
    ///   - height: 指示器高度，也是手势触发后为加载保留的空间。单位为点，非正值或非有限值回退到 52。
    ///   - timeout: 超时秒数，默认 30。nil 关闭超时，非正值或非有限值回退到 30。
    ///   - makeIndicator: 按需为每个列表、每个方向创建独立视图，省略时使用系统图标和转圈。
    ///   - action: 在主线程开始加载。列表持有闭包，请弱引用宿主，并在结果返回后调用 request.finish。
    public init(
        threshold: CGFloat = 60, height: CGFloat = 52, timeout: TimeInterval? = 30,
        makeIndicator: (@MainActor () -> any HYScrollRefreshIndicator)? = nil,
        action: @escaping @MainActor (HYScrollRefreshRequest) -> Void
    ) {
        self.threshold = threshold.isFinite && threshold > 0 ? threshold : 60
        self.height = height.isFinite && height > 0 ? height : 52
        self.timeout = timeout.map { $0.isFinite && $0 > 0 ? $0 : 30 }
        self.makeIndicator = makeIndicator
        self.action = action
    }
}

/// 一次加载的结果。
public enum HYScrollRefreshResult: Equatable {
    /// 成功。下拉成功后重新允许分页。
    case success
    /// 失败，保留原分页状态，下一次操作可重试。
    case failure
    /// 成功且没有下一页，阻止继续上拉和预加载。
    case noMoreData
}

/// 由列表维护的指示器状态。
public enum HYScrollRefreshState: Equatable {
    /// 已收起，停止动画并清理临时状态。
    case idle
    /// 尚未达到阈值，进度在 0 到 1 之间。
    case pulling(progress: CGFloat)
    /// 已达到阈值，松手触发，回拉可撤销。
    case ready
    /// 请求进行中。
    case loading
    /// 展示本次结果。到达末页后再次上拉也会收到 noMoreData。
    case finished(HYScrollRefreshResult)
}

/// 自定义上下拉视图。列表负责定位和复用，视图不拦截行交互。
@MainActor
public protocol HYScrollRefreshIndicator: UIView {
    /// 状态变化时更新内容。拖动期间会连续收到进度，应复用已有子视图。
    func update(_ state: HYScrollRefreshState)
}

/// 仅对应一次加载的凭据。请在主线程提交结果，过期请求不能修改新数据。
@MainActor
public final class HYScrollRefreshRequest {
    private weak var owner: ScrollRefreshCoordinator?
    private var timer: DispatchWorkItem?
    private var cancellation: (() -> Void)?

    init(owner: ScrollRefreshCoordinator, timeout: TimeInterval?) {
        self.owner = owner
        if let timeout {
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.owner?.complete(self, result: .failure, timedOut: true, updates: {})
            }
            timer = work
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: work)
        }
    }

    /// 请求仍在等待结果。最终提交请使用 finish，避免检查与写入之间请求失效。
    public var isActive: Bool { owner?.current === self }

    /// 注册底层任务的取消操作。被取代、超时或列表取消时调用一次，正常完成时直接释放。
    public func onCancel(_ cancel: @escaping () -> Void) {
        if isActive { cancellation = cancel }
    }

    /// 仅第一次有效回调同步执行 updates，适合在其中更新游标、数据源并调用 list.apply。
    /// 已取消、超时、重复或晚到的回调返回 false，不执行 updates。
    @discardableResult
    public func finish(_ result: HYScrollRefreshResult = .success, updates: () -> Void = {}) -> Bool
    {
        owner?.complete(self, result: result, updates: updates) ?? false
    }

    /// 主动放弃本次请求，不改变分页状态。对过期请求无效。
    public func cancel() {
        if isActive { owner?.cancel() }
    }

    // 先断开请求和计时器，再进入业务闭包。取消网络任务本身也可能同步回调 finish。
    func invalidate() -> (() -> Void)? {
        owner = nil
        timer?.cancel()
        timer = nil
        defer { cancellation = nil }
        return cancellation
    }
}
