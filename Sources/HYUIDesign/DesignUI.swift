import UIKit

/// 颜色标识。优先通过语义角色取色，也可以传入项目现有的 Figma 键。
public struct HYColor: RawRepresentable {
    /// 保留设计稿原始大小写，查找时不自动转换。
    public let rawValue: String

    /// 创建自定义色键。实际色值在 `HYDesign.color(_:)` 中解析。
    public init(rawValue: String) { self.rawValue = rawValue }

    /// 品牌主色，常用于主要操作和高亮状态。
    public static let primary = Self(rawValue: "primary")

    /// 品牌色背景上的文字和图标色。
    public static let onPrimary = Self(rawValue: "onPrimary")

    /// 正文和标题的前景色。
    public static let textPrimary = Self(rawValue: "textPrimary")

    /// 说明、时间和次要信息的前景色。
    public static let textSecondary = Self(rawValue: "textSecondary")

    /// 卡片等内容表面使用的背景色。
    public static let background = Self(rawValue: "background")

    /// 页面底色，通常位于卡片下方。
    public static let canvas = Self(rawValue: "canvas")

    /// 危险操作与错误提示色。
    public static let destructive = Self(rawValue: "destructive")
}

/// 描述字体规格。先选择字体族、字号和字重，再由当前设计快照生成 `UIFont`。
///
/// 例如 `design.font(HYFont.f17.bold)` 使用项目默认字体，`HYFont.family("Brand").f15.medium` 指定字体族。
public struct HYFont {
    /// 完整的字体请求，保留基础字号、字重、可选字体族和缩放偏好。
    public struct Spec {
        let size: CGFloat
        let weight: UIFont.Weight
        let family: String?
        let fixed: Bool
    }

    /// 已选定字号的中间值。继续选择字重即可得到 `Spec`。
    public struct Size {
        let value: CGFloat
        let family: String?
        let fixed: Bool
        private func spec(_ weight: UIFont.Weight) -> Spec {
            Spec(size: value, weight: weight, family: family, fixed: fixed)
        }

        /// 常规字重，对应字体配置的 `regular`。
        public var regular: Spec { spec(.regular) }

        /// 中等字重，对应 `medium`。
        public var medium: Spec { spec(.medium) }

        /// 半粗体，对应 `semibold`。
        public var semibold: Spec { spec(.semibold) }

        /// 粗体，对应 `bold`。
        public var bold: Spec { spec(.bold) }
    }
    private let family: String?
    private let isFixed: Bool
    private init(_ name: String?, fixed: Bool = false) { family = name; isFixed = fixed }

    /// 选择 `font.families` 中的字体族键，具体字体文件由宿主注册。
    public static func family(_ name: String) -> Self { Self(name) }

    /// 忽略项目默认字体族，使用系统字体。
    public static let system = Self("system")

    /// 以默认字体族创建固定字号规格。仅用于确需保持尺寸的元素。
    public static let fixed = Self(nil, fixed: true)

    /// 保留已选字体族，关闭本次请求的动态字号缩放。
    public var fixed: Self { Self(family, fixed: true) }

    /// 在已选字体族下指定基础字号，单位为点。
    public func size(_ value: CGFloat) -> Size { Size(value: value, family: family, fixed: isFixed) }

    /// 使用项目默认字体族和任意基础字号。
    public static func size(_ value: CGFloat) -> Size { Self(nil).size(value) }

    /// 默认字体族 13 pt，适用于辅助说明。
    public static var f13: Size { size(13) }

    /// 默认字体族 15 pt，适用于次级内容。
    public static var f15: Size { size(15) }

    /// 默认字体族 17 pt，适用于正文和操作标题。
    public static var f17: Size { size(17) }

    /// 在已选字体族和缩放规则下使用 13 pt。
    public var f13: Size { size(13) }

    /// 在已选字体族和缩放规则下使用 15 pt。
    public var f15: Size { size(15) }

    /// 在已选字体族和缩放规则下使用 17 pt。
    public var f17: Size { size(17) }
}

@MainActor
public extension HYDesign {
    /// 解析语义或原始色键。项目提供的明暗色随视图外观切换，缺失的键使用 UIKit 备用色。
    func color(_ key: HYColor) -> UIColor {
        guard let pair = palette[key.rawValue] else {
            switch key.rawValue {
            case "primary": return .systemBlue
            case "onPrimary": return .white
            case "textSecondary": return .secondaryLabel
            case "background": return .secondarySystemGroupedBackground
            case "canvas": return .systemGroupedBackground
            case "destructive": return .systemRed
            default: return .label
            }
        }
        func parse(_ hex: String) -> UIColor {
            guard let bits = UInt32(hex.dropFirst(), radix: 16) else { return .label }
            func channel(_ shift: Int) -> CGFloat { CGFloat((bits >> shift) & 255) / 255 }
            // 八位色值沿用 #AARRGGBB 顺序，透明度在最高字节。
            return UIColor(red: channel(16), green: channel(8), blue: channel(0),
                           alpha: hex.count == 9 ? channel(24) : 1)
        }
        let light = parse(pair.light), dark = parse(pair.dark)
        return UIColor { $0.userInterfaceStyle == .dark ? dark : light }
    }

    /// 将规格解析为字体。缺少对应字重或宿主未注册字体时，回退到同字号、同字重的系统字体。
    /// - Parameter style: 动态字号缩放曲线，默认按正文缩放。
    func font(_ spec: HYFont.Spec, style: UIFont.TextStyle = .body) -> UIFont {
        let weight: String
        switch spec.weight {
        case .medium: weight = "medium"
        case .semibold: weight = "semibold"
        case .bold: weight = "bold"
        default: weight = "regular"
        }
        let family = spec.family ?? fonts.defaultFamily
        let size = spec.size * (spec.fixed ? 1 : fonts.appScale)
        let base = fonts.families[family]?[weight].flatMap { UIFont(name: $0, size: size) }
            ?? UIFont.systemFont(ofSize: size, weight: spec.weight)
        return spec.fixed || !fonts.dynamicType ? base : UIFontMetrics(forTextStyle: style).scaledFont(for: base)
    }

    /// 生成可换行的标签。调用者传入本地化后的文本，固定字号标签不会跟随系统缩放。
    func label(_ text: String, _ spec: HYFont.Spec, color key: HYColor = .textPrimary) -> HYAdaptiveLabel {
        let label = HYAdaptiveLabel()
        label.text = text
        label.numberOfLines = 0
        label.font = font(spec)
        label.adjustsFontForContentSizeCategory = fonts.dynamicType && !spec.fixed
        label.textColor = color(key)
        return label
    }
}

/// 主操作、次要操作、危险操作和取消。角色影响前景和背景色，弹层还用取消角色响应退出手势。
public enum HYButtonRole { case primary, secondary, destructive, cancel }

@MainActor
public extension HYDesign {
    /// 独立按钮与弹层共用的加载圆环。仅安装 Design 时没有这份可选资源。
    static func buttonLoadingImage(scale: CGFloat? = nil) -> UIImage? {
        let scale = scale ?? UITraitCollection.current.displayScale
        for host in [Bundle(for: ResourceToken.self), Bundle.main] {
            guard let url = host.url(forResource: "HYUIButtonLoadingResources", withExtension: "bundle"),
                  let bundle = Bundle(url: url) else { continue }
            for factor in (scale >= 3 ? [3, 2] : [2, 3]) {
                guard let path = bundle.path(forResource: "HYButtonLoading@\(factor)x", ofType: "png"),
                      let image = UIImage(contentsOfFile: path) else { continue }
                return image.withRenderingMode(.alwaysTemplate)
            }
        }
        return nil
    }

    /// 供原生 UIButton 和独立按钮组件共用，弹层不依赖按钮子库。
    func buttonStyle(_ title: String, role: HYButtonRole) -> UIButton.Configuration {
        let strong = role == .primary || role == .destructive
        let fill = color(role == .destructive ? .destructive : HYColor(rawValue: components.button.backgroundColor))
        var style = UIButton.Configuration.filled()
        style.title = title
        style.baseBackgroundColor = strong ? fill : color(.textPrimary).withAlphaComponent(0.08)
        style.baseForegroundColor = strong ? color(.onPrimary) : color(.textPrimary)
        style.titleLineBreakMode = .byWordWrapping
        style.titleAlignment = .center
        style.cornerStyle = .fixed
        style.background.cornerRadius = components.button.cornerRadius
        // 按钮在高亮、禁用和加载时会重新生成标题属性，使用转换器保留设计字重。
        style.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var result = attributes
            result.font = self.font(HYFont.f17.semibold)
            return result
        }
        return style
    }
}

// MARK: - 安全区、键盘与系统预留区域

@MainActor
public extension HYViewport {
    /// 让两个内容区随外屏、内屏和窗口缩放切换排列。保留原视图，避免打断输入和进行中的操作。
    /// 在宿主布局回调中调用。辅助功能大字号始终按单列阅读。
    @available(*, deprecated, message: "请使用 HYLayout 按容器可用空间设置 Frame")
    func arrange(_ sections: UIStackView) {
        let split = supportsColumns && !sections.traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let axis: NSLayoutConstraint.Axis = split ? .horizontal : .vertical
        let distribution: UIStackView.Distribution = split ? .fillEqually : .fill
        let alignment: UIStackView.Alignment = split ? .top : .fill
        if sections.axis != axis { sections.axis = axis }
        if sections.distribution != distribution { sections.distribution = distribution }
        if sections.alignment != alignment { sections.alignment = alignment }
    }

    /// 在展示或布局时读取最新几何信息。不同窗口分开计算，不读取设备名称或主屏尺寸。
    static func resolve(in host: UIView, preferBottom: Bool = false) -> Self {
        // Catalyst 首次布局时，系统布局指南可能仍是上一轮的尺寸。
        var available = host.bounds.inset(by: host.safeAreaInsets)
        let keyboard = host.keyboardLayoutGuide.layoutFrame
        if !keyboard.isEmpty && keyboard.intersects(available) {
            available.size.height = max(0, keyboard.minY - available.minY)
        }
        var reserved: [CGRect] = []
        #if compiler(>=6.4.1) && !targetEnvironment(macCatalyst)
        if #available(iOS 27.1, *) {
            // 只查询活动区域。Duo 完全展开后折痕不再分隔内容，外屏相机等遮挡仍需避开。
            reserved = (host.reservedRegions(kind: .division) + host.reservedRegions(kind: .occlusion)).map(\.frame)
        }
        #endif
        return Self(bounds: host.bounds, available: available,
                    regularWidth: host.traitCollection.horizontalSizeClass == .regular,
                    reserved: reserved, preferBottom: preferBottom)
    }
}

// 布局参考视图已经缩进到安全区，宿主安全区变小时它自身的 insets 可能始终为零。
// 由占满宿主的透明视图接收变化，保留 HYContentArea 对外的可用区域语义。
private final class SafeAreaObserver: UIView {
    weak var area: HYContentArea?

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        area?.setNeedsLayout()
    }
}

/// 跟随宿主的安全区、键盘和可用窗口更新。移除时同时停止监听。
@MainActor
public final class HYContentArea: UIView {
    private let preferBottom: Bool
    private let observer = SafeAreaObserver()

    /// Frame 容器可在这里更新同一宿主中的兄弟视图。矩形使用宿主坐标系。
    public var onLayout: ((CGRect) -> Void)? {
        didSet { setNeedsLayout() }
    }

    /// 安装一个透明、不响应交互的布局参考视图。
    public init(in host: UIView, preferBottom: Bool = false) {
        self.preferBottom = preferBottom
        super.init(frame: HYViewport.resolve(in: host, preferBottom: preferBottom).frame)
        isUserInteractionEnabled = false
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        observer.area = self
        observer.isUserInteractionEnabled = false
        observer.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.insertSubview(self, at: 0)
    }

    public override func didMoveToSuperview() {
        super.didMoveToSuperview()
        observer.removeFromSuperview()
        for event in [
            UIResponder.keyboardWillChangeFrameNotification,
            UIResponder.keyboardDidChangeFrameNotification,
        ] {
            NotificationCenter.default.removeObserver(self, name: event, object: nil)
            guard superview != nil else { continue }
            NotificationCenter.default.addObserver(
                self, selector: #selector(keyboardChanged), name: event, object: nil)
        }
        guard let host = superview else { return }
        observer.frame = host.bounds
        host.insertSubview(observer, belowSubview: self)
        setNeedsLayout()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    @objc private func keyboardChanged() {
        setNeedsLayout()
        superview?.setNeedsLayout()
    }

    public override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        guard let host = superview else { return }
        let area = HYViewport.resolve(in: host, preferBottom: preferBottom).frame
        if frame != area { frame = area }
        onLayout?(area)
    }
}

@MainActor
extension UIView {
    /// 在指定宽度下测量宿主提供的内容。仅查询已有的外部布局，不向内容添加约束。
    public func hyContentHeight(for width: CGFloat) -> CGFloat {
        guard width > 0 else { return 0 }
        if !constraints.isEmpty {
            let fitting = systemLayoutSizeFitting(
                CGSize(width: width, height: 0),
                withHorizontalFittingPriority: .required,
                verticalFittingPriority: .fittingSizeLevel)
            if fitting.height.isFinite && fitting.height > 0 { return ceil(fitting.height) }
        }
        let size = sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        if size.height.isFinite && size.height < .greatestFiniteMagnitude && size.height > 0 {
            return ceil(size.height)
        }
        return max(0, ceil(intrinsicContentSize.height))
    }
}
