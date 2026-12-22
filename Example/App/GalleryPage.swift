import UIKit
import HYUIKit

/// 窗口默认跟随应用，当前窗口的覆盖只影响该窗口内的页面。
@MainActor
final class GallerySettings {
    static let catalog = Result {
        let directory = (Bundle.main.resourceURL ?? Bundle.main.bundleURL).appendingPathComponent("Design")
        return try [HYDesign.defaults()] + ["Amber", "Forest"].map {
            try HYDesign.load(from: directory.appendingPathComponent($0))
        }
    }

    static func themes(_ designs: [HYDesign]) -> [String: HYDesign] {
        ["default": designs[0], "amber": designs[1], "forest": designs[2]]
    }

    static func windowKey(_ session: UISceneSession) -> String {
        "HYGallery.window.v1." + session.persistentIdentifier
    }

    let designs: [HYDesign]
    private(set) var rounded: HYDesign
    let context: HYDesignContext
    var theme: Int {
        get { designs.firstIndex { $0.colors == context.snapshot.design.colors } ?? 0 }
        set { context.update { $0.theme = designs[newValue] } }
    }
    var appearance: UIUserInterfaceStyle {
        get {
            switch context.snapshot.design.theme.mode {
            case .system: return .unspecified
            case .light: return .light
            case .dark: return .dark
            }
        }
        set { context.update { $0.appearance = newValue == .dark ? .dark : newValue == .light ? .light : .system } }
    }

    init(session: UISceneSession) throws {
        designs = try Self.catalog.get()
        context = HYDesignContext.shared.child()
        context.usePreferences(.init(key: Self.windowKey(session), themes: Self.themes(designs)))
        let patch = Data(#"{"components":{"button":{"cornerRadius":24}}}"#.utf8)
        rounded = try designs[0].applying(overrides: patch)
        context.bind(self, key: "gallery.rounded") { settings, value, changes in
            guard !changes.isDisjoint(with: [.theme, .font, .appearance, .layout]) else { return }
            settings.rounded = (try? value.design.applying(overrides: patch)) ?? value.design
        }
    }
}

/// 所有示例页共用同一套安全区、键盘避让和阅读宽度规则。
class GalleryPage: UIViewController {
    let settings: GallerySettings
    let column = UIStackView()
    let scroll = UIScrollView()
    var design: HYDesign { settings.context.snapshot.design }
    var updatesInPlace: Bool { false }
    var nav: HYNavigation { HYNavigation(self) }
    private lazy var readingWidth = column.widthAnchor.constraint(lessThanOrEqualToConstant: 540)
    private var renderedDesign: HYDesign?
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
        view.hyDesignSource().bind(self, key: "gallery.page") { page, snapshot, _ in
            page.view.backgroundColor = snapshot.design.color(.canvas)
            page.column.spacing = snapshot.design.metrics.spacing
        }
        appearance.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            settings.appearance = modes[appearance.selectedSegmentIndex]
        }, for: .valueChanged)
        refresh()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if !updatesInPlace, renderedDesign != design { refresh() }
        appearance.selectedSegmentIndex = modes.firstIndex(of: settings.appearance) ?? 0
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
        renderedDesign = design
        view.backgroundColor = design.color(.canvas)
        column.arrangedSubviews.forEach { $0.removeFromSuperview() }
        column.spacing = design.metrics.spacing
        render()
    }

    func render() {}

    func addThemeControls() {
        let picker = UISegmentedControl(items: ["库默认", "琥珀", "森林"])
        picker.selectedSegmentIndex = settings.theme
        picker.addAction(UIAction { [weak self, weak picker] _ in
            guard let self, let picker else { return }
            settings.theme = picker.selectedSegmentIndex
            if !updatesInPlace { refresh() }
        }, for: .valueChanged)
        appearance.selectedSegmentIndex = modes.firstIndex(of: settings.appearance) ?? 0
        for control in [picker, appearance] { column.addArrangedSubview(control) }
        view.hyDesignSource().bind(self, key: "gallery.switches") { [weak picker] page, value, _ in
            guard let picker else { return }
            picker.accessibilityLabel = value.text("示例主题")
            page.appearance.accessibilityLabel = value.text("外观")
            picker.applyGalleryStyle(value, titles: ["库默认", "琥珀", "森林"])
            page.appearance.applyGalleryStyle(value, titles: ["跟随系统", "浅色", "深色"])
            picker.selectedSegmentIndex = page.settings.theme
            page.appearance.selectedSegmentIndex = page.modes.firstIndex(of: page.settings.appearance) ?? 0
        }
    }

    func section(_ title: String, _ children: [UIView], gap: CGFloat = 8) {
        let heading = view.hyDesignSource().label(title, HYFont.f15.semibold, color: .textSecondary)
        heading.accessibilityTraits.insert(.header)
        column.addArrangedSubview(heading)
        column.addArrangedSubview(group(children, gap: gap))
    }

    func hint(_ text: String) -> UILabel {
        view.hyDesignSource().label(text, HYFont.f13.regular, color: .textSecondary)
    }

    func notify(_ text: String) {
        HYToast.show(text, in: view)
    }

    func group(_ children: [UIView], gap: CGFloat) -> UIView {
        let stack = UIStackView(arrangedSubviews: children)
        stack.axis = .vertical
        stack.spacing = gap
        view.hyDesignSource().bind(stack) { stack, value, _ in
            stack.backgroundColor = value.design.color(.background)
            stack.layer.cornerRadius = value.design.metrics.radius
        }
        stack.isLayoutMarginsRelativeArrangement = true
        let margin = design.metrics.margin
        stack.directionalLayoutMargins = .init(top: gap > 10 ? margin : 8, leading: margin,
                                               bottom: gap > 10 ? margin : 8, trailing: margin)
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
        config.subtitle = subtitle
        config.titlePadding = 4
        config.contentInsets = .init(top: 10, leading: 0, bottom: 10, trailing: 0)
        button.configuration = config
        view.hyDesignSource().bind(button) { button, value, _ in
            let theme = value.design
            var style = button.configuration ?? .plain()
            style.title = value.text(title)
            style.subtitle = subtitle.map { value.text($0) }
            style.baseForegroundColor = theme.color(.textPrimary)
            style.imageColorTransformer = UIConfigurationColorTransformer { _ in theme.color(.primary) }
            style.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var result = attributes
                result.font = theme.font(HYFont.f17.regular)
                return result
            }
            style.subtitleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var result = attributes
                result.font = theme.font(HYFont.f13.regular)
                result.foregroundColor = theme.color(.textSecondary)
                return result
            }
            button.configuration = style
        }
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

extension UISegmentedControl {
    /// 仅更新已有分段，避免切换语言时丢失选中项。
    func applyGalleryStyle(_ snapshot: HYDesignSnapshot, titles: [String]) {
        for (index, key) in titles.enumerated() {
            setTitle(snapshot.text(key), forSegmentAt: index)
        }
        let design = snapshot.design
        // 分段控件高度固定，限制标题字号，长选项由外层滚动容器承载。
        let font = design.font(HYFont.f13.medium)
        let fitted = font.withSize(min(17, font.pointSize))
        selectedSegmentTintColor = design.color(.primary)
        setTitleTextAttributes([.font: fitted, .foregroundColor: design.color(.textPrimary)], for: .normal)
        setTitleTextAttributes([.font: fitted, .foregroundColor: design.color(.onPrimary)], for: .selected)
    }
}
