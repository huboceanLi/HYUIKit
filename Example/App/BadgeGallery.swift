import UIKit
import HYUIKit

/// 同一个未读状态分别用于图标覆盖和普通列表行，不依赖按钮。
final class BadgeGallery: GalleryPage {
    override var updatesInPlace: Bool { true }

    override func render() {
        nav.configure(title: "HYBadgeView", scroll: .fixed)
        addThemeControls()

        let icon = UIImageView(image: UIImage(systemName: "bell.fill"))
        icon.contentMode = .scaleAspectFit
        let overlay = HYBadgeView(.count(10))
        let preview = BadgePreview(icon: icon, badge: overlay)
        section("通知", [preview])

        let title = view.hyDesignSource().label("消息", HYFont.f17.regular)
        let inline = HYBadgeView(.count(10))
        let row = GalleryPair(title, trailing: inline, spacing: 12)
        section("未读角标", [row], gap: 16)

        let choices: [HYBadgeView.Badge] = [.none, .dot, .count(1), .count(10), .count(99), .count(128)]
        let titles = ["0", "●", "1", "10", "99", "128"]
        let picker = UISegmentedControl(items: titles)
        picker.selectedSegmentIndex = 3
        view.hyDesignSource().bind(picker) { control, value, _ in
            control.accessibilityLabel = value.text("未读数量")
            control.applyGalleryStyle(value, titles: titles)
        }
        picker.addAction(
            UIAction { [weak picker, weak preview, weak row, weak overlay, weak inline] _ in
                guard let index = picker?.selectedSegmentIndex, choices.indices.contains(index)
                else { return }
                overlay?.badge = choices[index]
                inline?.badge = choices[index]
                preview?.setNeedsLayout()
                row?.setNeedsLayout()
            }, for: .valueChanged)
        section("未读数量", [picker, hint("选择红点或数字，同时查看图标和列表行的角标。选择 0 清除。")], gap: 12)
    }
}

private final class BadgePreview: UIView {
    private let icon: UIImageView
    private let badge: HYBadgeView

    init(icon: UIImageView, badge: HYBadgeView) {
        self.icon = icon
        self.badge = badge
        super.init(frame: .zero)
        addSubview(icon)
        addSubview(badge)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: 76)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(44, bounds.width, bounds.height)
        icon.bounds.size = CGSize(width: side, height: side)
        icon.center = CGPoint(x: bounds.midX, y: bounds.midY)
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        badge.bounds.size = badge.intrinsicContentSize
        badge.center = CGPoint(x: rtl ? icon.frame.minX : icon.frame.maxX, y: icon.frame.minY + 4)
    }
}
