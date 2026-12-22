import UIKit

/// 安全区随视图层级和布局变化。建议在布局回调中读取，或在 `safeAreaInsetsDidChange()` 中响应变化。
@MainActor
public extension UIView {
    /// 当前视图顶部需要避让的距离，可能已经包含导航栏。
    var safeAreaTop: CGFloat { safeAreaInsets.top }

    /// 当前视图底部需要避让的距离，可能已经包含标签栏。
    var safeAreaBottom: CGFloat { safeAreaInsets.bottom }

    /// 当前视图左侧需要避让的距离。
    var safeAreaLeft: CGFloat { safeAreaInsets.left }

    /// 当前视图右侧需要避让的距离。
    var safeAreaRight: CGFloat { safeAreaInsets.right }

    /// 当前视图本地坐标系中的安全区矩形。此处只读取 UIKit 安全区，不额外扣除键盘高度。
    var safeAreaFrame: CGRect { safeAreaLayoutGuide.layoutFrame }

    /// 当前安全区的可用宽度，已扣除左右边距。
    var safeAreaWidth: CGFloat { safeAreaFrame.width }

    /// 当前安全区的可用高度，已扣除上下边距。
    var safeAreaHeight: CGFloat { safeAreaFrame.height }

    /// 所属窗口的实际尺寸，随分屏和窗口缩放变化。尚未加入窗口时返回 `.zero`。
    var windowSize: CGSize { hostingWindow?.bounds.size ?? .zero }

    /// 所属窗口的安全区边距。子视图可能已经避让了部分区域，布局时避免重复扣减。
    /// 尚未加入窗口时返回 `.zero`。
    var windowSafeAreaInsets: UIEdgeInsets { hostingWindow?.safeAreaInsets ?? .zero }

    /// 所属场景的状态栏高度。状态栏隐藏或窗口未连接场景时返回 0。
    /// 视图和窗口共用此属性，布局避让请优先使用当前视图的安全区。
    var statusBarHeight: CGFloat { hostingWindow?.statusBarFrame.height ?? 0 }

    private var hostingWindow: UIWindow? { (self as? UIWindow) ?? window }
}
