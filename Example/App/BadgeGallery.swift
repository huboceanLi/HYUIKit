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
        let preview = UIView()
        for child in [icon, overlay] {
            preview.addSubview(child)
            child.translatesAutoresizingMaskIntoConstraints = false
        }
        NSLayoutConstraint.activate([
            preview.heightAnchor.constraint(equalToConstant: 76),
            icon.widthAnchor.constraint(equalToConstant: 44),
            icon.heightAnchor.constraint(equalTo: icon.widthAnchor),
            icon.centerXAnchor.constraint(equalTo: preview.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: preview.centerYAnchor),
            overlay.centerXAnchor.constraint(equalTo: icon.trailingAnchor),
            overlay.centerYAnchor.constraint(equalTo: icon.topAnchor, constant: 4)
        ])
        section("通知", [preview])

        let title = view.hyDesignSource().label("消息", HYFont.f17.regular)
        let inline = HYBadgeView(.count(10))
        let row = UIStackView(arrangedSubviews: [title, inline])
        row.alignment = .center
        row.spacing = 12
        section("未读角标", [row], gap: 16)

        let choices: [HYBadgeView.Badge] = [.none, .dot, .count(1), .count(10), .count(99), .count(128)]
        let titles = ["0", "●", "1", "10", "99", "128"]
        let picker = UISegmentedControl(items: titles)
        picker.selectedSegmentIndex = 3
        view.hyDesignSource().bind(picker) { control, value, _ in
            control.accessibilityLabel = value.text("未读数量")
            control.applyGalleryStyle(value, titles: titles)
        }
        picker.addAction(UIAction { [weak picker, weak overlay, weak inline] _ in
            guard let index = picker?.selectedSegmentIndex, choices.indices.contains(index) else { return }
            overlay?.badge = choices[index]
            inline?.badge = choices[index]
        }, for: .valueChanged)
        section("未读数量", [picker, hint("选择红点或数字，同时查看图标和列表行的角标。选择 0 清除。")], gap: 12)
    }
}
