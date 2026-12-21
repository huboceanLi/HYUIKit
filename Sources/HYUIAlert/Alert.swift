import UIKit
@_exported import HYUIOverlay

/// 居中弹窗入口。由当前可见控制器负责展示，支持嵌入自定义视图和异步操作。
@MainActor
public enum HYAlert {
    static let resources: Bundle? = {
        #if SWIFT_PACKAGE
        return .module
        #else
        for host in [Bundle(for: HYAlertCheckbox.self), Bundle.main] {
            if let url = host.url(forResource: "HYUIAlertResources", withExtension: "bundle"),
               let bundle = Bundle(url: url) { return bundle }
        }
        return nil
        #endif
    }()

    /// 在当前窗口展示弹窗。
    ///
    /// - Parameters:
    ///   - host: 已位于窗口中且没有进行其他转场的页面。
    ///   - design: 本次展示使用的配置快照。
    ///   - title: 可选标题，由宿主提供本地化文案。
    ///   - message: 可选说明，长正文优先在操作区上方滚动。
    ///   - content: 插入说明与操作区之间的自定义视图，须尚未加入视图层级且高度可计算。
    ///   - layout: 本次按钮排列偏好，省略时读取设计配置。
    ///   - actions: 至少提供一个操作，建议包含取消操作。
    ///   - onClose: 关闭结束后接收原因。闭包需要访问宿主时建议弱引用。
    /// - Returns: 可主动关闭的句柄。宿主忙碌、内容已有父视图或操作列表为空时返回 `nil`。
    @discardableResult
    public static func show(from host: UIViewController, design: HYDesign = .current, title: String? = nil,
                            message: String? = nil, content: UIView? = nil,
                            layout: HYDesign.Layout? = nil, actions: [HYAction],
                            onClose: ((HYOverlayHandle.Reason) -> Void)? = nil) -> HYOverlayHandle? {
        show(from: host, design: design, title: title, message: message, content: content,
             layout: layout, options: .init(), actions: actions, onClose: onClose)
    }

    /// 在原有弹窗的基础上指定图标、富文本、正文对齐方式和遮罩关闭行为。
    /// 富文本优先于普通正文。点遮罩关闭只回传 backdrop，不执行取消按钮上的操作。
    /// 返回的句柄可通过 setActionEnabled(_:at:) 联动输入校验和操作按钮。
    @discardableResult
    public static func show(from host: UIViewController, design: HYDesign = .current, title: String? = nil,
                            message: String? = nil, content: UIView? = nil,
                            layout: HYDesign.Layout? = nil, options: HYAlertOptions, actions: [HYAction],
                            onClose: ((HYOverlayHandle.Reason) -> Void)? = nil) -> HYOverlayHandle? {
        let checkbox = content is HYAlertCheckbox
        let indicator = resources.flatMap { bundle -> HYOverlayHandle.SubmitIndicator? in
            guard let image = UIImage(named: "HYAlertLoading", in: bundle, compatibleWith: host.traitCollection) else { return nil }
            return (image, checkbox ? 18 : 24, checkbox ? 0.45 : 0)
        }
        return HYOverlayHandle.presentCard(from: host, design: design, bottom: false, title: title,
                                           message: message, content: content, layout: layout,
                                           options: options, actions: actions, submitIndicator: indicator, onClose: onClose)
    }
}
