import UIKit
@_exported import HYUIDesign

private final class DesignTextField: UITextField {
    var minimumHeight: CGFloat = 0 { didSet { invalidateIntrinsicContentSize() } }

    var adjustsLineHeightForContent = true

    private func measuredHeight(_ native: CGFloat) -> CGFloat {
        let minimum = max(minimumHeight, native)
        guard adjustsLineHeightForContent, let font else { return minimum }
        let value = text ?? ""
        return HYTextLineMetrics.height(for: value.isEmpty ? (placeholder ?? "") : value, font: font, minimum: minimum)
    }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width, height: measuredHeight(size.height))
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let result = super.sizeThatFits(size)
        return CGSize(width: result.width, height: measuredHeight(result.height))
    }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        hyRefreshDesignContext()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        hyRefreshDesignContext()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        hyRefreshDesignContext()
    }
}

@MainActor
public extension HYDesign {
    /// 按当前快照创建单行输入框。组件提供字体、颜色、清除按钮与最小高度，校验和键盘行为由宿主决定。
    func input(placeholder: String, adjustsLineHeightForContent: Bool = true) -> UITextField {
        let field = DesignTextField()
        field.adjustsLineHeightForContent = adjustsLineHeightForContent
        if adjustsLineHeightForContent {
            field.addAction(UIAction { [weak field] _ in field?.invalidateIntrinsicContentSize() }, for: .editingChanged)
        }
        field.placeholder = placeholder
        field.clearButtonMode = .whileEditing
        field.font = font(HYFont.f17.regular)
        field.adjustsFontForContentSizeCategory = fonts.dynamicType
        field.textColor = color(.textPrimary)
        field.tintColor = color(.primary)
        field.borderStyle = .roundedRect
        field.minimumHeight = components.input.height
        return field
    }
}

/// 原生单行输入框和带标题、计数的表单输入组件。
@MainActor
public enum HYInput {
    /// 使用指定占位文案和设计快照创建输入框。需要页面级样式时传入 `design`。
    public static func make(placeholder: String, design: HYDesign? = nil, context: HYDesignContext? = nil,
                            adjustsLineHeightForContent: Bool = true) -> UITextField {
        if context == nil, let design {
            return design.input(placeholder: placeholder, adjustsLineHeightForContent: adjustsLineHeightForContent)
        }
        let field = (context ?? .shared).snapshot.design.input(
            placeholder: placeholder, adjustsLineHeightForContent: adjustsLineHeightForContent)
        let context = context ?? field.hyDesignSource(tracksHierarchy: false)
        var pending: HYDesignSnapshot?
        func apply(_ field: UITextField, _ value: HYDesignSnapshot) {
            pending = nil
            value.apply(to: field)
            field.placeholder = value.text(placeholder)
            field.font = value.design.font(HYFont.f17.regular)
            field.adjustsFontForContentSizeCategory = value.design.fonts.dynamicType
            field.textColor = value.design.color(.textPrimary)
            field.tintColor = value.design.color(.primary)
            (field as? DesignTextField)?.minimumHeight = value.design.components.input.height
        }
        context.bind(field, key: "HYInput.field") { field, snapshot, _ in
            if field.markedTextRange == nil { apply(field, snapshot) }
            else { pending = snapshot }
        }
        field.addAction(UIAction { [weak field] _ in
            if let field, field.markedTextRange == nil, let pending { apply(field, pending) }
        }, for: [.editingChanged, .editingDidEnd])
        return field
    }

    /// 带标题、下划线和计数的单行表单。allowedCharacters 仅作用于用户确认的输入。
    public static func singleLine(title: String = "", placeholder: String, maximumLength: Int? = nil,
                                  helperText: String? = nil, keyboardType: UIKeyboardType = .default,
                                  returnKeyType: UIReturnKeyType = .default, allowedCharacters: CharacterSet? = nil,
                                  clearButtonLabel: String = "清除", design: HYDesign? = nil,
                                  context: HYDesignContext? = nil) -> HYInputView {
        HYInputView(title: title, placeholder: placeholder, maximumLength: maximumLength,
                    helperText: helperText, keyboardType: keyboardType, returnKeyType: returnKeyType,
                    style: .singleLine(allowed: allowedCharacters, clearLabel: clearButtonLabel),
                    design: context?.snapshot.design ?? design ?? HYDesignContext.shared.snapshot.design,
                    context: context, inheritsDesign: design == nil)
    }

    /// 多行表单随文字和占位文案增长。外层页面负责滚动和键盘避让。
    public static func multiline(title: String = "", placeholder: String, maximumLength: Int? = nil,
                                 helperText: String? = nil, minimumHeight: CGFloat = 24,
                                 keyboardType: UIKeyboardType = .default, design: HYDesign? = nil,
                                 context: HYDesignContext? = nil) -> HYInputView {
        HYInputView(title: title, placeholder: placeholder, maximumLength: maximumLength,
                    helperText: helperText, keyboardType: keyboardType, returnKeyType: .default,
                    style: .multiline(minimumHeight: max(24, minimumHeight)),
                    design: context?.snapshot.design ?? design ?? HYDesignContext.shared.snapshot.design,
                    context: context, inheritsDesign: design == nil)
    }
}
