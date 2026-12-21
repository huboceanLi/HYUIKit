import UIKit
import HYUIKit

/// 登录交互预览。号码只保留在当前页面，不发送验证码。
final class KeyboardGallery: UIViewController {
    private let design: HYDesign
    private let scroll = UIScrollView()
    private var lastFormSize = CGSize.zero
    private lazy var phone = HYInput.make(placeholder: "Phone number", design: design)
    private lazy var proceed = HYButton("Continue", design: design) { [weak self] in
        guard let self else { return }
        view.endEditing(true)
        HYToast.show("登录演示，未发送验证码", in: view, design: design)
    }

    init(design: HYDesign) {
        self.design = design
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = design.color(.background)
        HYNavigation(self).configure(title: "", scroll: .fixed)
        proceed.accessibilityIdentifier = "keyboard.continue"
        proceed.accessibilityHint = "从这里向下滑过键盘上沿，可以收起键盘"
        proceed.isEnabled = false
        proceed.usesCapsuleShape = true
        proceed.heightAnchor.constraint(greaterThanOrEqualToConstant: 50).isActive = true
        HYKeyboard.attach(to: self, scrollView: scroll, bottomView: proceed, spacing: 24,
                          horizontalInset: 24, maximumWidth: 382, dismissOnTap: true)

        let icon = UIImageView(image: UIImage(systemName: "iphone", withConfiguration:
            UIImage.SymbolConfiguration(pointSize: 54, weight: .medium)))
        icon.contentMode = .center
        icon.tintColor = design.color(.primary)
        icon.backgroundColor = icon.tintColor.withAlphaComponent(0.1)
        icon.layer.cornerRadius = 44
        icon.heightAnchor.constraint(equalToConstant: 88).isActive = true
        icon.widthAnchor.constraint(equalToConstant: 88).isActive = true

        let title = design.label("Your Phone", HYFont.size(28).bold)
        title.accessibilityTraits.insert(.header)
        title.textAlignment = .center
        let notice = design.label("请选择国家或地区，并输入手机号码。", HYFont.f15.regular, color: .textSecondary)
        notice.textAlignment = .center
        let fields = phoneFields()
        let form = UIStackView(arrangedSubviews: [icon, title, notice, fields])
        form.axis = .vertical
        form.alignment = .center
        form.spacing = 14
        form.setCustomSpacing(24, after: notice)
        form.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(form)

        // 可用高度随键盘连续变化。内容放得下时居中，横屏或大字号下允许整组滚动。
        let content = scroll.contentLayoutGuide
        let frame = scroll.frameLayoutGuide
        let fit = content.heightAnchor.constraint(equalTo: frame.heightAnchor)
        fit.priority = UILayoutPriority(249)
        NSLayoutConstraint.activate([
            content.widthAnchor.constraint(equalTo: frame.widthAnchor),
            content.heightAnchor.constraint(greaterThanOrEqualTo: frame.heightAnchor), fit,
            form.widthAnchor.constraint(equalTo: proceed.widthAnchor),
            form.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            form.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            form.topAnchor.constraint(greaterThanOrEqualTo: content.topAnchor, constant: 16),
            fields.widthAnchor.constraint(equalTo: form.widthAnchor)
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        phone.becomeFirstResponder()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = scroll.bounds.size
        guard size != lastFormSize else { return }
        let shrank = size.height < lastFormSize.height || size.width < lastFormSize.width
        lastFormSize = size
        // 仅在可用区域缩小时露出输入框，避免回拉键盘或手动浏览时抢走滚动位置。
        guard shrank, phone.isFirstResponder, !scroll.isDragging, size.height > 0 else { return }
        let field = phone.convert(phone.bounds, to: scroll)
        if !scroll.bounds.contains(field) {
            scroll.scrollRectToVisible(field, animated: false)
        }
    }

    private func phoneFields() -> UIStackView {
        let country = UIButton(type: .system)
        country.titleLabel?.font = design.font(HYFont.f17.regular)
        country.titleLabel?.adjustsFontForContentSizeCategory = true
        country.setTitleColor(design.color(.textPrimary), for: .normal)
        country.contentHorizontalAlignment = .leading
        country.heightAnchor.constraint(greaterThanOrEqualToConstant: 50).isActive = true
        let prefix = design.label("+86", HYFont.f17.regular)
        prefix.setContentCompressionResistancePriority(.required, for: .horizontal)
        let regions = [("🇨🇳  China", "+86"), ("🇺🇸  United States", "+1"), ("🇯🇵  Japan", "+81")]
        country.setTitle(regions[0].0, for: .normal)
        country.menu = UIMenu(children: regions.map { name, code in
            UIAction(title: name + "  " + code) { [weak country, weak prefix] _ in
                country?.setTitle(name, for: .normal)
                prefix?.text = code
            }
        })
        country.showsMenuAsPrimaryAction = true
        let arrow = UIImageView(image: UIImage(systemName: "chevron.forward"))
        arrow.tintColor = .tertiaryLabel
        arrow.setContentHuggingPriority(.required, for: .horizontal)
        let region = UIStackView(arrangedSubviews: [country, arrow])
        region.alignment = .center

        phone.accessibilityIdentifier = "keyboard.phone"
        phone.borderStyle = .none
        phone.keyboardType = .numberPad
        phone.textContentType = .telephoneNumber
        phone.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            proceed.isEnabled = phone.text?.contains(where: { $0.isNumber }) == true
        }, for: .editingChanged)
        let number = UIStackView(arrangedSubviews: [prefix, phone])
        number.alignment = .center
        number.spacing = 16

        func line() -> UIView {
            let view = UIView()
            view.backgroundColor = .separator
            view.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
            return view
        }
        let stack = UIStackView(arrangedSubviews: [line(), region, line(), number, line()])
        stack.axis = .vertical
        return stack
    }
}
