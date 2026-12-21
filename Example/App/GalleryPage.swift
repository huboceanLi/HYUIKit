import UIKit
import HYUIKit

/// 每个窗口独立保存配置，子页面和目录共用同一份选择。
@MainActor
final class GallerySettings {
    let designs: [HYDesign]
    let rounded: [HYDesign]
    var theme = 0
    var appearance: UIUserInterfaceStyle = .unspecified

    init(_ designs: [HYDesign]) throws {
        self.designs = designs
        let patch = Data(#"{"components":{"button":{"cornerRadius":24}}}"#.utf8)
        rounded = try designs.map { try $0.applying(overrides: patch) }
    }
}

/// 所有示例页共用同一套安全区、键盘避让和阅读宽度规则。
class GalleryPage: UIViewController {
    let settings: GallerySettings
    let column = UIStackView()
    let scroll = UIScrollView()
    var design: HYDesign { settings.designs[settings.theme] }
    var nav: HYNavigation { HYNavigation(self, design: design) }
    private lazy var readingWidth = column.widthAnchor.constraint(lessThanOrEqualToConstant: 540)
    private var renderedTheme: Int?
    private let appearance = UISegmentedControl(items: ["跟随系统", "浅色", "深色"])
    private let modes: [UIUserInterfaceStyle] = [.unspecified, .light, .dark]

    required init(settings: GallerySettings) {
        self.settings = settings
        super.init(nibName: nil, bundle: nil)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.addSubview(scroll)
        scroll.addSubview(column)
        scroll.alwaysBounceVertical = true
        scroll.keyboardDismissMode = .interactive
        scroll.translatesAutoresizingMaskIntoConstraints = false
        column.translatesAutoresizingMaskIntoConstraints = false
        column.axis = .vertical
        let area = HYContentArea(in: view)
        let frame = scroll.frameLayoutGuide, content = scroll.contentLayoutGuide
        let width = column.widthAnchor.constraint(equalTo: frame.widthAnchor, constant: -32)
        width.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: area.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: area.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: area.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: area.bottomAnchor),
            column.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            column.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -32),
            content.widthAnchor.constraint(equalTo: frame.widthAnchor),
            column.centerXAnchor.constraint(equalTo: frame.centerXAnchor),
            readingWidth, width
        ])
        appearance.accessibilityLabel = "外观"
        appearance.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            settings.appearance = modes[appearance.selectedSegmentIndex]
            navigationController?.overrideUserInterfaceStyle = settings.appearance
        }, for: .valueChanged)
        refresh()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if renderedTheme != settings.theme { refresh() }
        appearance.selectedSegmentIndex = modes.firstIndex(of: settings.appearance) ?? 0
        navigationController?.overrideUserInterfaceStyle = settings.appearance
        navigationController?.view.tintColor = design.color(.primary)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let viewport = HYViewport.resolve(in: view)
        if !viewport.frame.isEmpty, readingWidth.constant != viewport.readingWidth {
            readingWidth.constant = viewport.readingWidth
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        HYToast.hide(in: view)
    }

    final func refresh() {
        view.endEditing(true)
        HYToast.hide(in: view)
        renderedTheme = settings.theme
        view.backgroundColor = design.color(.canvas)
        navigationController?.view.tintColor = design.color(.primary)
        column.arrangedSubviews.forEach { $0.removeFromSuperview() }
        column.spacing = design.metrics.spacing
        render()
    }

    func render() {}

    func addThemeControls() {
        let picker = UISegmentedControl(items: ["库默认", "琥珀", "森林"])
        picker.accessibilityLabel = "示例主题"
        picker.selectedSegmentIndex = settings.theme
        picker.addAction(UIAction { [weak self, weak picker] _ in
            guard let self, let picker else { return }
            settings.theme = picker.selectedSegmentIndex
            refresh()
        }, for: .valueChanged)
        appearance.selectedSegmentIndex = modes.firstIndex(of: settings.appearance) ?? 0
        for control in [picker, appearance] {
            control.selectedSegmentTintColor = design.color(.primary)
            control.setTitleTextAttributes([.foregroundColor: design.color(.onPrimary)], for: .selected)
            column.addArrangedSubview(control)
        }
    }

    func section(_ title: String, _ children: [UIView], gap: CGFloat = 8) {
        let heading = design.label(title, HYFont.f15.semibold, color: .textSecondary)
        heading.accessibilityTraits.insert(.header)
        column.addArrangedSubview(heading)
        column.addArrangedSubview(group(children, gap: gap))
    }

    func hint(_ text: String) -> UILabel {
        design.label(text, HYFont.f13.regular, color: .textSecondary)
    }

    func notify(_ text: String) {
        HYToast.show(text, in: view, design: design)
    }

    func group(_ children: [UIView], gap: CGFloat) -> UIView {
        let stack = UIStackView(arrangedSubviews: children)
        stack.axis = .vertical
        stack.spacing = gap
        stack.backgroundColor = design.color(.background)
        stack.isLayoutMarginsRelativeArrangement = true
        let margin = design.metrics.margin
        stack.directionalLayoutMargins = .init(top: gap > 10 ? margin : 8, leading: margin,
                                               bottom: gap > 10 ? margin : 8, trailing: margin)
        stack.layer.cornerRadius = design.metrics.radius
        stack.layer.cornerCurve = .continuous
        return stack
    }

    func row(_ title: String, icon: String, subtitle: String? = nil, action: @escaping (UIButton) -> Void) -> UIButton {
        let button = UIButton(type: .system)
        var config = UIButton.Configuration.plain()
        config.image = UIImage(systemName: icon)
        config.imagePadding = 14
        config.title = title
        config.titleLineBreakMode = .byWordWrapping
        if let subtitle {
            config.subtitle = subtitle
            config.titlePadding = 4
            config.subtitleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { [color = design.color(.textSecondary)] attributes in
                var result = attributes
                result.foregroundColor = color
                return result
            }
        }
        config.baseForegroundColor = design.color(.textPrimary)
        config.contentInsets = .init(top: 10, leading: 0, bottom: 10, trailing: 0)
        button.configuration = config
        button.contentHorizontalAlignment = .leading
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        button.addAction(UIAction { [weak self, weak button] _ in
            if let button {
                self?.view.endEditing(true)
                action(button)
            }
        }, for: .touchUpInside)
        return button
    }
}
