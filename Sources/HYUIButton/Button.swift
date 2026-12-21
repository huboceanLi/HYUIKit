import UIKit
@_exported import HYUIDesign

/// 使用统一设计配置的原生按钮。支持标题换行、最小触控高度和加载状态。
@MainActor
public final class HYButton: UIButton {
    /// 与弹层共用按钮语义，避免弹层依赖整个按钮子库。
    public typealias Role = HYButtonRole

    /// 显示活动指示器并阻止连点。恢复为 `false` 会重新启用按钮。
    public var loading = false {
        didSet {
            configuration?.showsActivityIndicator = loading
            isEnabled = !loading
        }
    }

    /// 创建按钮并绑定点击事件。
    /// - Parameters:
    ///   - title: 宿主已本地化的标题，同时用作无障碍标签。
    ///   - role: 主操作、次要操作、危险操作或取消。
    ///   - design: 当前页面的配置快照，默认使用项目配置。
    ///   - action: 点击时执行。若页面持有按钮，建议弱引用页面。
    public init(_ title: String, role: Role = .primary, design: HYDesign = .current,
                action: @escaping () -> Void) {
        super.init(frame: .zero)
        configuration = design.buttonStyle(title, role: role)
        accessibilityLabel = title
        heightAnchor.constraint(greaterThanOrEqualToConstant: design.components.button.height).isActive = true
        addAction(UIAction { _ in action() }, for: .touchUpInside)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}
