import UIKit
import HYUIKit

/// 登录交互预览。号码只保留在当前页面，不发送验证码。
final class KeyboardGallery: UIViewController {
    private let design: HYDesign
    private let scroll = PhoneFormScroll()
    private lazy var phone = HYInput.make(placeholder: "Phone number")
    private lazy var proceed = HYButton("Continue") { [weak self] in
        guard let self else { return }
        view.endEditing(true)
        HYToast.show("登录演示，未发送验证码", in: view)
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
        HYKeyboard.attach(to: self, scrollView: scroll, bottomView: proceed, spacing: 24,
                          horizontalInset: 24, maximumWidth: 382, dismissOnTap: true)

        let icon = UIImageView(image: UIImage(systemName: "iphone", withConfiguration:
            UIImage.SymbolConfiguration(pointSize: 54, weight: .medium)))
        icon.contentMode = .center
        icon.tintColor = design.color(.primary)
        icon.backgroundColor = icon.tintColor.withAlphaComponent(0.1)
        icon.layer.cornerRadius = 44
        let title = design.label("Your Phone", HYFont.size(28).bold)
        title.accessibilityTraits.insert(.header)
        title.textAlignment = .center
        let notice = design.label("请选择国家或地区，并输入手机号码。", HYFont.f15.regular, color: .textSecondary)
        notice.textAlignment = .center
        let heading = GalleryColumn(
            [GallerySlot(icon, height: 88, width: 88), title, notice], spacing: 14)
        scroll.form.addSubview(heading)
        scroll.form.addSubview(phoneFields())
        scroll.field = phone
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        phone.becomeFirstResponder()
    }

    private func phoneFields() -> UIView {
        let country = UIButton(type: .system)
        country.titleLabel?.font = design.font(HYFont.f17.regular)
        country.titleLabel?.adjustsFontForContentSizeCategory = true
        country.setTitleColor(design.color(.textPrimary), for: .normal)
        country.contentHorizontalAlignment = .leading
        let prefix = design.label("+86", HYFont.f17.regular)
        let regions = [("🇨🇳  China", "+86"), ("🇺🇸  United States", "+1"), ("🇯🇵  Japan", "+81")]
        country.setTitle(regions[0].0, for: .normal)
        country.menu = UIMenu(children: regions.map { name, code in
            UIAction(title: name + "  " + code) { [weak country, weak prefix] _ in
                country?.setTitle(name, for: .normal)
                prefix?.text = code
                prefix?.superview?.setNeedsLayout()
            }
        })
        country.showsMenuAsPrimaryAction = true
        let arrow = UIImageView(image: UIImage(systemName: "chevron.forward"))
        arrow.tintColor = .tertiaryLabel
        let region = GalleryPair(country, trailing: arrow)
        region.minimumHeight = 50
        phone.accessibilityIdentifier = "keyboard.phone"
        phone.borderStyle = .none
        phone.keyboardType = .numberPad
        phone.textContentType = .telephoneNumber
        phone.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            proceed.isEnabled = phone.text?.contains(where: { $0.isNumber }) == true
        }, for: .editingChanged)
        let number = GalleryPair(leading: prefix, phone, spacing: 16)
        number.minimumHeight = 50

        func line() -> UIView {
            let divider = UIView()
            divider.backgroundColor = .separator
            return GallerySlot(divider, height: 0.5)
        }
        return GalleryColumn([line(), region, line(), number, line()])
    }
}

/// 在滚动区域实际收到新尺寸时调整内容，键盘交互和分屏缩放共用同一条路径。
private final class PhoneFormScroll: UIScrollView {
    let form = GalleryColumn(spacing: 24)
    weak var field: UITextField?
    private var lastFormSize = CGSize.zero
    private var lastTextSize: UIContentSizeCategory?

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(form)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = bounds.size
        let textSize = traitCollection.preferredContentSizeCategory
        // 手势滚动只改变偏移量，无需逐帧重算表单和多行文本。
        guard size != lastFormSize || textSize != lastTextSize else { return }
        lastTextSize = textSize
        let width = min(382, max(0, size.width - 48))
        let height = GalleryLayout.height(of: form, width: width)
        let contentHeight = max(size.height, height + 32)
        form.frame = CGRect(
            x: (size.width - width) / 2, y: (contentHeight - height) / 2, width: width,
            height: height)
        let measuredSize = CGSize(width: size.width, height: contentHeight)
        if contentSize != measuredSize { contentSize = measuredSize }
        let shrank = size.height < lastFormSize.height || size.width < lastFormSize.width
        lastFormSize = size
        // 仅在可用区域缩小时露出输入框，避免回拉键盘或手动浏览时抢走滚动位置。
        guard shrank, let field, field.isFirstResponder, !isDragging, size.height > 0 else {
            return
        }
        form.layoutIfNeeded()
        let frame = field.convert(field.bounds, to: self)
        if !bounds.contains(frame) { scrollRectToVisible(frame, animated: false) }
    }
}
