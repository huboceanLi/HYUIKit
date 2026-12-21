import UIKit
import HYUIKit

final class InputGallery: GalleryPage {
    private var name = ""
    private var notes = ""
    private var code = ""
    private weak var activeInput: HYInputView?
    private var lastViewport = CGSize.zero

    override func render() {
        nav.configure(title: "HYInput", trailing: [
            .init("dismiss", symbol: "keyboard.chevron.compact.down", label: "收起键盘") { [weak self] _ in
                self?.view.endEditing(true)
            }
        ], scroll: .fixed)
        addThemeControls()
        addForm()
        addFilter()
        addNativeInput()
    }

    private func addForm() {
        let nameField = HYInput.singleLine(title: "名称", placeholder: "输入名称", maximumLength: 12,
                                           helperText: "最多 12 个字符。试试拼音组词、组合表情和粘贴长文。",
                                           returnKeyType: .next, design: design)
        let details = HYInput.multiline(title: "备注", placeholder: "可以换行，内容越多，输入区越高。",
                                        maximumLength: 80, helperText: "剩余 20 个字符时开始计数。",
                                        minimumHeight: 72, design: design)
        nameField.setText(name)
        details.setText(notes)
        nameField.onTextChange = { [weak self] in self?.name = $0 }
        details.onTextChange = { [weak self] in self?.notes = $0 }
        nameField.onSubmit = { [weak details] _ in details?.becomeFirstResponder() }
        let summary = hint("")
        let save = HYButton("提交示例", design: design) { [weak self] in
            self?.view.endEditing(true)
            self?.notify("校验通过，示例内容仅保留在本页")
        }
        let update = { [weak nameField, weak details, weak summary, weak save] in
            guard let nameField, let details else { return }
            let states = [nameField.state, details.state]
            let composing = states.contains { $0.isComposing }
            let valid = states.allSatisfy { $0.isWithinLimit }
            let nonempty = !nameField.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            save?.isEnabled = !composing && valid && nonempty
            if composing {
                summary?.text = "正在组词，等待选词后更新计数"
            } else if !valid {
                summary?.text = "超限内容已保留，删减至限制内即可提交"
            } else {
                summary?.text = nonempty ? "名称已确认 \(nameField.text.count) 个字符" : "请输入名称后提交"
            }
        }
        for input in [nameField, details] {
            input.onStateChange = { [weak self, weak input] state in
                update()
                if state.isEditing, let input { self?.reveal(input) }
            }
        }
        section("单行与多行", [nameField, details, summary, save], gap: 20)
        section("计数边界", [
            row("剩余 20 个字符", icon: "number") { [weak details] _ in
                details?.setText(String(repeating: "示例文字", count: 15))
            },
            row("超出 1 个字符并失焦", icon: "exclamationmark.circle") { [weak self, weak details] _ in
                self?.view.endEditing(true)
                details?.setText(String(repeating: "示例文字", count: 20) + "👨‍👩‍👧‍👦")
            },
            row("清空备注并继续编辑", icon: "eraser") { [weak details] _ in
                details?.setText("")
                details?.becomeFirstResponder()
            }
        ])
    }

    private func addFilter() {
        let field = HYInput.singleLine(title: "编号", placeholder: "请粘贴 A12B34",
                                       helperText: "仅保留数字。点击下方回填，检查原值中的字母是否保留。",
                                       keyboardType: .numbersAndPunctuation, returnKeyType: .done,
                                       allowedCharacters: .decimalDigits, design: design)
        field.setText(code)
        field.onSubmit = { [weak field] _ in field?.resignFirstResponder() }
        field.onTextChange = { [weak self] in self?.code = $0 }
        field.onStateChange = { [weak self, weak field] state in
            if state.isEditing, let field { self?.reveal(field) }
        }
        section("输入过滤和回填", [
            field,
            row("回填原始编号", icon: "arrow.counterclockwise") { [weak field] _ in field?.setText("A12B34") },
            row("更换占位文案", icon: "text.cursor") { [weak field] _ in
                field?.setText("")
                field?.setPlaceholder("仅限数字")
            }
        ], gap: 12)
    }

    private func reveal(_ input: HYInputView) {
        activeInput = input
        DispatchQueue.main.async { [weak self, weak input] in
            guard let self, let input, input.isFirstResponder else { return }
            self.view.layoutIfNeeded()
            guard let caret = input.caretRect else { return }
            let target = input.convert(caret, to: self.scroll).insetBy(dx: -8, dy: -24)
            self.scroll.scrollRectToVisible(target, animated: false)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard lastViewport != scroll.bounds.size else { return }
        lastViewport = scroll.bounds.size
        if let activeInput, activeInput.isFirstResponder { reveal(activeInput) }
    }

    private func addNativeInput() {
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
        section("原生输入与校验", [
            field, HYButton("提交", design: design, action: submit),
            HYButton("清空并继续输入", role: .secondary, design: design) { [weak field] in
                field?.text = nil
                field?.becomeFirstResponder()
            }
        ], gap: 12)
    }
}
