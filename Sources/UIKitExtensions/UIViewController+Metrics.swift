import UIKit

/// 从页面所属容器或容器自身读取系统栏高度，单位为点。建议在布局完成后读取。
/// 查询不会主动加载容器视图。安全区可能已避让系统栏，计算内容高度时避免重复扣减。
@MainActor
public extension UIViewController {
    /// 当前导航栏的实际高度，包含展开的大标题区域，不额外加上状态栏高度。
    /// 没有导航容器、容器视图尚未加载或导航栏隐藏时返回 0。
    var navigationBarHeight: CGFloat {
        guard let navigation = (self as? UINavigationController) ?? navigationController,
              navigation.isViewLoaded, !navigation.isNavigationBarHidden else { return 0 }
        let bar = navigation.navigationBar
        return bar.isHidden ? 0 : bar.bounds.height
    }

    /// 当前标签栏的实际高度，保留系统已计入栏内的安全区。标签栏的位置由系统决定。
    /// 没有标签容器、容器视图尚未加载或标签栏隐藏时返回 0。
    var tabBarHeight: CGFloat {
        guard let tabs = (self as? UITabBarController) ?? tabBarController,
              tabs.isViewLoaded else { return 0 }
        #if compiler(>=6.0)
        if #available(iOS 18.0, *), tabs.isTabBarHidden { return 0 }
        #endif
        let bar = tabs.tabBar
        return bar.isHidden ? 0 : bar.bounds.height
    }
}
