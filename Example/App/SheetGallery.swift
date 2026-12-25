import UIKit
import HYUIKit

/// 所有操作和请求均在本地模拟，页面离开后不保存选择。
final class SheetGallery: GalleryPage {
    private let material = UISegmentedControl(items: ["主题", "玻璃", "模糊", "实色"])
    private let result = UILabel()
    private var selectedTime = Date()

    override func render() {
        nav.configure(title: "HYSheet", scroll: .fixed)
        addThemeControls()
        if material.selectedSegmentIndex < 0 { material.selectedSegmentIndex = 0 }
        material.accessibilityLabel = "贴底面板材质"
        result.font = design.font(HYFont.f15.medium)
        result.textColor = design.color(.primary)
        result.numberOfLines = 0
        if result.text == nil { result.text = "还没有操作记录" }
        section("贴底面板设置", [
            material, hint("iOS 26 及以上可选玻璃，按住操作按钮观察高光变化，再切换模糊对比。降低透明度时使用实色。"), result
        ], gap: 12)

        section("自定义内容", [
            example("设备详情与展开收起", "laptopcomputer") { $0.showCustom($1, style: .standard) },
            example("自定义选择面板", "slider.horizontal.3") { $0.showCustom($1, style: .selection) },
            hint("两张卡片共用自定义内容。用 iPad 宽窗口对比宽度，旋转或缩窄窗口时观察底角和边距。")
        ])
        section("操作列表", [
            example("基础操作与危险操作", "list.bullet") { page, design in
                page.show(design, "管理草稿", "这里只预览操作，不会删除数据。", [
                    HYAction("继续编辑", role: .primary), HYAction("复制"), HYAction("删除", role: .destructive),
                    HYAction("取消", role: .cancel)
                ])
            },
            example("长列表与固定取消", "list.number") { page, design in
                let items = [HYAction("取消", role: .cancel)] + (1...20).map { HYAction("选项 \($0)") }
                page.show(design, "选择分组", "取消在数组首位，显示在最下方。滚动后选择一项核对原始下标。", items)
            },
            example("仅按钮关闭", "lock") { page, design in
                page.show(design, "放弃编辑？", "点遮罩不会关闭。也可用 Escape 取消。", [
                    HYAction("放弃", role: .destructive), HYAction("取消", role: .cancel)
                ], backdrop: false)
            },
            example("连续操作与主动关闭", "plus.circle") { page, design in
                let count = design.label("已点击 0 次", HYFont.f17.medium)
                count.textAlignment = .center
                var taps = 0
                let handle = page.show(design, "5 秒后自动关闭", nil, [
                    HYAction("加一次", role: .primary, behavior: .keepOpen {
                        taps += 1
                        count.text = "已点击 \(taps) 次"
                    }), HYAction("取消", role: .cancel)
                ], content: count)
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak handle] in handle?.close() }
            },
            example("提交失败与重试", "arrow.clockwise") { page, design in
                var first = true
                let handle = page.show(design, "移除草稿？", "首次提交会失败。尝试连点、取消或点击遮罩。", [
                    HYAction("模拟移除", role: .destructive, behavior: .submit {
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        guard first else { return nil }
                        first = false
                        return "模拟网络异常，请重试"
                    }), HYAction("始终禁用"), HYAction("取消", role: .cancel)
                ])
                handle?.setActionEnabled(false, at: 1)
            }
        ])
        section("选择与校验", [
            example("时间选择与提交重试", "clock") { $0.pickTime($1) },
            example("输入校验与键盘避让", "text.cursor") { page, design in
                let field = HYInput.make(placeholder: "请输入 2 至 12 个字符")
                field.accessibilityLabel = "分组名称"
                field.addAction(UIAction { [weak field] _ in field?.resignFirstResponder() }, for: .editingDidEndOnExit)
                HYSheet.picker(from: page, design: page.material.selectedSegmentIndex == 0 ? nil : design, title: "新建分组", content: field,
                               cancelTitle: "取消", confirmTitle: "完成", submit: {
                    let count = (field.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).count
                    return (2...12).contains(count) ? nil : "名称长度应为 2 至 12 个字符"
                }, onClose: { [weak page] in page?.record($0) })
            }
        ])
        section("系统面板与宽窗口", [
            row("带输入框的系统面板", icon: "keyboard") { [weak self] _ in
                guard let self else { return }
                let field = HYInput.make(placeholder: "点此检查键盘避让")
                field.returnKeyType = .done
                field.addAction(UIAction { [weak field] _ in field?.resignFirstResponder() }, for: .editingDidEndOnExit)
                HYSheet.show(from: self, content: group([
                    design.label("输入示例", HYFont.f17.semibold), field
                ], gap: 12), anchorWhenWide: false)
            },
            row("从当前按钮展开", icon: "rectangle.portrait.and.arrow.forward", subtitle: "宽窗口锚定按钮，窄窗口使用系统面板") { [weak self] button in
                self?.showPage(source: .anchor(button))
            },
            row("锚点失效时回退", icon: "rectangle.dashed", subtitle: "模拟来源已移除，仍能打开系统面板") { [weak self] _ in
                self?.showPage(source: .view { nil })
            }
        ])
    }

    private func showCustom(_ design: HYDesign, style: HYSheetPanelStyle) {
        let selection = style == .selection
        let icon = UIImageView(image: UIImage(systemName: "laptopcomputer",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 48, weight: .medium)))
        icon.contentMode = .center
        icon.tintColor = design.color(.primary)
        let title = design.label("工作电脑", HYFont.f17.semibold)
        title.textAlignment = .center
        let detail = design.label("最近活动 · 今天 09:41\n连接方式 · 无线网络", HYFont.f15.regular, color: .textSecondary)
        detail.textAlignment = .center
        let toggle = UIButton(type: .system)
        toggle.configuration = .plain()
        toggle.configuration?.title = "展开详情"
        detail.isHidden = true
        toggle.addAction(UIAction { [weak toggle, weak detail] _ in
            guard let detail else { return }
            detail.isHidden.toggle()
                (detail.superview as? GalleryColumn)?.invalidateContent()
            toggle?.configuration?.title = detail.isHidden ? "展开详情" : "收起详情"
        }, for: .touchUpInside)

        let content = GalleryColumn([icon, title, toggle, detail], spacing: 12)
        content.insets = .init(top: 28, leading: 24, bottom: 16, trailing: 24)
        if selection {
            let choices = UISegmentedControl(items: ["全部通知", "仅重要通知", "静音"])
            choices.selectedSegmentIndex = 0
            choices.accessibilityLabel = "通知方式"
            content.addSubview(choices)
        }
        let close = UIButton(type: .system)
        var config = UIButton.Configuration.filled()
        #if compiler(>=6.2)
        if #available(iOS 26, *), !UIAccessibility.isReduceTransparencyEnabled,
           design.theme.material != .blur, design.theme.material != .solid {
            config = .prominentGlass()
        }
        #endif
        config.baseBackgroundColor = design.color(.primary)
        config.cornerStyle = .capsule
        config.title = selection ? "完成" : "关闭"
        config.contentInsets = .init(top: 15, leading: 12, bottom: 15, trailing: 12)
        close.configuration = config
        content.addSubview(close)
        let handle = HYSheet.custom(from: self, design: material.selectedSegmentIndex == 0 ? nil : design, content: content, style: style,
                                    onClose: { [weak self] in self?.record($0) })
        close.addAction(UIAction { [weak handle] _ in handle?.close() }, for: .touchUpInside)
    }

    private func example(_ title: String, _ icon: String, run: @escaping (SheetGallery, HYDesign) -> Void) -> UIButton {
        row(title, icon: icon) { [weak self] _ in
            guard let self else { return }
            let choices: [HYDesign.Material] = [design.theme.material, .glass, .blur, .solid]
            let selected = choices[material.selectedSegmentIndex]
            let patch = Data(#"{"theme":{"material":"\#(selected.rawValue)"}}"#.utf8)
            do { run(self, try design.applying(overrides: patch)) }
            catch { notify("材质配置加载失败") }
        }
    }

    @discardableResult
    private func show(_ snapshot: HYDesign, _ title: String, _ message: String?, _ actions: [HYAction],
                      content: UIView? = nil, backdrop: Bool = true) -> HYOverlayHandle? {
        HYSheet.actions(from: self, design: material.selectedSegmentIndex == 0 ? nil : snapshot, title: title, message: message, content: content,
                        dismissOnBackdrop: backdrop, actions: actions, onClose: { [weak self] in self?.record($0) })
    }

    private func record(_ reason: HYOverlayHandle.Reason) {
        let text: String
        switch reason {
        case .action(let index): text = "已完成操作，原始下标 \(index)"
        case .cancel: text = "已取消"
        case .backdrop: text = "点击遮罩关闭"
        case .programmatic: text = "已主动关闭"
        case .hostRemoved: text = "宿主已移除"
        @unknown default: text = "已关闭"
        }
        result.text = text
        view.setNeedsLayout()
        if viewIfLoaded?.window != nil { notify(text) }
    }

    private func pickTime(_ snapshot: HYDesign) {
        let picker = UIDatePicker()
        picker.datePickerMode = .time
        picker.preferredDatePickerStyle = .wheels
        picker.date = selectedTime
        var first = true
        HYSheet.picker(from: self, design: material.selectedSegmentIndex == 0 ? nil : snapshot, title: "提醒时间", content: picker,
                       cancelTitle: "关闭", confirmTitle: "保存", submit: {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard first else { return nil }
            first = false
            return "模拟保存失败，请确认时间后重试"
        }, onClose: { [weak self] reason in
            guard let self else { return }
            guard case .action = reason else { record(reason); return }
            selectedTime = picker.date
            let text = "已选择 " + picker.date.formatted(date: .omitted, time: .shortened)
            result.text = text
            view.setNeedsLayout()
            notify(text)
        })
    }

    private func showPage(source: HYPresentationSource) {
        let page = PanelPage()
        page.view.backgroundColor = design.color(.background)
        HYSheet.show(from: self, controller: page, source: source)
    }
}

private final class PanelPage: UIViewController {
    private lazy var done = HYButton("关闭面板") { [weak self] in self?.dismiss(animated: true) }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.addSubview(done)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let area = HYViewport.resolve(in: view).frame
        let fit = done.sizeThatFits(area.size)
        done.bounds.size = CGSize(
            width: min(area.width, fit.width), height: min(area.height, fit.height))
        done.center = CGPoint(x: area.midX, y: area.midY)
    }
}
