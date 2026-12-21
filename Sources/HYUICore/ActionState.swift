import Foundation

/// 每次展示独立持有一个状态。由调用方串行更新，防止重复提交和重复回调。
public struct HYActionState {
    /// 可操作 → 提交中 → 关闭中 → 已关闭。提交失败可回到可操作状态。
    public enum Phase { case ready, busy, closing, closed }

    /// 当前阶段。外部通过下方方法切换状态。
    public private(set) var phase = Phase.ready

    /// 创建准备接收首次点击的状态。
    public init() {}

    /// 尝试开始提交。仅返回 `true` 时发起异步任务。
    public mutating func begin() -> Bool {
        guard phase == .ready else { return false }
        phase = .busy
        return true
    }

    /// 提交失败后解锁。若已开始关闭，迟到的失败结果不会使弹层重新可点。
    public mutating func retry() {
        if phase == .busy { phase = .ready }
    }

    /// 请求关闭，允许打断提交。仅首次成功的调用方负责取消任务并启动退出动画。
    public mutating func close() -> Bool {
        guard phase == .ready || phase == .busy else { return false }
        phase = .closing
        return true
    }

    /// 退出完成后调用。首次从关闭中进入已关闭时返回 `true`，此时可发送关闭回调。
    public mutating func finish() -> Bool {
        guard phase == .closing else { return false }
        phase = .closed
        return true
    }
}
