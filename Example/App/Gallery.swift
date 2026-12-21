import UIKit
import HYUIKit

// 同一个示例页面仅替换配置快照，保留用户输入和模拟状态。
final class Gallery: UIViewController {
    private let designs: [HYDesign]
    private let themePicker = UISegmentedControl(items: ["库默认", "琥珀", "森林"])
    private let retry = UISwitch()
    private let local = UISwitch()
    private let localDesigns: [HYDesign]
    private var includeStatus = true
    private let scroll = UIScrollView()
    private let column = UIStackView()
    private let sections = UIStackView()
    private lazy var readingWidth = column.widthAnchor.constraint(lessThanOrEqualToConstant: 540)
    private var name = "林也"
    private var status = "在线"
    private var design: HYDesign {
        (local.isOn ? localDesigns : designs)[themePicker.selectedSegmentIndex]
    }
    private var nav: HYNavigation { HYNavigation(self) }

    /// 预先从三份快照派生页面圆角覆盖，切换开关时复用结果，便于检查主题原值是否被保留。
    init(_ designs: [HYDesign]) throws {
        let patch = Data(#"{"components":{"button":{"cornerRadius":24}}}"#.utf8)
        localDesigns = try designs.map { try $0.applying(overrides: patch) }
        self.designs = designs
        super.init(nibName: nil, bundle: nil)
        themePicker.selectedSegmentIndex = 0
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
        // 外屏和折叠态优先保留单列可读空间，键盘、侧边系统栏及活动折痕由参考区域避让。
        let area = HYContentArea(in: view)
        sections.axis = .vertical
        sections.spacing = 12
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
        local.accessibilityLabel = "本页使用 24 点按钮圆角"
        local.addAction(UIAction { [weak self] _ in self?.render() }, for: .valueChanged)
        themePicker.addAction(UIAction { [weak self] _ in self?.applyTheme() }, for: .valueChanged)
        applyTheme()
    }

    // 折叠、旋转、分屏时只调整可读宽度和卡片排列，避免重建页面丢失用户输入。
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let viewport = HYViewport.resolve(in: view)
        guard !viewport.frame.isEmpty else { return }
        if readingWidth.constant != viewport.readingWidth { readingWidth.constant = viewport.readingWidth }
        viewport.arrange(sections)
    }

    // 只设置本窗口的导航控制器，其他场景可以继续预览不同的主题。
    private func applyTheme() {
        switch design.theme.mode {
        case .system: navigationController?.overrideUserInterfaceStyle = .unspecified
        case .light: navigationController?.overrideUserInterfaceStyle = .light
        case .dark: navigationController?.overrideUserInterfaceStyle = .dark
        }
        render()
    }

    // 主题或演示数据变化时刷新组件，布局变化由 viewDidLayoutSubviews 单独处理。
    private func render() {
        let d = design
        view.backgroundColor = d.color(.canvas)
        navigationController?.navigationBar.tintColor = d.color(.primary)
        nav.configure(title: "HYUIKit", trailing: [
            .init("edit", symbol: "square.and.pencil", label: "编辑名片") { [weak self] in self?.edit($0) },
            .init("theme", symbol: "circle.lefthalf.filled", label: "切换明暗") { [weak self] _ in
                guard let self else { return }
                self.navigationController?.overrideUserInterfaceStyle = self.traitCollection.userInterfaceStyle == .dark ? .light : .dark
            }
        ], scroll: .fixed)
        column.arrangedSubviews.forEach { $0.removeFromSuperview() }
        column.spacing = d.metrics.spacing
        themePicker.selectedSegmentTintColor = d.color(.primary)
        themePicker.setTitleTextAttributes([.foregroundColor: d.color(.onPrimary)], for: .selected)
        column.addArrangedSubview(themePicker)
        let source = themePicker.selectedSegmentIndex == 0 ? "Design 默认配置" : "示例主题配置"
        let token = d.palette["primary"]
        let keys = [token?.light, token?.dark].compactMap { $0 }.joined(separator: " / ")
        let caption = d.label(source + "  ·  " + keys, HYFont.f13.medium, color: .textSecondary)
        caption.textAlignment = .center
        column.addArrangedSubview(caption)
        let portrait = UIButton(type: .custom)
        portrait.setTitle("LY", for: .normal)
        portrait.titleLabel?.font = d.font(HYFont.size(21).bold)
        portrait.backgroundColor = d.color(.primary)
        portrait.setTitleColor(d.color(.onPrimary), for: .normal)
        portrait.accessibilityLabel = "查看资料"
        portrait.layer.cornerRadius = 31
        portrait.widthAnchor.constraint(equalToConstant: 62).isActive = true
        portrait.heightAnchor.constraint(equalToConstant: 62).isActive = true
        portrait.addAction(UIAction { [weak self, weak portrait] _ in
            guard let self, let portrait else { return }
            let detail = ProfilePage(design: self.design, name: self.name, status: self.status)
            self.nav.push(detail, source: .anchor(portrait))
        }, for: .touchUpInside)
        let identity = UIStackView(arrangedSubviews: [
            d.label(name, HYFont.size(22).bold),
            d.label(status + "  ·  产品设计", HYFont.f15.regular, color: .textSecondary)
        ])
        identity.axis = .vertical
        identity.spacing = 4
        let header = UIStackView(arrangedSubviews: [portrait, identity])
        header.spacing = 16
        header.alignment = .center
        let share = HYButton("分享名片", design: d) { [weak self] in self?.share() }
        sections.arrangedSubviews.forEach { $0.removeFromSuperview() }
        sections.addArrangedSubview(group([header, share], gap: 20))
        column.addArrangedSubview(sections)
        let configs = d.components
        let layout: String
        switch configs.alert.buttonLayout {
        case .automatic: layout = "自适应"
        case .vertical: layout = "纵排"
        case .horizontal: layout = "优先横排"
        }
        let metrics = UIStackView(arrangedSubviews: [
            sample("按钮圆角", "\(Int(configs.button.cornerRadius)) pt", same: configs.button.cornerRadius == designs[0].components.button.cornerRadius),
            sample("弹窗按钮", layout, same: configs.alert.buttonLayout == designs[0].components.alert.buttonLayout),
            sample("提示时长", "\(configs.toast.duration) s", same: configs.toast.duration == designs[0].components.toast.duration)
        ])
        metrics.distribution = .fillEqually
        metrics.spacing = 8
        metrics.axis = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? .vertical : .horizontal
        local.onTintColor = d.color(.primary)
        let toggle = UIStackView(arrangedSubviews: [d.label("本页按钮圆角 24 pt", HYFont.f15.medium), local])
        toggle.alignment = .center
        toggle.spacing = 10
        sections.addArrangedSubview(group([metrics, toggle], gap: 14))
        column.addArrangedSubview(d.label("交互示例", HYFont.f13.semibold, color: .textSecondary))
        let editRow = row("编辑名片", icon: "square.and.pencil") { [weak self] in self?.edit(.anchor($0)) }
        let statusRow = row("切换状态", icon: "list.bullet") { [weak self] _ in self?.chooseStatus() }
        let switchRow = UIStackView(arrangedSubviews: [d.label("模拟首次提交失败", HYFont.f15.medium), retry])
        switchRow.alignment = .center
        switchRow.spacing = 10
        switchRow.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        retry.onTintColor = d.color(.primary)
        column.addArrangedSubview(group([editRow, statusRow, switchRow], gap: 2))
        column.addArrangedSubview(d.label("Toast 提示", HYFont.f13.semibold, color: .textSecondary))
        column.addArrangedSubview(toastExamples())
        let note = d.label("彩色数值与库默认值不同。关闭圆角开关即可恢复当前主题配置。", HYFont.f13.regular, color: .textSecondary)
        note.textAlignment = .center
        column.addArrangedSubview(note)
    }

    // 使用当前窗口的快照，常驻提示可通过按钮、替换或清空结束。
    private func toastExamples() -> UIView {
        let success = row("保存成功", icon: "checkmark.circle") { [weak self] _ in
            guard let self else { return }
            HYToast.success("名片已保存", in: view, design: design)
        }
        let error = row("错误与长文案", icon: "xmark.circle") { [weak self] _ in
            guard let self else { return }
            HYToast.error("同步失败，请检查网络连接后重试。本次编辑已保存在设备上。", in: view, design: design)
        }
        let warning = row("顶部提醒 · 替换当前提示", icon: "exclamationmark.triangle") { [weak self] _ in
            guard let self else { return }
            HYToast.show("还有更改未保存", in: view, design: design, icon: .warning, position: .top, policy: .replace)
        }
        let pair = row("并排提示", icon: "rectangle.on.rectangle") { [weak self] _ in
            guard let self else { return }
            HYToast.show("已保存", in: view, design: design, icon: .success, policy: .replace)
            HYToast.show("同步完成", in: view, design: design)
        }
        let action = row("常驻提示与撤销", icon: "arrow.uturn.backward.circle") { [weak self] _ in
            guard let self else { return }
            HYToast.show("已移至回收站", in: view, design: design, duration: 0, icon: .success,
                         policy: .replace, action: .init("撤销") { [weak self] in
                guard let self else { return }
                HYToast.show("已撤销", in: view, design: design, position: .center, policy: .replace)
            })
        }
        let clear = row("清空提示", icon: "xmark") { [weak self] _ in
            guard let self else { return }
            HYToast.hide(in: view)
        }
        return group([success, error, warning, pair, action, clear], gap: 2)
    }

    // 对比当前快照和库默认值。无障碍标签同步读出差异，避免只依赖颜色。
    private func sample(_ title: String, _ value: String, same: Bool) -> UIView {
        let number = design.label(value, HYFont.f17.bold, color: same ? .textSecondary : .primary)
        let key = design.label(title, HYFont.f13.regular, color: .textSecondary)
        number.textAlignment = .center
        key.textAlignment = .center
        let stack = UIStackView(arrangedSubviews: [number, key])
        stack.axis = .vertical
        stack.spacing = 4
        stack.isAccessibilityElement = true
        stack.accessibilityLabel = title + "，" + value + (same ? "，库默认" : "，已覆盖")
        return stack
    }

    private func group(_ children: [UIView], gap: CGFloat) -> UIView {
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

    private func row(_ title: String, icon: String, action: @escaping (UIButton) -> Void) -> UIButton {
        let button = UIButton(type: .system)
        var config = UIButton.Configuration.plain()
        config.image = UIImage(systemName: icon)
        config.imagePadding = 14
        config.title = title
        config.baseForegroundColor = design.color(.textPrimary)
        config.contentInsets = .init(top: 10, leading: 0, bottom: 10, trailing: 0)
        button.configuration = config
        button.contentHorizontalAlignment = .leading
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        button.addAction(UIAction { [weak button] _ in
            if let button { action(button) }
        }, for: .touchUpInside)
        return button
    }

    private func toast(_ text: String) { HYToast.success(text, in: view, design: design) }

    // 本地模拟提交和重试。只有确认成功后才写回开关状态，不触发真实分享。
    private func share() {
        let d = design
        let option = UISwitch()
        option.isOn = includeStatus
        option.onTintColor = d.color(.primary)
        option.accessibilityLabel = "附带在线状态"
        let content = UIStackView(arrangedSubviews: [d.label("附带在线状态", HYFont.f15.medium), option])
        content.alignment = .center
        content.spacing = 8
        var fail = retry.isOn
        HYAlert.show(from: self, design: d, title: "分享名片", message: "将「" + name + "」的名片分享给团队？",
                     content: content, actions: [
            HYAction("取消", role: .cancel),
            HYAction("确认分享", role: .primary, behavior: .submit {
                try? await Task.sleep(nanoseconds: 850_000_000)
                if fail { fail = false; return "模拟提交失败，请重试" }
                return nil
            })
        ]) { [weak self] reason in
            guard case .action = reason else { return }
            self?.includeStatus = option.isOn
            self?.toast("模拟分享成功")
        }
    }

    // 同一个编辑页面可从头像区按钮或导航栏进入，保留来源供系统决定定位与转场。
    private func edit(_ source: HYPresentationSource) {
        let editor = Editor(design: design, name: name) { [weak self] updated in
            self?.name = updated
            self?.render()
            self?.toast("名片已更新")
        }
        HYSheet.show(from: self, design: design, controller: editor, source: source)
    }

    // 固定贴底的操作列表与系统功能面板分开演示。
    private func chooseStatus() {
        var items = ["在线", "专注中", "暂时离开"].map { value in
            HYAction(value, role: value == status ? .primary : .secondary, behavior: .dismiss { [weak self] in
                self?.status = value
                self?.render()
            })
        }
        items.append(HYAction("取消", role: .cancel))
        HYSheet.actions(from: self, design: design, title: "切换状态", actions: items)
    }
}

/// 二级页面示例。沿用来源页的设计快照，验证点击头像进入和交互式返回。
private final class ProfilePage: UIViewController {
    private let design: HYDesign
    private let name: String
    private let status: String
    init(design: HYDesign, name: String, status: String) {
        self.design = design
        self.name = name
        self.status = status
        super.init(nibName: nil, bundle: nil)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = design.color(.canvas)
        HYNavigation(self).configure(title: "个人资料")
        let heading = design.label(name, HYFont.size(32).bold)
        let sub = design.label(status + "  ·  产品设计", HYFont.f17.medium, color: .primary)
        heading.textAlignment = .center
        sub.textAlignment = .center
        let stack = UIStackView(arrangedSubviews: [heading, sub])
        let area = HYContentArea(in: view)
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: area.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: area.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: area.trailingAnchor, constant: -24)
        ])
    }
}

/// 可在面板和弹出框中复用的输入页面。用键盘布局指南给输入和操作按钮留出空间。
private final class Editor: UIViewController, UITextFieldDelegate {
    private let design: HYDesign
    private let save: (String) -> Void
    private let field: UITextField
    init(design: HYDesign, name: String, save: @escaping (String) -> Void) {
        self.design = design
        self.save = save
        field = design.input(placeholder: "姓名")
        field.text = name
        super.init(nibName: nil, bundle: nil)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        if #unavailable(iOS 26) { view.backgroundColor = design.color(.background) }
        field.delegate = self
        field.returnKeyType = .done
        let cancel = HYButton("取消", role: .cancel, design: design) { [weak self] in self?.dismiss(animated: true) }
        let done = HYButton("保存", design: design) { [weak self] in self?.submit() }
        let actions = UIStackView(arrangedSubviews: [cancel, done])
        actions.distribution = .fillEqually
        actions.spacing = 12
        let stack = UIStackView(arrangedSubviews: [design.label("编辑名片", HYFont.size(22).bold),
                                                  design.label("姓名", HYFont.f13.medium, color: .textSecondary),
                                                  field, actions])
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 32),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -48),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -24)
        ])
    }
    func textFieldShouldReturn(_ textField: UITextField) -> Bool { submit(); return false }
    private func submit() {
        // 输入法仍有待确认的组合文字时，先等待用户完成选词。
        guard !isBeingDismissed, field.markedTextRange == nil else { return }
        let name = (field.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { field.becomeFirstResponder(); return }
        dismiss(animated: true) { [save] in save(String(name.prefix(24))) }
    }
}
