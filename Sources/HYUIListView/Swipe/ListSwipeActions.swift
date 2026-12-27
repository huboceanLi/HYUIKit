import UIKit

/// 侧滑后显示的单个操作。默认以系统按钮展示，调用方也可替换整个按钮内容。
public struct HYListSwipeAction {
    /// 仅控制默认图文按钮在行高不足时是否给文字腾出空间。
    public var adjustsLineHeightForContent = true
    let title: String
    let image: UIImage?
    let backgroundColor: UIColor
    let foregroundColor: UIColor
    let width: CGFloat
    let makeContentView: (() -> UIView)?
    let handler: () -> Void

    /// 创建操作。闭包由行持有，引用控制器时注意避免循环引用。
    ///
    /// - Parameters:
    ///   - title: 操作名称。自定义内容时仍作为读屏和辅助操作名称。
    ///   - image: 默认内容的可选图标，空间不足时优先保留文字。
    ///   - backgroundColor: 按钮底色，可传入动态颜色。
    ///   - foregroundColor: 默认文字和图标颜色。
    ///   - width: 期望宽度，单位为点。默认 80，非有限值回退到默认值。窄窗下按可用空间缩放。
    ///   - makeContentView: 仅在露出该侧时创建全尺寸内容，每次返回独立的视图。
    ///     视图只负责展示，点击、指针、键盘及辅助操作由外层按钮统一处理。
    ///   - handler: 用户激活操作后调用一次，默认收起该行。数据更新由调用方负责。
    public init(
        title: String, image: UIImage? = nil, backgroundColor: UIColor = .systemBlue,
        foregroundColor: UIColor = .white, width: CGFloat = 80,
        makeContentView: (() -> UIView)? = nil, handler: @escaping () -> Void
    ) {
        self.title = title
        self.image = image
        self.backgroundColor = backgroundColor
        self.foregroundColor = foregroundColor
        self.width = width.isFinite ? max(44, width) : 80
        self.makeContentView = makeContentView
        self.handler = handler
    }
}

/// 自定义视图可选择接收该侧的展开进度，例如同步业务动画。普通 UIView 无需实现。
@MainActor
public protocol HYListSwipeActionContent: AnyObject {
    /// 主线程回调。0 为关闭，1 为完全展开。移出操作区前重置为 0。
    func updateRevealProgress(_ progress: CGFloat)
}

/// 一行的两侧操作。按界面阅读方向区分首尾，每侧的第一个操作位于外边缘。
public struct HYListSwipeActions {
    let leading: [HYListSwipeAction]
    let trailing: [HYListSwipeAction]
    let allowsFullSwipe: Bool

    /// 配置任意一侧或两侧。空数组禁用对应方向，均为空时不安装手势。
    ///
    /// - Parameters:
    ///   - leading: 从起始边向内滑动时露出的操作，左到右布局下为右滑。
    ///   - trailing: 从结束边向内滑动时露出的操作，左到右布局下为左滑。
    ///   - allowsFullSwipe: 默认关闭。开启后，越过整行阈值并松手会执行该侧第一个操作。
    public init(
        leading: [HYListSwipeAction] = [], trailing: [HYListSwipeAction] = [],
        allowsFullSwipe: Bool = false
    ) {
        self.leading = leading
        self.trailing = trailing
        self.allowsFullSwipe = allowsFullSwipe
    }

    var isEmpty: Bool { leading.isEmpty && trailing.isEmpty }

    func actions(onLeft: Bool, rightToLeft: Bool) -> [HYListSwipeAction] {
        onLeft != rightToLeft ? leading : trailing
    }
}

/// 侧滑手势的触点限制。单行触点数量与跨行并发独立配置。
public struct HYListSwipeTouchPolicy: Equatable {
    /// 同一行允许的手指数，默认仅单指。
    public let touchesPerRow: ClosedRange<Int>
    /// 是否允许在不同行同时拖动并保留多个展开的操作区。默认关闭。
    public let allowsSimultaneousRows: Bool

    /// 使用 1...2 接受单指或双指，2...2 则要求双指起滑。小于 1 的边界按 1 处理。
    public init(touchesPerRow: ClosedRange<Int> = 1...1, allowsSimultaneousRows: Bool = false) {
        self.touchesPerRow = max(1, touchesPerRow.lowerBound)...max(1, touchesPerRow.upperBound)
        self.allowsSimultaneousRows = allowsSimultaneousRows
    }
}

/// 将两个方向都换算成向外展开的正距离，松手、取消与整行操作共用一套判定。
struct ListSwipeMotion {
    enum Destination: Equatable {
        case closed, open, perform
    }

    let rowWidth: CGFloat
    let menuWidth: CGFloat
    let allowsFullSwipe: Bool

    init(rowWidth: CGFloat, actions: [HYListSwipeAction], allowsFullSwipe: Bool) {
        self.rowWidth = rowWidth
        let requested = actions.reduce(CGFloat.zero) { $0 + min($1.width, rowWidth) }
        menuWidth = min(requested, max(0, rowWidth - 44))
        self.allowsFullSwipe = allowsFullSwipe && menuWidth > 0
    }

    var fullSwipeThreshold: CGFloat { max(rowWidth * 0.75, menuWidth + 32) }

    func displayedDistance(_ distance: CGFloat) -> CGFloat {
        let distance = max(0, distance)
        guard !allowsFullSwipe, distance > menuWidth else { return min(distance, rowWidth) }
        let extra = distance - menuWidth
        return menuWidth + 32 * extra / (extra + 96)
    }

    func destination(distance: CGFloat, velocity: CGFloat, cancelled: Bool) -> Destination {
        guard !cancelled, menuWidth > 0, distance > 0 else { return .closed }
        if velocity < -300 { return .closed }
        if allowsFullSwipe && distance >= fullSwipeThreshold { return .perform }
        if velocity > 300 || distance >= menuWidth / 2 { return .open }
        return .closed
    }
}
