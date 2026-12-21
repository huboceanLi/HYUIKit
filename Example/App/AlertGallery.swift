import UIKit
import HYUIKit

/// 所有操作仅用于验证弹窗行为，不访问网络或修改业务数据。
final class AlertGallery: GalleryPage {
    private let layoutPicker = UISegmentedControl(items: ["跟随主题", "优先横排", "纵排"])
    private let materialPicker = UISegmentedControl(items: ["主题", "玻璃", "模糊", "实色"])
    private let backdrop = UISwitch()
    private let result = UILabel()
    private var layout: HYDesign.Layout? {
        switch layoutPicker.selectedSegmentIndex {
        case 1: return .horizontal
        case 2: return .vertical
        default: return nil
        }
    }

    override func render() {
        nav.configure(title: "HYAlert", scroll: .fixed)
        addThemeControls()
        if layoutPicker.selectedSegmentIndex < 0 { layoutPicker.selectedSegmentIndex = 0 }
        layoutPicker.accessibilityLabel = "双按钮排列方式"
        if materialPicker.selectedSegmentIndex < 0 { materialPicker.selectedSegmentIndex = 0 }
        materialPicker.accessibilityLabel = "弹窗材质"
        backdrop.accessibilityLabel = "点遮罩关闭"
        backdrop.onTintColor = design.color(.primary)
        let toggle = UIStackView(arrangedSubviews: [design.label("点遮罩关闭", HYFont.f15.medium), backdrop])
        toggle.alignment = .center
        toggle.spacing = 8
        result.font = design.font(HYFont.f13.regular)
        result.adjustsFontForContentSizeCategory = design.fonts.dynamicType
        result.textColor = design.color(.textSecondary)
        result.numberOfLines = 0
        if result.text == nil { result.text = "关闭后可查看操作结果。所有提交均为模拟操作。" }
        section("展示设置", [
            materialPicker,
            hint("玻璃需要 iOS 26 或更高版本。开启「降低透明度」时自动使用实色。"),
            layoutPicker, toggle, result
        ], gap: 12)

        section("基础样式", [
            example("单按钮提示", "info.circle") { page in
                page.show("保存成功", "更改已保存在本机。", actions: [HYAction("知道了", role: .primary)])
            },
            example("确认操作", "checkmark.circle") { page in
                page.show("确认操作", "切换上方选项，对比横排与纵排。", actions: [
                    HYAction("取消", role: .cancel), HYAction("确认", role: .primary)
                ])
            },
            example("危险操作", "trash") { page in
                page.show("移除草稿？", "这里只演示操作样式，不会删除数据。", actions: [
                    HYAction("移除", role: .destructive, behavior: .submit(Self.simulateSuccess)),
                    HYAction("取消", role: .cancel)
                ])
            },
            example("三按钮与操作顺序", "list.number") { page in
                page.show("离开编辑页？", actions: [
                    HYAction("保存草稿", role: .primary), HYAction("放弃修改", role: .destructive),
                    HYAction("继续编辑", role: .cancel)
                ])
            },
            example("长按钮自动纵排", "textformat.size") { page in
                page.show("同步记录", actions: [
                    HYAction("取消", role: .cancel), HYAction("保留本地版本并重新同步所有记录", role: .primary)
                ])
            }
        ])
        section("内容与布局", [
            example("图标与富文本", "paintbrush") { $0.richText() },
            example("长正文滚动", "text.alignleft") { page in
                let body = (1...18).map { "第 \($0) 项   试着滚动正文，检查底部操作能否随时点击。" }.joined(separator: "\n\n")
                page.show("使用说明", body, alignment: .natural, actions: [HYAction("已阅读", role: .primary)])
            },
            example("输入校验与键盘避让", "keyboard") { $0.inputExample() },
            example("勾选后启用确认", "checkmark.circle") { $0.consent() },
            example("可选勾选与提交重试", "arrow.triangle.2.circlepath") { $0.optionalCheck() }
        ])
        section("提交与关闭", [
            example("提交失败与重试", "arrow.clockwise") { $0.retry() },
            example("点击后保持弹窗", "plus.circle") { page in
                let count = page.design.label("已点击 0 次", HYFont.f17.medium)
                count.textAlignment = .center
                var taps = 0
                page.show("连续操作", content: count, actions: [
                    HYAction("加一次", role: .primary, behavior: .keepOpen {
                        taps += 1
                        count.text = "已点击 \(taps) 次"
                    }), HYAction("完成", role: .cancel)
                ])
            },
            example("主动关闭与取消提交", "timer") { page in
                let handle = page.show("将在 3 秒后自动关闭", "立即点击提交，观察关闭后是否还有迟到的错误提示。", actions: [
                    HYAction("取消", role: .cancel),
                    HYAction("提交", role: .primary, behavior: .submit {
                        try? await Task.sleep(nanoseconds: 5_000_000_000)
                        return "迟到的结果"
                    })
                ])
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak handle] in handle?.close() }
            }
        ])
    }

    private func example(_ title: String, _ symbol: String, run: @escaping (AlertGallery) -> Void) -> UIButton {
        row(title, icon: symbol) { [weak self] _ in
            guard let self else { return }
            HYToast.hide(in: view)
            run(self)
        }
    }

    @discardableResult
    private func show(_ title: String, _ message: String? = nil, content: UIView? = nil,
                      image: UIImage? = nil, attributed: NSAttributedString? = nil,
                      alignment: NSTextAlignment = .center, actions: [HYAction]) -> HYOverlayHandle? {
        let snapshot: HYDesign
        do {
            let materials: [HYDesign.Material] = [design.theme.material, .glass, .blur, .solid]
            let selected = materials[materialPicker.selectedSegmentIndex]
            let data = Data(#"{"theme":{"material":"\#(selected.rawValue)"}}"#.utf8)
            snapshot = selected == design.theme.material ? design : try design.applying(overrides: data)
        } catch {
            notify("材质配置加载失败")
            return nil
        }
        let checkbox = content is HYAlertCheckbox
        let options = HYAlertOptions(image: image, attributedMessage: attributed,
                                     titleAlignment: checkbox ? .natural : .center,
                                     messageAlignment: alignment, dismissOnBackdrop: backdrop.isOn)
        return HYAlert.show(from: self, design: snapshot, title: title, message: message,
                            content: content, layout: checkbox && layout == nil ? .vertical : layout,
                            options: options, actions: actions) { [weak self] reason in
            guard let self else { return }
            let text: String
            switch reason {
            case .action(let index): text = "点击了第 \(index + 1) 个操作"
            case .cancel: text = "已取消"
            case .backdrop: text = "点击遮罩关闭"
            case .programmatic: text = "已主动关闭"
            case .hostRemoved: text = "展示页面已移除"
            @unknown default: text = "弹窗已关闭"
            }
            result.text = "上次结果 · " + text
            if viewIfLoaded?.window != nil { notify(text) }
        }
    }

    private func richText() {
        let text = NSMutableAttributedString(string: "本次更新包含 ", attributes: [.font: design.font(HYFont.f17.regular)])
        text.append(NSAttributedString(string: "3 项改进", attributes: [
            .font: design.font(HYFont.f17.semibold), .foregroundColor: design.color(.primary)
        ]))
        show("更新说明", image: UIImage(systemName: "sparkles"), attributed: text,
             actions: [HYAction("知道了", role: .primary)])
    }

    private func inputExample() {
        let field = design.input(placeholder: "输入 2 至 12 个字符")
        field.accessibilityLabel = "昵称"
        field.returnKeyType = .done
        field.addAction(UIAction { [weak field] _ in field?.resignFirstResponder() }, for: .editingDidEndOnExit)
        show("设置昵称", content: field, actions: [
            HYAction("取消", role: .cancel),
            HYAction("保存", role: .primary, behavior: .submit {
                let value = (field.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                return (2...12).contains(value.count) ? nil : "昵称长度应为 2 至 12 个字符"
            })
        ])
    }

    private static func simulateSuccess() async -> String? {
        try? await Task.sleep(nanoseconds: 1_600_000_000)
        return nil
    }

    private func consent() {
        let checkbox = HYAlertCheckbox("我已阅读并同意以上说明", design: design)
        let handle = show("确认阅读", "请先勾选下方选项，再点击确认。", content: checkbox, alignment: .natural, actions: [
            HYAction("确认", role: .primary, behavior: .submit(Self.simulateSuccess)),
            HYAction("取消", role: .cancel)
        ])
        checkbox.bind(to: handle, actionAt: 0)
    }

    private func optionalCheck() {
        let checkbox = HYAlertCheckbox("下次进入此页面时不再显示这条提醒", selected: true, design: design)
        var first = true
        show("提醒设置", "可选项不限制提交。首次提交会模拟失败，请观察勾选状态。", content: checkbox,
             alignment: .natural, actions: [
            HYAction("提交", role: .primary, behavior: .submit {
                let checked = checkbox.isSelected
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                guard first else { return nil }
                first = false
                return checked ? "已勾选，请重试" : "未勾选，请重试"
            }),
            HYAction("取消", role: .cancel)
        ])
    }

    private func retry() {
        var first = true
        let handle = show("模拟提交", "首次失败后请再次提交。禁用项应一直不可点。", actions: [
            HYAction("提交", role: .primary, behavior: .submit {
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                if first {
                    first = false
                    return "模拟网络异常，请再次提交"
                }
                return nil
            }),
            HYAction("禁用项"), HYAction("取消", role: .cancel)
        ])
        handle?.setActionEnabled(false, at: 1)
    }
}
