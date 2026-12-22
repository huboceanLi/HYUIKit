import UIKit

/// 每次更新的标题位置。矩形使用分段栏的可见坐标，索引始终按数据顺序（包括 RTL）。
public struct HYListSegmentIndicatorContext {
    /// 起始分类的数据下标。
    public let fromIndex: Int
    /// 目标分类的数据下标。停稳时等于起始分类。
    public let toIndex: Int
    /// 起始标题的完整区域。
    public let fromFrame: CGRect
    /// 目标标题的完整区域。
    public let toFrame: CGRect
    /// 当前相邻两页间的进度，范围 0...1。停稳时归零。
    public let progress: CGFloat
}

/// 自定义视图可选实现。外层已负责跟随标题移动和缩放，业务只需更新内部绘制。
@MainActor
public protocol HYListSegmentIndicatorContent: AnyObject {
    /// 在分页、标题栏滚动、尺寸或主题变化时调用。复用子视图，避免在此处重新加载数据。
    func updateIndicator(_ context: HYListSegmentIndicatorContext)
}

/// 分段栏的选中标记。默认颜色来自分段列表的 tintColor。
public struct HYListSegmentIndicator: Equatable {
    enum Style: Equatable {
        case underline(width: CGFloat, height: CGFloat, radius: CGFloat, bottom: CGFloat)
        case capsule(UIEdgeInsets)
        case custom(UIView)
        case none
    }

    let style: Style
    let color: UIColor?

    /// 隐藏标记，保留标题选中效果。
    public static let none = Self(style: .none, color: nil)
    /// 默认短线。
    public static let underline = Self.underline(width: 32)
    /// 默认浅色胶囊。
    public static let capsule = Self.capsule(color: nil)

    /// 配置短线。尺寸单位为点，宽高限制在标题区域内，圆角默认取高度的一半。
    public static func underline(
        width: CGFloat = 32, height: CGFloat = 3, cornerRadius: CGFloat? = nil,
        bottomInset: CGFloat = 1, color: UIColor? = nil
    ) -> Self {
        let height = height.isFinite ? max(0, height) : 3
        let radius = cornerRadius ?? height / 2
        return Self(
            style: .underline(
                width: width.isFinite ? max(0, width) : 32, height: height,
                radius: radius.isFinite ? max(0, radius) : height / 2,
                bottom: bottomInset.isFinite ? max(0, bottomInset) : 1), color: color)
    }

    /// 自定义胶囊底色和内边距。颜色包含透明度，省略时使用强调色的 14% 不透明度。
    public static func capsule(
        color: UIColor? = nil, insets: UIEdgeInsets = .init(top: 5, left: 4, bottom: 5, right: 4)
    ) -> Self {
        Self(style: .capsule(insets), color: color)
    }

    /// 使用一份独立的业务视图，尺寸随两端标题插值。视图位于文字下方，不接收点击。
    public static func custom(_ view: UIView) -> Self {
        Self(style: .custom(view), color: nil)
    }
}
