import UIKit
@_exported import HYUIOverlay

/// 居中弹窗入口。由当前可见控制器负责展示，支持嵌入自定义视图和异步操作。
@MainActor
public enum HYAlert {
    /// 在当前窗口展示弹窗。
    ///
    /// - Parameters:
    ///   - host: 已位于窗口中且没有进行其他转场的页面。
    ///   - design: 本次展示使用的配置快照。
    ///   - title: 可选标题，由宿主提供本地化文案。
    ///   - message: 可选说明，长内容可随卡片滚动。
    ///   - content: 插入说明与操作区之间的自定义视图，请提供可计算的高度。
    ///   - layout: 本次按钮排列偏好，省略时读取设计配置。
    ///   - actions: 至少提供一个操作，建议包含取消操作。
    ///   - onClose: 关闭结束后接收原因。闭包需要访问宿主时建议弱引用。
    /// - Returns: 可主动关闭的句柄。宿主忙碌或操作列表为空时返回 `nil`。
    @discardableResult
    public static func show(from host: UIViewController, design: HYDesign = .current, title: String? = nil,
                            message: String? = nil, content: UIView? = nil,
                            layout: HYDesign.Layout? = nil, actions: [HYAction],
                            onClose: ((HYOverlayHandle.Reason) -> Void)? = nil) -> HYOverlayHandle? {
        HYOverlayHandle.presentCard(from: host, design: design, bottom: false, title: title,
                                    message: message, content: content, layout: layout,
                                    actions: actions, onClose: onClose)
    }
}
