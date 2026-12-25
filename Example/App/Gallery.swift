import UIKit
import HYUIKit

/// 综合示例保留名片编辑、页面级样式覆盖和提交重试。
final class Gallery: GalleryPage {
    private let retry = UISwitch()
    private let local = UISwitch()
    private var includeStatus = true
    private let sections = GalleryColumn(spacing: 12)
    private var name = "林也"
    private var status = "在线"
    override var design: HYDesign {
        local.isOn ? settings.rounded : super.design
    }

    override func viewDidLoad() {
        local.accessibilityLabel = "本页使用 24 点按钮圆角"
        local.addAction(UIAction { [weak self] _ in self?.refresh() }, for: .valueChanged)
        super.viewDidLoad()
    }

    override func viewDidLayoutSubviews() {
        sections.splitWidth = HYViewport.resolve(in: view).supportsColumns ? 620 : nil
        super.viewDidLayoutSubviews()
    }

    override func render() {
        let d = design
        nav.configure(title: "名片示例", trailing: [
            .init("edit", symbol: "square.and.pencil", label: "编辑名片") { [weak self] in self?.edit($0) }
        ], scroll: .fixed)
        addThemeControls()
        let source = settings.theme == 0 ? "Design 默认配置" : "示例主题配置"
        let token = d.palette["primary"]
        let keys = [token?.light, token?.dark].compactMap { $0 }.joined(separator: " / ")
        let caption = d.label(source + "  ·  " + keys, HYFont.f13.medium, color: .textSecondary)
        caption.textAlignment = .center
        column.addSubview(caption)
        let portrait = UIButton(type: .custom)
        portrait.setTitle("LY", for: .normal)
        portrait.titleLabel?.font = d.font(HYFont.size(21).bold)
        portrait.backgroundColor = d.color(.primary)
        portrait.setTitleColor(d.color(.onPrimary), for: .normal)
        portrait.accessibilityLabel = "查看资料"
        portrait.layer.cornerRadius = 31
        portrait.addAction(UIAction { [weak self, weak portrait] _ in
            guard let self, let portrait else { return }
            let detail = ProfilePage(design: self.design, name: self.name, status: self.status)
            self.nav.push(detail, source: .anchor(portrait))
        }, for: .touchUpInside)
        let identity = GalleryColumn([
            d.label(name, HYFont.size(22).bold),
            d.label(status + "  ·  产品设计", HYFont.f15.regular, color: .textSecondary),
        ])
        identity.spacing = 4
        let header = GalleryPair(
            leading: GallerySlot(portrait, height: 62, width: 62), identity, spacing: 16)
        let share = HYButton("分享名片", design: d) { [weak self] in self?.share() }
        share.usesCapsuleShape = false
        for child in sections.subviews { child.removeFromSuperview() }
        sections.addSubview(group([header, share], gap: 20))
        column.addSubview(sections)
        let configs = d.components
        let layout: String
        switch configs.alert.buttonLayout {
        case .automatic: layout = "自适应"
        case .vertical: layout = "纵排"
        case .horizontal: layout = "优先横排"
        }
        let metrics = GalleryColumn([
            sample("按钮圆角", "\(Int(configs.button.cornerRadius)) pt", same: configs.button.cornerRadius == settings.designs[0].components.button.cornerRadius),
            sample("弹窗按钮", layout, same: configs.alert.buttonLayout == settings.designs[0].components.alert.buttonLayout),
            sample("提示时长", "\(configs.toast.duration) s", same: configs.toast.duration == settings.designs[0].components.toast.duration),
        ])
        metrics.spacing = 8
        metrics.splitWidth = 246
        local.onTintColor = d.color(.primary)
        let toggle = GalleryPair(
            d.label("本页按钮圆角 24 pt", HYFont.f15.medium), trailing: local, spacing: 10)
        sections.addSubview(group([metrics, toggle], gap: 14))
        column.addSubview(d.label("交互示例", HYFont.f13.semibold, color: .textSecondary))
        let editRow = row("编辑名片", icon: "square.and.pencil") { [weak self] in self?.edit(.anchor($0)) }
        let statusRow = row("切换状态", icon: "list.bullet") { [weak self] _ in self?.chooseStatus() }
        let switchRow = GalleryPair(
            d.label("模拟首次提交失败", HYFont.f15.medium), trailing: retry, spacing: 10)
        switchRow.minimumHeight = 48
        retry.onTintColor = d.color(.primary)
        column.addSubview(group([editRow, statusRow, switchRow], gap: 2))
        column.addSubview(d.label("Toast 提示", HYFont.f13.semibold, color: .textSecondary))
        column.addSubview(toastExamples())
        let note = d.label("彩色数值与库默认值不同。关闭圆角开关即可恢复当前主题配置。", HYFont.f13.regular, color: .textSecondary)
        note.textAlignment = .center
        column.addSubview(note)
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
        let stack = GalleryColumn([number, key], spacing: 4)
        stack.isAccessibilityElement = true
        stack.accessibilityLabel = title + "，" + value + (same ? "，库默认" : "，已覆盖")
        return stack
    }

    private func toast(_ text: String) { HYToast.success(text, in: view, design: design) }

    // 本地模拟提交和重试。只有确认成功后才写回开关状态，不触发真实分享。
    private func share() {
        let d = design
        let option = UISwitch()
        option.isOn = includeStatus
        option.onTintColor = d.color(.primary)
        option.accessibilityLabel = "附带在线状态"
        let content = GalleryPair(
            d.label("附带在线状态", HYFont.f15.medium), trailing: option, spacing: 8)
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
            self?.refresh()
            self?.toast("名片已更新")
        }
        HYSheet.show(from: self, design: design, controller: editor, source: source)
    }

    // 固定贴底的操作列表与系统功能面板分开演示。
    private func chooseStatus() {
        var items = ["在线", "专注中", "暂时离开"].map { value in
            HYAction(value, role: value == status ? .primary : .secondary, behavior: .dismiss { [weak self] in
                self?.status = value
                self?.refresh()
            })
        }
        items.append(HYAction("取消", role: .cancel))
        HYSheet.actions(from: self, design: design, title: "切换状态", actions: items)
    }
}

/// 二级页面示例。沿用来源页的设计快照，验证点击头像进入和交互式返回。
private final class ProfilePage: UIViewController {
    private let profile = GalleryColumn(spacing: 12)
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
        profile.addSubview(heading)
        profile.addSubview(sub)
        view.addSubview(profile)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let area = GalleryLayout.content(in: view, horizontal: 24)
        let height = GalleryLayout.height(of: profile, width: area.width)
        profile.frame = CGRect(
            x: area.minX, y: area.midY - height / 2, width: area.width, height: height)
    }
}

/// 可在面板和弹出框中复用的输入页面。用键盘布局指南给输入和操作按钮留出空间。
private final class Editor: UIViewController, UITextFieldDelegate {
    private let form = GalleryColumn(spacing: 16)
    private let scroll = UIScrollView()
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
        let cancel = HYButton("取消", role: .cancel) { [weak self] in self?.dismiss(animated: true) }
        let done = HYButton("保存") { [weak self] in self?.submit() }
        scroll.contentInsetAdjustmentBehavior = .never
        view.addSubview(scroll)
        scroll.addSubview(form)
        form.addSubview(design.label("编辑名片", HYFont.size(22).bold))
        form.addSubview(design.label("姓名", HYFont.f13.medium, color: .textSecondary))
        form.addSubview(field)
        form.addSubview(GalleryActionRow([cancel, done]))
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let area = HYViewport.resolve(in: view).frame
        scroll.frame = area
        let width = min(540, max(0, area.width - 48))
        let height = GalleryLayout.height(of: form, width: width)
        form.frame = CGRect(x: (area.width - width) / 2, y: 32, width: width, height: height)
        scroll.contentSize = CGSize(width: area.width, height: height + 56)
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
