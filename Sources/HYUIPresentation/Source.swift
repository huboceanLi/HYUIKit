import UIKit
@_exported import HYUIDesign

/// 局部、弱引用的来源。转场返回时重新查询，避免将动画指向已复用的旧视图。
@MainActor
public enum HYPresentationSource {
    /// 提供当前视图。复用单元格已对应其他数据时应返回 `nil`。
    case view(() -> UIView?)
    /// 提供当前栏按钮。导航栏重新配置后应按稳定标识重新查找。
    case item(() -> UIBarButtonItem?)

    /// 弱引用一个固定来源视图。对于可复用视图，宜改用 `view` 闭包校验身份。
    public static func anchor(_ view: UIView) -> Self { .view { [weak view] in view } }

    /// 先验证来源再创建弹出框，避免来源失效时 UIKit 已经缓存了错误的展示控制器。
    public func preparePopover(_ target: UIViewController, from presenter: UIViewController) -> UIPopoverPresentationController? {
        guard let window = presenter.viewIfLoaded?.window else { return nil }
        switch self {
        case .item(let resolve):
            guard let item = resolve() else { return nil }
            target.modalPresentationStyle = .popover
            let popover = target.popoverPresentationController
            popover?.barButtonItem = item
            return popover
        case .view(let resolve):
            guard let source = resolve(), source.window === window, !source.isHidden,
                  source.alpha > 0, !source.bounds.isEmpty else { return nil }
            target.modalPresentationStyle = .popover
            let popover = target.popoverPresentationController
            popover?.sourceView = source
            popover?.sourceRect = source.bounds
            return popover
        }
    }

    /// 在 push 或 present 前设置转场来源，不主动展示页面。
    ///
    /// `popover` 为真时仅设置锚点。普通视图缩放需要 iOS 18，栏按钮缩放需要 iOS 26。
    /// 开启减弱动态效果或系统不支持时，保留默认转场。
    public func prepare(_ target: UIViewController, from presenter: UIViewController, popover: Bool = false) {
        if popover {
            _ = preparePopover(target, from: presenter)
            return
        }
        guard let window = presenter.viewIfLoaded?.window else { return }
        switch self {
        case .item(let resolve):
            guard resolve() != nil else { return }
            #if compiler(>=6.2)
            if #available(iOS 26, *), !UIAccessibility.isReduceMotionEnabled {
                target.preferredTransition = .zoom(sourceBarButtonItemProvider: { _ in resolve() })
            }
            #endif
        case .view(let resolve):
            // 多窗口下不能将另一个窗口的视图当作当前面板或动画的定位基准。
            guard let source = resolve(), source.window === window else { return }
            #if compiler(>=6.0)
            if #available(iOS 18, *), !UIAccessibility.isReduceMotionEnabled {
                target.preferredTransition = .zoom(sourceViewProvider: { [weak window] _ in
                    // 返回时屏幕可能已折叠或重排，原视图离开窗口后放弃缩放定位。
                    guard let window, let view = resolve(), view.window === window, !view.isHidden else { return nil }
                    return view
                })
            }
            #endif
        }
    }
}
