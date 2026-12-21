import UIKit
import HYUIKit

final class ButtonGallery: GalleryPage {
    override func render() {
        nav.configure(title: "HYButton")
        let roles: [(String, HYButton.Role)] = [("主要", .primary), ("次要", .secondary), ("危险", .destructive), ("取消", .cancel)]
        section("按钮角色", roles.map { title, role in
            HYButton(title, role: role, design: design) { [weak self] in self?.notify("已点击「\(title)」") }
        }, gap: 12)
        let loading = HYButton("模拟加载", design: design) {}
        loading.addAction(UIAction { [weak loading] _ in
            loading?.loading = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak loading] in loading?.loading = false }
        }, for: .touchUpInside)
        let disabled = HYButton("不可用", role: .secondary, design: design) {}
        disabled.isEnabled = false
        section("交互状态", [hint("加载期间禁止重复点击，1.5 秒后恢复。"), loading, disabled], gap: 12)
    }
}

final class InputGallery: GalleryPage {
    override func render() {
        nav.configure(title: "HYInput")
        let field = HYInput.make(placeholder: "输入一段文字", design: design)
        field.accessibilityLabel = "示例文案"
        field.returnKeyType = .done
        let submit = { [weak self, weak field] in
            guard let self, let field, field.markedTextRange == nil else { return }
            let text = (field.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty {
                field.becomeFirstResponder()
                HYToast.warning("请先输入文字", in: view, design: design)
            } else {
                field.resignFirstResponder()
                HYToast.show(text, in: view, design: design, policy: .replace)
            }
        }
        field.addAction(UIAction { _ in submit() }, for: .editingDidEndOnExit)
        section("输入与校验", [
            field, HYButton("提交", design: design, action: submit),
            HYButton("清空并继续输入", role: .secondary, design: design) { [weak field] in
                field?.text = nil
                field?.becomeFirstResponder()
            }
        ], gap: 12)
    }
}

final class AlertGallery: GalleryPage {
    override func render() {
        nav.configure(title: "HYAlert")
        section("居中弹窗", [
            row("确认操作", icon: "checkmark.circle") { [weak self] _ in self?.confirm() },
            row("提交失败与重试", icon: "arrow.clockwise") { [weak self] _ in self?.retry() }
        ])
    }

    private func confirm() {
        HYAlert.show(from: self, design: design, title: "确认操作", message: "确认后会显示提示。", actions: [
            HYAction("取消", role: .cancel),
            HYAction("确认", role: .primary, behavior: .dismiss { [weak self] in self?.notify("已确认") })
        ])
    }

    private func retry() {
        var first = true
        HYAlert.show(from: self, design: design, title: "模拟提交", message: "第一次会失败，再次提交即可成功。", actions: [
            HYAction("取消", role: .cancel),
            HYAction("提交", role: .primary, behavior: .submit {
                try? await Task.sleep(nanoseconds: 800_000_000)
                if first {
                    first = false
                    return "模拟网络异常，请再次提交"
                }
                return nil
            })
        ]) { [weak self] reason in
            if case .action = reason { self?.notify("提交成功") }
        }
    }
}

final class SheetGallery: GalleryPage {
    override func render() {
        nav.configure(title: "HYSheet")
        section("面板类型", [
            row("底部操作列表", icon: "list.bullet") { [weak self] _ in self?.actions() },
            row("带输入框的系统面板", icon: "keyboard") { [weak self] _ in
                guard let self else { return }
                let field = design.input(placeholder: "点此检查键盘避让")
                field.returnKeyType = .done
                field.addAction(UIAction { [weak field] _ in field?.resignFirstResponder() }, for: .editingDidEndOnExit)
                HYSheet.show(from: self, design: design, content: group([
                    design.label("输入示例", HYFont.f17.semibold), field
                ], gap: 12), anchorWhenWide: false)
            }
        ])
    }

    private func actions() {
        HYSheet.actions(from: self, design: design, title: "模拟操作", actions: [
            HYAction("收藏", role: .primary, behavior: .dismiss { [weak self] in self?.notify("模拟收藏成功") }),
            HYAction("删除", role: .destructive, behavior: .dismiss { [weak self] in self?.notify("未删除任何数据") }),
            HYAction("取消", role: .cancel)
        ])
    }
}

final class NavigationGallery: GalleryPage {
    override func render() {
        nav.configure(title: "HYNavigation", trailing: [
            .init("detail", symbol: "rectangle.stack", label: "查看详情") { [weak self] in self?.open($0) }
        ], scroll: .fixed)
        section("页面导航", [
            row("从页面按钮进入", icon: "arrow.right.circle") { [weak self] in self?.open(.anchor($0)) },
            row("使用默认转场进入", icon: "rectangle.stack") { [weak self] _ in self?.open(nil) },
            hint("也可点击右上角图标，再从屏幕边缘滑动返回。")
        ])
    }

    private func open(_ source: HYPresentationSource?) {
        nav.push(Detail(settings: settings), source: source)
    }

    private final class Detail: GalleryPage {
        override func render() {
            nav.configure(title: "二级页面")
            section("返回", [
                HYButton("返回上一页", design: design) { [weak self] in
                    self?.navigationController?.popViewController(animated: true)
                }
            ])
        }
    }
}

final class PresentationGallery: GalleryPage {
    override func render() {
        nav.configure(title: "HYPresentation", trailing: [
            .init("panel", symbol: "square.and.arrow.up", label: "从导航栏展示") { [weak self] in self?.showPanel($0) }
        ])
        section("转场来源", [
            row("从页面按钮展示", icon: "arrow.up.square") { [weak self] in self?.showPanel(.anchor($0)) },
            hint("对比页面按钮和右上角图标。在宽窗口中观察弹出框是否对准对应来源。")
        ])
    }

    private func showPanel(_ source: HYPresentationSource) {
        let label = design.label("点击外部或下滑关闭，再换一个来源打开。", HYFont.f17.regular)
        HYSheet.show(from: self, design: design, content: label, source: source)
    }
}

final class DesignGallery: GalleryPage {
    override func render() {
        nav.configure(title: "HYUIDesign")
        addThemeControls()
        let colors: [HYColor] = [.primary, .onPrimary, .background, .canvas, .textPrimary, .textSecondary, .destructive]
        section("语义颜色", colors.map { key in
            let swatch = UIView()
            swatch.backgroundColor = design.color(key)
            swatch.layer.cornerRadius = 8
            swatch.layer.borderColor = UIColor.separator.cgColor
            swatch.layer.borderWidth = 0.5
            swatch.widthAnchor.constraint(equalToConstant: 36).isActive = true
            swatch.heightAnchor.constraint(equalToConstant: 36).isActive = true
            let pair = design.palette[key.rawValue]
            let values = [pair?.light, pair?.dark].compactMap { $0 }.joined(separator: "  /  ")
            let text = UIStackView(arrangedSubviews: [design.label(key.rawValue, HYFont.f15.medium), hint(values)])
            text.axis = .vertical
            let line = UIStackView(arrangedSubviews: [swatch, text])
            line.spacing = 12
            line.alignment = .center
            return line
        }, gap: 12)
        section("字体", [
            design.label("标题 17 pt · 粗体", HYFont.f17.bold),
            design.label("正文 15 pt · 中等", HYFont.f15.medium),
            design.label("说明 13 pt · 常规", HYFont.f13.regular, color: .textSecondary)
        ], gap: 12)
    }
}
