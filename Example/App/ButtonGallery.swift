import UIKit
import HYUIKit

/// 所有提交都在本页模拟。点击切换材质时重建示例，便于对比各主题的配置。
final class ButtonGallery: GalleryPage {
    private var materialIndex = 0

    override func render() {
        nav.configure(title: "HYButton", scroll: .fixed)
        addThemeControls()
        let material = UISegmentedControl(items: ["跟随主题", "玻璃", "实色"])
        material.selectedSegmentIndex = materialIndex
        material.accessibilityLabel = "按钮材质"
        material.addAction(UIAction { [weak self, weak material] _ in
            guard let self, let material else { return }
            self.materialIndex = material.selectedSegmentIndex
            self.refresh()
        }, for: .valueChanged)
        let choice = [design.theme.material, .glass, .solid][materialIndex]
        let patch = Data(#"{"theme":{"material":"\#(choice.rawValue)"}}"#.utf8)
        guard let snapshot = try? design.applying(overrides: patch) else { return }
        section("材质与角色", [
            material,
            hint("按住按钮查看高光。iOS 26 及以上支持玻璃，开启降低透明度后回退填色。"),
            sample("主要操作", role: .primary, design: snapshot),
            sample("次要操作", design: snapshot),
            sample("危险操作", role: .destructive, design: snapshot),
            sample("取消", role: .cancel, design: snapshot)
        ], gap: 12)

        addSubmission(snapshot)
        let iconRow = UIStackView()
        iconRow.spacing = 12
        iconRow.distribution = .fillEqually
        for (name, symbol) in [("收藏", "star"), ("分享", "square.and.arrow.up"), ("更多", "ellipsis")] {
            guard let image = UIImage(systemName: symbol) else { continue }
            iconRow.addArrangedSubview(HYButton(image: image, accessibilityLabel: name, design: snapshot) {
                [weak self] in self?.notify(name)
            })
        }
        section("图文排列", [
            sample("导航", icon: "location.fill", spacing: 10, design: snapshot),
            sample("复制", icon: "doc.on.doc", position: .trailing, spacing: 4, design: snapshot),
            sample("上图下文", icon: "photo", position: .top, design: snapshot),
            sample("上文下图", icon: "arrow.down", position: .bottom, design: snapshot),
            iconRow,
            hint("试试切换读屏和从右向左的语言，检查图标名称和图文顺序。")
        ], gap: 12)

        let feedback = hint("按住下方按钮，再拖出或移回按钮区域。")
        let button = sample("按压反馈", design: snapshot)
        button.onHighlight = { [weak feedback] pressed in
            feedback?.text = pressed ? "正在按下" : "已松开或移出"
        }
        let configured = sample("主题圆角 \(Int(snapshot.components.button.cornerRadius)) pt", design: snapshot)
        configured.usesCapsuleShape = false
        let capsule = sample("胶囊圆角", design: snapshot)
        capsule.usesCapsuleShape = true
        let disabled = sample("不可用", design: snapshot)
        disabled.isEnabled = false
        section("按压、圆角和禁用", [feedback, button, configured, capsule, disabled], gap: 12)
    }

    private func sample(_ title: String, icon: String? = nil, position: HYButton.ImagePosition = .leading,
                        spacing: CGFloat = 8, role: HYButton.Role = .secondary, design: HYDesign) -> HYButton {
        HYButton(title, image: icon.flatMap { UIImage(systemName: $0) }, position: position,
                 spacing: spacing, role: role, design: design) { [weak self] in self?.notify(title) }
    }

    private func addSubmission(_ design: HYDesign) {
        let status = hint("连点提交，首次模拟失败，第二次重试成功。加载中也可以切换下方开关。")
        let toggle = UISwitch()
        toggle.isOn = true
        toggle.accessibilityLabel = "允许提交"
        let row = UIStackView(arrangedSubviews: [design.label("允许提交", HYFont.f15.medium), toggle])
        row.alignment = .center
        row.spacing = 8
        var count = 0
        weak var submit: HYButton?
        let button = HYButton("保存当前设置并同步到其他设备", image: UIImage(systemName: "icloud.and.arrow.up"),
                              design: design) { [weak status] in
            guard let button = submit else { return }
            count += 1
            let attempt = count
            button.loading = true
            status?.text = "第 \(attempt) 次提交中，请观察图文是否被单个圆环替换。"
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak status, weak button] in
                button?.loading = false
                status?.text = attempt == 1 ? "模拟提交失败，请重试。" : "第 \(attempt) 次提交成功。"
            }
        }
        submit = button
        toggle.addAction(UIAction { [weak toggle, weak button] _ in
            button?.isEnabled = toggle?.isOn == true
        }, for: .valueChanged)
        section("加载与重试", [status, button, row], gap: 12)
    }
}
