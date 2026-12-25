import HYUIDesign
import UIKit

/// 页面和窗口共用可用区域计算，子视图只在各自的坐标系里排版。
@MainActor
enum GalleryLayout {
    static func content(
        in view: UIView, maxWidth: CGFloat = 720, horizontal: CGFloat = 16, vertical: CGFloat = 12
    ) -> CGRect {
        let area = HYViewport.resolve(in: view).frame
        let width = max(0, min(maxWidth, area.width - horizontal * 2))
        let height = max(0, area.height - vertical * 2)
        return CGRect(
            x: area.midX - width / 2, y: area.midY - height / 2, width: width, height: height)
    }

    static func height(of view: UIView, width: CGFloat) -> CGFloat {
        guard width > 0 else { return 0 }
        let fit = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return max(0, ceil(fit.height))
    }
}

/// 文案可换行，开关保持系统尺寸并始终放在阅读方向的末端。
final class GallerySwitchRow: UIView {
    let label: UILabel
    let toggle = UISwitch()

    init(label: UILabel) {
        self.label = label
        super.init(frame: .zero)
        label.numberOfLines = 0
        label.isAccessibilityElement = false
        addSubview(label)
        addSubview(toggle)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func labelWidth(_ width: CGFloat) -> CGFloat {
        max(0, width - toggle.intrinsicContentSize.width - 12)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let height = GalleryLayout.height(of: label, width: labelWidth(size.width))
        return CGSize(
            width: size.width, height: max(44, toggle.intrinsicContentSize.height, height))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let size = toggle.intrinsicContentSize
        toggle.frame = CGRect(
            x: rtl ? 0 : max(0, bounds.width - size.width), y: (bounds.height - size.height) / 2,
            width: size.width, height: size.height)
        let width = labelWidth(bounds.width)
        label.frame = CGRect(
            x: rtl ? bounds.width - width : 0, y: 0, width: width, height: bounds.height)
    }
}

/// 等宽操作按钮。宽度不足时改为纵向，测量和实际排版使用同一个判断。
final class GalleryActionRow: UIView {
    private let buttons: [UIButton]
    private let spacing: CGFloat = 12
    var minimumButtonHeight: CGFloat = 44 {
        didSet { if minimumButtonHeight != oldValue { setNeedsLayout() } }
    }

    init(_ buttons: [UIButton]) {
        self.buttons = buttons
        super.init(frame: .zero)
        for button in buttons { addSubview(button) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func metrics(width: CGFloat) -> (vertical: Bool, size: CGSize) {
        let count = CGFloat(max(1, buttons.count))
        let column = max(0, (width - (count - 1) * spacing) / count)
        let vertical =
            traitCollection.preferredContentSizeCategory.isAccessibilityCategory
            || buttons.contains { $0.intrinsicContentSize.width + 16 > column }
        let buttonWidth = vertical ? width : column
        var height = minimumButtonHeight
        for button in buttons {
            height = max(height, GalleryLayout.height(of: button, width: buttonWidth))
        }
        return (vertical, CGSize(width: buttonWidth, height: height))
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        guard !buttons.isEmpty else { return .zero }
        let layout = metrics(width: size.width)
        let rows = layout.vertical ? CGFloat(buttons.count) : 1
        return CGSize(width: size.width, height: rows * layout.size.height + (rows - 1) * spacing)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let layout = metrics(width: bounds.width)
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        for (index, button) in buttons.enumerated() {
            let column = rtl ? buttons.count - index - 1 : index
            let x = layout.vertical ? 0 : CGFloat(column) * (layout.size.width + spacing)
            let y = layout.vertical ? CGFloat(index) * (layout.size.height + spacing) : 0
            button.bounds.size = layout.size
            button.center = CGPoint(x: x + layout.size.width / 2, y: y + layout.size.height / 2)
        }
    }
}

/// 使用内容的 sizeThatFits 统一计算滚动页、分组卡片和弹层的自然高度。
/// 开启并排宽度后，仅在窗口放得下全部列时平分空间，原有子视图始终保留。
final class GalleryColumn: UIView {
    var spacing: CGFloat = 0 {
        didSet { if oldValue != spacing { invalidateContent() } }
    }
    var insets: NSDirectionalEdgeInsets = .zero {
        didSet { if oldValue != insets { invalidateContent() } }
    }
    var splitWidth: CGFloat? {
        didSet { if oldValue != splitWidth { invalidateContent() } }
    }

    init(_ children: [UIView] = [], spacing: CGFloat = 0, splitWidth: CGFloat? = nil) {
        self.spacing = spacing
        self.splitWidth = splitWidth
        super.init(frame: .zero)
        for child in children { addSubview(child) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // 展开详情和重新填充示例时，尺寸变化需要同步到外层滚动容器或面板。
    func invalidateContent() {
        invalidateIntrinsicContentSize()
        setNeedsLayout()
        var parent = superview
        while let current = parent, !(current is UIWindow) {
            current.setNeedsLayout()
            if current.next is UIViewController { break }
            parent = current.superview
        }
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: arrange(width: size.width, apply: false))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        _ = arrange(width: bounds.width, apply: true)
    }

    private func arrange(width: CGFloat, apply: Bool) -> CGFloat {
        let children = subviews.filter { !$0.isHidden }
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let available = max(0, width - insets.leading - insets.trailing)
        let split =
            splitWidth.map { available >= $0 } == true
            && !traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let count = CGFloat(max(1, children.count))
        let cellWidth = split ? max(0, available - (count - 1) * spacing) / count : available
        var height = insets.top
        for (index, child) in children.enumerated() {
            let childHeight = GalleryLayout.height(of: child, width: cellWidth)
            let leading = insets.leading + (split ? CGFloat(index) * (cellWidth + spacing) : 0)
            let y = split ? insets.top : height + (index == 0 ? 0 : spacing)
            if apply {
                child.frame = CGRect(
                    x: rtl ? width - leading - cellWidth : leading,
                    y: y, width: cellWidth, height: childHeight)
                child.setNeedsLayout()
            }
            height = max(height, y + childHeight)
        }
        return height + insets.bottom
    }
}

/// 一侧按内容测量，另一侧占满剩余空间。适合开关、角标、箭头和固定尺寸的色块。
final class GalleryPair: UIView {
    private let content: UIView
    private let accessory: UIView
    private let atStart: Bool
    private let spacing: CGFloat
    var minimumHeight: CGFloat = 0
    var accessoryWidth: CGFloat?

    convenience init(_ content: UIView, trailing: UIView, spacing: CGFloat = 8) {
        self.init(content, accessory: trailing, atStart: false, spacing: spacing)
    }

    convenience init(leading: UIView, _ content: UIView, spacing: CGFloat = 8) {
        self.init(content, accessory: leading, atStart: true, spacing: spacing)
    }

    private init(_ content: UIView, accessory: UIView, atStart: Bool, spacing: CGFloat) {
        self.content = content
        self.accessory = accessory
        self.atStart = atStart
        self.spacing = spacing
        super.init(frame: .zero)
        addSubview(content)
        addSubview(accessory)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func measures(width: CGFloat) -> (content: CGSize, accessory: CGSize) {
        let fit = accessory.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        let naturalWidth = max(fit.width, accessory.intrinsicContentSize.width)
        let accessorySize =
            accessory.isHidden
            ? .zero
            : CGSize(
                width: min(width, max(0, accessoryWidth ?? naturalWidth)),
                height: max(0, fit.height, accessory.intrinsicContentSize.height))
        let contentWidth = max(
            0, width - accessorySize.width - (accessorySize.width > 0 ? spacing : 0))
        let fitHeight = GalleryLayout.height(of: content, width: contentWidth)
        let contentSize = CGSize(
            width: contentWidth,
            height: content is UIControl ? max(fitHeight, minimumHeight) : fitHeight)
        return (contentSize, accessorySize)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let sizes = measures(width: size.width)
        return CGSize(
            width: size.width,
            height: max(minimumHeight, sizes.content.height, sizes.accessory.height))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let sizes = measures(width: bounds.width)
        let accessoryOnLeft = atStart != (effectiveUserInterfaceLayoutDirection == .rightToLeft)
        content.frame = CGRect(
            x: accessoryOnLeft ? bounds.width - sizes.content.width : 0,
            y: bounds.midY - sizes.content.height / 2,
            width: sizes.content.width, height: sizes.content.height)
        accessory.frame = CGRect(
            x: accessoryOnLeft ? 0 : bounds.width - sizes.accessory.width,
            y: bounds.midY - sizes.accessory.height / 2,
            width: sizes.accessory.width, height: sizes.accessory.height)
    }
}

/// 需要固定高度的预览使用独立宿主。指定宽度时在可用空间内居中。
final class GallerySlot: UIView {
    private let content: UIView
    private let slotHeight: CGFloat
    private let slotWidth: CGFloat?

    init(_ content: UIView, height: CGFloat, width: CGFloat? = nil) {
        self.content = content
        self.slotHeight = height
        self.slotWidth = width
        super.init(frame: .zero)
        addSubview(content)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: min(size.width, slotWidth ?? size.width), height: slotHeight)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = sizeThatFits(bounds.size)
        content.frame = CGRect(
            x: bounds.midX - size.width / 2, y: 0, width: size.width,
            height: min(size.height, bounds.height))
    }
}
