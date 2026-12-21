import UIKit
@_exported import HYUIDesign

@MainActor
public extension HYDesign {
    /// 按当前快照创建单行输入框。组件提供字体、颜色、清除按钮与最小高度，校验和键盘行为由宿主决定。
    func input(placeholder: String) -> UITextField {
        let field = UITextField()
        field.placeholder = placeholder
        field.clearButtonMode = .whileEditing
        field.font = font(HYFont.f17.regular)
        field.adjustsFontForContentSizeCategory = fonts.dynamicType
        field.textColor = color(.textPrimary)
        field.tintColor = color(.primary)
        field.borderStyle = .roundedRect
        field.heightAnchor.constraint(greaterThanOrEqualToConstant: components.input.height).isActive = true
        return field
    }
}

/// 原生单行输入框和带标题、计数的表单输入组件。
@MainActor
public enum HYInput {
    /// 使用指定占位文案和设计快照创建输入框。需要页面级样式时传入 `design`。
    public static func make(placeholder: String, design: HYDesign = .current) -> UITextField {
        design.input(placeholder: placeholder)
    }

    /// 带标题、下划线和计数的单行表单。allowedCharacters 仅作用于用户确认的输入。
    public static func singleLine(title: String = "", placeholder: String, maximumLength: Int? = nil,
                                  helperText: String? = nil, keyboardType: UIKeyboardType = .default,
                                  returnKeyType: UIReturnKeyType = .default, allowedCharacters: CharacterSet? = nil,
                                  clearButtonLabel: String = "清除", design: HYDesign = .current) -> HYInputView {
        HYInputView(title: title, placeholder: placeholder, maximumLength: maximumLength,
                    helperText: helperText, keyboardType: keyboardType, returnKeyType: returnKeyType,
                    style: .singleLine(allowed: allowedCharacters, clearLabel: clearButtonLabel), design: design)
    }

    /// 多行表单随文字和占位文案增长。外层页面负责滚动和键盘避让。
    public static func multiline(title: String = "", placeholder: String, maximumLength: Int? = nil,
                                 helperText: String? = nil, minimumHeight: CGFloat = 24,
                                 keyboardType: UIKeyboardType = .default, design: HYDesign = .current) -> HYInputView {
        HYInputView(title: title, placeholder: placeholder, maximumLength: maximumLength,
                    helperText: helperText, keyboardType: keyboardType, returnKeyType: .default,
                    style: .multiline(minimumHeight: max(24, minimumHeight)), design: design)
    }
}
