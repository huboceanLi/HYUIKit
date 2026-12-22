import UIKit

/// 按当前窗口所属场景读取显示信息，支持多窗口和外接屏幕。
@MainActor
public extension UIWindow {
    /// 系统状态栏管理器提供的原始矩形。状态栏隐藏或场景不可用时返回 `.zero`。
    /// 仅需高度时可直接读取继承自 `UIView` 的 `statusBarHeight`。
    var statusBarFrame: CGRect { windowScene?.statusBarManager?.statusBarFrame ?? .zero }

    /// 所属屏幕的尺寸，单位为点。未连接场景时返回 `.zero`。
    /// 分屏和可缩放窗口内的页面布局请使用 `windowSize` 或容器的 `bounds`。
    var screenSize: CGSize { windowScene?.screen.bounds.size ?? .zero }

    /// 所属屏幕的显示倍率。未连接场景时使用窗口的显示倍率，倍率未指定时回退到 1。
    var screenScale: CGFloat {
        let scale = windowScene?.screen.scale ?? traitCollection.displayScale
        return scale > 0 ? scale : 1
    }

    /// 一个渲染像素对应的点数。例如在 2 倍屏幕上，单像素分隔线的高度为 0.5 点。
    var pixel: CGFloat { 1 / screenScale }
}
