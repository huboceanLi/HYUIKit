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

/// 输入框子库入口，返回原生 `UITextField`，可直接设置代理和键盘类型。
@MainActor
public enum HYInput {
    /// 使用指定占位文案和设计快照创建输入框。需要页面级样式时传入 `design`。
    public static func make(placeholder: String, design: HYDesign = .current) -> UITextField {
        design.input(placeholder: placeholder)
    }
}
