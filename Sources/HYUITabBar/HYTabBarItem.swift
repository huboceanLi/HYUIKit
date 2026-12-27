import UIKit
@_exported import HYUIDesign

/// 每项只覆盖需要定制的字段，其余依次继承底栏配置和当前设计快照。
public struct HYTabBarItemStyle {
    public var normalColor: UIColor?
    public var selectedColor: UIColor?
    public var titleColor: UIColor?
    public var selectedTitleColor: UIColor?
    public var font: HYFont.Spec?
    public var selectedFont: HYFont.Spec?
    public var imageSize: CGSize?
    public var spacing: CGFloat?

    public init() {}
}

/// 自定义气泡外观。未提供时，数字和红点沿用 HYBadgeView 的尺寸、颜色及动效。
public struct HYTabBarBadgeStyle {
    public var maximumCount = 99
    public var dotSize: CGFloat = 8
    public var backgroundColor: UIColor?
    public var textColor: UIColor?
    public var font = HYFont.system.fixed.size(11).semibold

    public init() {}
}

/// 悬浮底栏配置。宿主可在运行时修改，项目和页面实例保持不变。
public struct HYTabBarConfiguration {
    /// 标题和文字角标共用开关。自定义视图仍由宿主控制。
    public var adjustsLineHeightForContent = true
    /// 胶囊高度，不含上方渐变延伸与底部留白。紧凑横屏使用 48 点。
    public var height: CGFloat = 62
    /// 原生玻璃的染色或旧系统的半透明面板色。留空时跟随浅深色外观。
    public var backgroundColor: UIColor?
    /// 自定义胶囊轮廓线。关闭时保留材质自身的边缘高光。
    public var separatorColor: UIColor?
    public var showsSeparator = false
    public var itemStyle = HYTabBarItemStyle()
    public var badgeStyle: HYTabBarBadgeStyle?
    public var badgeOffset = UIOffset.zero
    /// 只控制切换页面时的淡入。默认立即替换页面，图标动画单独播放。
    public var animatesPageChanges = false
    public var doubleTapInterval: TimeInterval = 0.3
    public var longPressDuration: TimeInterval = 0.5

    public init() {}
}

/// 非正数和空字符串隐藏。数字上限只影响显示，读屏始终读出实际未读数。
public enum HYTabBarBadge: Equatable {
    case none
    case dot
    case count(Int)
    case text(String)

    public var isVisible: Bool {
        switch self {
        case .none: return false
        case .dot: return true
        case .count(let count): return count > 0
        case .text(let text): return !text.isEmpty
        }
    }
}

/// 自定义内容和角标的展示状态，标题已按当前作用域翻译。
public struct HYTabBarItemState {
    public let id: String
    public let title: String
    public let isSelected: Bool
    public let isEnabled: Bool
    public let badge: HYTabBarBadge
    public let snapshot: HYDesignSnapshot
    public let tintColor: UIColor
    public let titleColor: UIColor
    public let font: UIFont
    public let allowsMotion: Bool
}

/// 业务可提供任意 UIView 子类。外层控件统一处理点击、长按、禁用和读屏。
/// 自定义角标视图还需返回有效的 intrinsicContentSize 或 sizeThatFits。
@MainActor
public protocol HYTabBarContent where Self: UIView {
    func update(_ state: HYTabBarItemState)
}

/// 一个稳定的 id 对应一个缓存页面。闭包由底栏持有，引用宿主时请使用弱引用。
public struct HYTabBarItem {
    /// JSON 由业务提供。资源名可以带 .json；解析失败时回退到静态图。
    public enum Animation {
        case named(String, bundle: Bundle = .main)
        case data(Data)
    }

    public let id: String
    /// 国际化键。没有翻译时使用原文。
    public var title: String
    public var image: UIImage?
    public var selectedImage: UIImage?
    /// 选中时播放一次。未选中时优先展示 image，缺省使用动画首帧。
    public var animation: Animation?
    /// 需要按普通色和选中色渲染的 Lottie 颜色路径，例如 **.Fill 1.Color。
    /// 非空时两层使用同源动画。留空保留 JSON 原色和普通态静态图。
    public var animationColorKeypaths: [String] = []
    public var badge: HYTabBarBadge
    public var isEnabled = true
    /// 纯操作项不创建页面，点击时保留原选中项。
    public var isAction = false
    public var style = HYTabBarItemStyle()
    public var badgeStyle: HYTabBarBadgeStyle?
    public var badgeOffset: UIOffset?
    /// 普通层和选中层各调用一次，工厂应返回两个独立视图。角标只创建一次。
    /// 重复返回同一个视图时只显示业务选中态，不对该视图做局部变色。
    public var customView: (@MainActor () -> HYTabBarContent)?
    public var customBadgeView: (@MainActor () -> HYTabBarContent)?
    let makePage: (@MainActor () -> UIViewController)?

    /// 独立视图或纯操作项可以省略页面工厂。控制器中的普通项首次选中时才创建页面。
    public init(id: String, title: String, image: UIImage? = nil, selectedImage: UIImage? = nil,
                animation: Animation? = nil, badge: HYTabBarBadge = .none,
                makePage: (@MainActor () -> UIViewController)? = nil) {
        self.id = id
        self.title = title
        self.image = image
        self.selectedImage = selectedImage
        self.animation = animation
        self.badge = badge
        self.makePage = makePage
    }

    /// 允许用业务的字符串枚举声明页面，存储和回调统一使用 rawValue。
    public init<ID: RawRepresentable>(id: ID, title: String, image: UIImage? = nil, selectedImage: UIImage? = nil,
                                      animation: Animation? = nil, badge: HYTabBarBadge = .none,
                                      makePage: (@MainActor () -> UIViewController)? = nil) where ID.RawValue == String {
        self.init(id: id.rawValue, title: title, image: image, selectedImage: selectedImage,
                  animation: animation, badge: badge, makePage: makePage)
    }
}
