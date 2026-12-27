import UIKit
import HYUIDesign

/// 通过 HYInput.singleLine 或 HYInput.multiline 创建。宿主决定何时聚焦、跳转和保存。
@MainActor
public final class HYInputView: UIView {
    enum Style {
        case singleLine(allowed: CharacterSet?, clearLabel: String)
        case multiline(minimumHeight: CGFloat)
    }

    public private(set) var state: HYInputState
    public var text: String { state.text }

    /// 绑定时立即提供当前状态，之后仅在状态改变时回调。
    public var onStateChange: ((HYInputState) -> Void)? {
        didSet { onStateChange?(state) }
    }
    /// 仅已确认的文本发生变化时回调，包括 setText 和清除。
    public var onTextChange: ((String) -> Void)?
    /// 单行按下 Return 时回调。组词或超限时忽略，多行保留换行。
    public var onSubmit: ((String) -> Void)?

    /// 默认按当前文字的实际笔画增高。关闭后恢复原生行高。
    public var adjustsLineHeightForContent = true {
        didSet {
            guard oldValue != adjustsLineHeightForContent else { return }
            titleLabel.adjustsLineHeightForContent = adjustsLineHeightForContent
            counter.adjustsLineHeightForContent = adjustsLineHeightForContent
            display.adjustsLineHeightForContent = adjustsLineHeightForContent
            helperLabel?.adjustsLineHeightForContent = adjustsLineHeightForContent
            if let view = editor as? UITextView {
                HYTextLineLayoutDelegate.configure(view.layoutManager, enabled: adjustsLineHeightForContent)
            }
            invalidateIntrinsicContentSize()
            superview?.setNeedsLayout()
            setNeedsLayout()
        }
    }

    private var design: HYDesign
    private weak var helperLabel: HYAdaptiveLabel?
    private weak var clearIcon: UIImageView?
    private var pendingStyle: HYDesignSnapshot?
    private var placeholderKey: String
    private var localization: HYLocalization?
    private let style: Style
    private let editor: UIView & UITextInput
    private let events = EditorEvents()
    private let titleLabel: HYAdaptiveLabel
    private let counter: HYAdaptiveLabel
    private let display: HYAdaptiveLabel
    private let underline = UIView()
    private var placeholder: String
    private var clearButton: UIButton?
    private var lastWidth: CGFloat = 0

    init(title: String, placeholder: String, maximumLength: Int?, helperText: String?,
         keyboardType: UIKeyboardType, returnKeyType: UIReturnKeyType, style: Style, design: HYDesign,
         context: HYDesignContext? = nil, inheritsDesign: Bool = false) {
        placeholderKey = placeholder
        self.design = design
        self.style = style
        self.placeholder = placeholder
        state = HYInputState(maximumLength: maximumLength)
        titleLabel = design.label(title, HYFont.size(14).medium)
        counter = design.label("", HYFont.f13.regular)
        display = design.label("", HYFont.f17.regular)
        let appearance: UIKeyboardAppearance
        switch design.theme.mode {
        case .system: appearance = .default
        case .dark: appearance = .dark
        case .light: appearance = .light
        }
        switch style {
        case .singleLine:
            let field = UITextField()
            field.keyboardType = keyboardType
            field.returnKeyType = returnKeyType
            field.keyboardAppearance = appearance
            editor = field
        case .multiline:
            let view = UITextView()
            view.keyboardType = keyboardType
            view.keyboardAppearance = appearance
            editor = view
        }
        super.init(frame: .zero)
        events.owner = self
        editor.tintColor = design.color(.primary)
        editor.backgroundColor = .clear
        editor.accessibilityIdentifier = "HYInput.editor"
        buildLayout(helperText: helperText)
        updatePlaceholder()
        render()
        let source = context ?? (inheritsDesign ? hyDesignSource(tracksHierarchy: false) : nil)
        source?.bind(self, key: "HYInput") { input, snapshot, _ in
            input.titleLabel.text = snapshot.text(title)
            input.helperLabel?.text = helperText.map { snapshot.text($0) }
            if case let .singleLine(_, label) = input.style {
                input.clearButton?.accessibilityLabel = snapshot.text(label)
            }
            input.applyStyle(snapshot)
        }
    }

    private func applyStyle(_ snapshot: HYDesignSnapshot) {
        // 不在输入法组词中途设置编辑器字体或键盘外观。
        guard editor.markedTextRange == nil else { pendingStyle = snapshot; return }
        pendingStyle = nil
        design = snapshot.design
        snapshot.apply(to: self)
        localization = snapshot.localization
        placeholder = snapshot.text(placeholderKey)
        let ink = design.color(.textPrimary)
        titleLabel.font = design.font(HYFont.size(14).medium)
        titleLabel.textColor = ink.withAlphaComponent(0.34)
        counter.font = design.font(HYFont.f13.regular)
        helperLabel?.font = counter.font
        helperLabel?.textColor = ink.withAlphaComponent(0.48)
        clearIcon?.tintColor = design.color(.textSecondary)
        display.font = design.font(HYFont.f17.regular)
        display.textColor = ink
        for label: UILabel? in [titleLabel, counter, display, helperLabel] {
            label?.adjustsFontForContentSizeCategory = design.fonts.dynamicType
        }
        editor.tintColor = design.color(.primary)
        let mode = design.theme.mode
        let keyboard: UIKeyboardAppearance = mode == .system ? .default : mode == .dark ? .dark : .light
        if let field = editor as? UITextField {
            field.font = display.font
            field.textColor = display.isHidden ? ink : .clear
            field.keyboardAppearance = keyboard
            field.adjustsFontForContentSizeCategory = design.fonts.dynamicType
        } else if let view = editor as? UITextView {
            view.font = display.font
            view.textColor = ink
            view.keyboardAppearance = keyboard
            view.adjustsFontForContentSizeCategory = design.fonts.dynamicType
        }
        updatePlaceholder()
        render()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// 保留首尾空格和超限内容。回填相同的已确认值不会打断组词或移动光标。
    public func setText(_ text: String) {
        let value = editor is UITextField ? SingleLineText.normalize(text) : text
        guard value != state.text else { return }
        if let field = editor as? UITextField { field.text = value }
        if let view = editor as? UITextView { view.text = value }
        sync()
    }

    public func setPlaceholder(_ value: String) {
        placeholderKey = value
        let translated = localization?.text(value) ?? value
        guard translated != placeholder else { return }
        placeholder = translated
        updatePlaceholder()
        render()
    }

    /// 当前光标在组件坐标系中的位置，供外层滚动容器避让键盘使用。
    public var caretRect: CGRect? {
        guard isFirstResponder, let range = editor.selectedTextRange else { return nil }
        return editor.convert(editor.caretRect(for: range.end), to: self)
    }

    public override var canBecomeFirstResponder: Bool { editor.canBecomeFirstResponder }
    public override var isFirstResponder: Bool { editor.isFirstResponder }
    @discardableResult public override func becomeFirstResponder() -> Bool { editor.becomeFirstResponder() }
    @discardableResult public override func resignFirstResponder() -> Bool { editor.resignFirstResponder() }

    private func buildLayout(helperText: String?) {
        let ink = design.color(.textPrimary)
        titleLabel.textColor = ink.withAlphaComponent(0.34)
        titleLabel.isAccessibilityElement = false
        counter.accessibilityIdentifier = "HYInput.counter"
        counter.numberOfLines = 1
        for child: UIView in [titleLabel, counter, editor, display, underline] { addSubview(child) }
        if let helperText, !helperText.isEmpty {
            let helper = design.label(helperText, HYFont.f13.regular)
            helperLabel = helper
            helper.textColor = ink.withAlphaComponent(0.48)
            addSubview(helper)
        }
        underline.accessibilityIdentifier = "HYInput.underline"
        display.isAccessibilityElement = false
        display.isUserInteractionEnabled = false
        if let field = editor as? UITextField, case .singleLine(_, let clearLabel) = style {
            field.font = display.font
            field.textColor = ink
            field.adjustsFontForContentSizeCategory = design.fonts.dynamicType
            field.delegate = events
            field.clearButtonMode = .never
            field.addTarget(self, action: #selector(fieldChanged), for: .editingChanged)
            display.numberOfLines = 1
            display.lineBreakMode = .byTruncatingTail
            installClearButton(label: clearLabel)
        } else if let view = editor as? UITextView {
            view.font = display.font
            view.adjustsFontForContentSizeCategory = design.fonts.dynamicType
            view.textColor = ink
            view.delegate = events
            view.isScrollEnabled = false
            HYTextLineLayoutDelegate.configure(view.layoutManager, enabled: adjustsLineHeightForContent)
            view.textContainerInset = .zero
            view.textContainer.lineFragmentPadding = 0
        }
    }

    private func installClearButton(label: String) {
        let button = UIButton(type: .custom)
        button.accessibilityIdentifier = "HYInput.clear"
        button.accessibilityLabel = label
        button.addTarget(self, action: #selector(clearText), for: .touchUpInside)
        addSubview(button)
        let icon = UIImageView(image: clearImage() ?? UIImage(systemName: "xmark.circle.fill"))
        icon.contentMode = .scaleAspectFit
        clearIcon = icon
        icon.tintColor = design.color(.textSecondary)
        button.addSubview(icon)
        clearButton = button
    }

    private func clearImage() -> UIImage? {
        for host in [Bundle(for: HYInputView.self), Bundle.main] {
            guard let url = host.url(forResource: "HYUIInputResources", withExtension: "bundle"),
                  let bundle = Bundle(url: url) else { continue }
            for scale in (traitCollection.displayScale >= 3 ? [3, 2] : [2, 3]) {
                guard let path = bundle.path(forResource: "HYInputClear@\(scale)x", ofType: "png"),
                      let image = UIImage(contentsOfFile: path) else { continue }
                return image
            }
        }
        return nil
    }

    private func updatePlaceholder() {
        let title = titleLabel.text ?? ""
        editor.accessibilityLabel = title.isEmpty ? placeholder : title
        let color = design.color(.textPrimary).withAlphaComponent(0.20)
        if let field = editor as? UITextField {
            field.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [.foregroundColor: color])
        } else {
            display.text = placeholder
            display.textColor = color
            editor.accessibilityHint = placeholder
        }
    }

    private func render() {
        let valid = state.isWithinLimit
        let ink = design.color(.textPrimary)
        let error = design.color(.destructive)
        let count = state.counterText
        counter.text = count
        counter.isHidden = count == nil
        counter.textColor = valid ? ink.withAlphaComponent(0.48) : error
        underline.backgroundColor = !valid ? error : (state.isEditing ? design.color(.primary) : ink.withAlphaComponent(0.06))
        if let field = editor as? UITextField {
            let clear = state.isEditing && field.hasText
            clearButton?.isHidden = !clear
            // 失焦时只由标签绘制长文本。系统输入框始终保留触摸和读屏语义。
            let preview = !state.isEditing && field.hasText
            if display.isHidden == preview {
                display.isHidden = !preview
                field.textColor = preview ? .clear : ink
            }
            display.text = preview ? state.text : nil
        } else {
            display.isHidden = !state.displayedText.isEmpty
        }
        invalidateIntrinsicContentSize()
        superview?.setNeedsLayout()
        setNeedsLayout()
    }

    public override func didMoveToSuperview() {
        super.didMoveToSuperview()
        hyRefreshDesignContext()
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        hyRefreshDesignContext()
    }

    public override var intrinsicContentSize: CGSize {
        let width = bounds.width > 0 ? bounds.width : superview?.bounds.width ?? 0
        return CGSize(width: UIView.noIntrinsicMetric, height: measure(width: width, apply: false))
    }

    public override func sizeThatFits(_ size: CGSize) -> CGSize {
        let width = max(0, size.width)
        return CGSize(width: width, height: measure(width: width, apply: false))
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        hyRefreshDesignContext()
        // 约束宿主首次测量可能尚未分配宽度，换行后的高度按新宽度再通知一次。
        if bounds.width != lastWidth {
            lastWidth = bounds.width
            invalidateIntrinsicContentSize()
        }
        _ = measure(width: bounds.width, apply: true)
    }

    /// 标题给计数器留出空间，正文和占位符共用可用宽度。高度测量不会移动光标。
    private func measure(width: CGFloat, apply: Bool) -> CGFloat {
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let hasHeader = !(titleLabel.text ?? "").isEmpty || !counter.isHidden
        let countWidth = counter.isHidden ? 0 : min(width, ceil(counter.intrinsicContentSize.width))
        let titleWidth = max(0, width - 12 - countWidth - (countWidth > 0 ? 8 : 0))
        let titleSize = titleLabel.sizeThatFits(
            CGSize(width: max(1, titleWidth), height: .greatestFiniteMagnitude))
        let headerHeight =
            hasHeader ? ceil(max(18, titleSize.height, counter.intrinsicContentSize.height)) : 0
        let rowY = hasHeader ? headerHeight + 8 : 0
        let hasClear = clearButton?.isHidden == false
        let clearWidth = hasClear ? min(44, width) : 0
        let editWidth = width - clearWidth
        let limit = CGSize(width: max(1, editWidth), height: .greatestFiniteMagnitude)
        let rowHeight: CGFloat
        switch style {
        case .singleLine:
            let minimum = ceil(max(24, display.font.lineHeight, editor.sizeThatFits(limit).height))
            let text = state.displayedText.isEmpty ? placeholder : state.displayedText
            rowHeight = adjustsLineHeightForContent
                ? HYTextLineMetrics.height(for: text, font: display.font, minimum: minimum,
                                           width: state.isEditing ? .greatestFiniteMagnitude : editWidth)
                : minimum
        case .multiline(let minimum):
            let hint = display.isHidden ? 0 : display.sizeThatFits(limit).height
            rowHeight =
                width > 0 ? ceil(max(minimum, hint, editor.sizeThatFits(limit).height)) : minimum
        }
        let lineY = rowY + rowHeight + 16
        let thickness: CGFloat = state.isEditing ? 2 : 0.5
        let helperHeight = ceil(
            helperLabel?.sizeThatFits(
                CGSize(width: max(1, width), height: .greatestFiniteMagnitude)
            ).height ?? 0)
        let lineBottom = lineY + thickness
        if apply {
            titleLabel.frame = CGRect(
                x: rtl ? width - titleWidth : 0, y: 0, width: titleWidth, height: headerHeight)
            counter.frame = CGRect(
                x: rtl ? min(12, width - countWidth) : max(0, width - countWidth - 12), y: 0,
                width: countWidth, height: headerHeight)
            editor.frame = CGRect(
                x: rtl ? clearWidth : 0, y: rowY, width: editWidth, height: rowHeight)
            let hintHeight = min(rowHeight, ceil(display.sizeThatFits(limit).height))
            display.frame = CGRect(
                x: editor.frame.minX,
                y: editor is UITextView ? rowY : rowY + (rowHeight - hintHeight) / 2,
                width: editWidth, height: hintHeight)
            underline.frame = CGRect(x: 0, y: lineY, width: width, height: thickness)
            helperLabel?.frame = CGRect(x: 0, y: lineBottom + 8, width: width, height: helperHeight)
            if hasClear {
                let y = max(0, editor.frame.midY - 22)
                clearButton?.frame = CGRect(
                    x: rtl ? 0 : editWidth, y: y, width: clearWidth, height: 44)
                clearIcon?.frame = CGRect(
                    x: rtl ? 0 : max(0, clearWidth - 20),
                    y: editor.frame.midY - y - 10, width: min(clearWidth, 20), height: 20)
            }
        }
        return max(44, lineBottom + (helperHeight > 0 ? 8 + helperHeight : 0))
    }

    @objc private func fieldChanged() { sync(userEdit: true) }

    @objc private func clearText() {
        guard let field = editor as? UITextField else { return }
        field.text = ""
        sync()
    }

    private func beginEditing() {
        if editor.markedTextRange == nil {
            let end = editor.endOfDocument
            editor.selectedTextRange = editor.textRange(from: end, to: end)
        }
        sync()
    }

    private func sync(userEdit: Bool = false) {
        let composing = editor.markedTextRange != nil
        if !composing, let pendingStyle { applyStyle(pendingStyle) }
        var value = (editor as? UITextView)?.text ?? ""
        if let field = editor as? UITextField, case .singleLine(let allowed, _) = style {
            let raw = field.text ?? ""
            value = raw
            if !composing {
                let filter = userEdit ? allowed : nil
                value = SingleLineText.normalize(raw, allowed: filter)
                if value != raw {
                    // UIKit 的光标偏移按 UTF-16 计算，过滤后用同一段前缀还原位置。
                    let start = field.beginningOfDocument
                    let offset = field.selectedTextRange.map { field.offset(from: start, to: $0.start) } ?? raw.utf16.count
                    let prefix = String(decoding: raw.utf16.prefix(max(0, offset)), as: UTF16.self)
                    let position = SingleLineText.normalize(prefix, allowed: filter).utf16.count
                    field.text = value
                    if let caret = field.position(from: field.beginningOfDocument, offset: position) {
                        field.selectedTextRange = field.textRange(from: caret, to: caret)
                    }
                }
            }
        }
        let previous = state
        let next = previous.updating(value, composing: composing, editing: editor.isFirstResponder)
        guard next != previous else { return }
        state = next
        render()
        onStateChange?(next)
        if next.text != previous.text, state.text == next.text { onTextChange?(next.text) }
    }

    @MainActor
    private final class EditorEvents: NSObject, UITextFieldDelegate, UITextViewDelegate {
        weak var owner: HYInputView?

        func textFieldDidBeginEditing(_ textField: UITextField) { owner?.beginEditing() }
        func textViewDidBeginEditing(_ textView: UITextView) { owner?.beginEditing() }
        func textViewDidChange(_ textView: UITextView) { owner?.sync() }
        func textViewDidEndEditing(_ textView: UITextView) { owner?.sync() }
        func textFieldDidEndEditing(_ textField: UITextField) {
            guard let owner else { return }
            owner.sync(userEdit: owner.state.isComposing)
        }
        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            guard let owner, textField.markedTextRange == nil, !owner.state.isComposing,
                  owner.state.isWithinLimit else { return false }
            owner.onSubmit?(owner.text)
            return true
        }
    }
}
