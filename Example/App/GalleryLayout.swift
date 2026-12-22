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
