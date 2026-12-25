import UIKit

/// 只在选择开启时为行增加选择按钮。普通模式下行内控件继续接收事件，编辑时整行触发选择。
final class ListSelectionView: UIView {
    let content: UIView
    private let button = UIButton(type: .custom)
    private var action: (() -> Void)?
    private var editing = false

    nonisolated static func inset(for width: CGFloat) -> CGFloat { min(max(0, width), 44) }

    init(content: UIView) {
        self.content = content
        super.init(frame: .zero)
        addSubview(button)
        addSubview(content)
        button.addTarget(self, action: #selector(toggle), for: .primaryActionTriggered)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    @objc private func toggle() { action?() }

    func update<Model>(
        model: Model, selection: HYListSelection<Model>, selected: Bool, editing: Bool,
        action: @escaping () -> Void
    ) {
        self.editing = editing
        self.action = action
        button.isEnabled = selection.canSelect(model)
        button.accessibilityLabel =
            selection.accessibilityLabel?(model) ?? content.accessibilityLabel
        // 编辑时 VoiceOver 只访问选择按钮，不会激活被覆盖的内容。
        accessibilityElements = editing ? [button] : [button, content]
        updateIndicator(model: model, selection: selection, selected: selected)
    }

    func updateIndicator<Model>(model: Model, selection: HYListSelection<Model>, selected: Bool) {
        button.isSelected = selected
        let image =
            selection.indicator?(model, selected)
            ?? UIImage(systemName: selected ? "checkmark.circle.fill" : "circle")
        var style = UIButton.Configuration.plain()
        style.image = image
        style.contentInsets = .zero
        button.configuration = style
        button.contentHorizontalAlignment = .leading
        setNeedsLayout()
    }

    var selectionButton: UIButton { button }

    func applyDirection(_ direction: UIUserInterfaceLayoutDirection) {
        let semantic: UISemanticContentAttribute =
            direction == .rightToLeft ? .forceRightToLeft : .forceLeftToRight
        guard semanticContentAttribute != semantic else { return }
        semanticContentAttribute = semantic
        button.semanticContentAttribute = semantic
        setNeedsLayout()
    }

    func contentFrame(in size: CGSize) -> CGRect {
        let width = Self.inset(for: size.width)
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        return CGRect(x: rtl ? 0 : width, y: 0, width: size.width - width, height: size.height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        content.frame = contentFrame(in: bounds.size)
        button.frame = bounds
        let width = Self.inset(for: bounds.width)
        let padding = max(0, (width - (button.configuration?.image?.size.width ?? 0)) / 2)
        if button.configuration?.contentInsets.leading != padding {
            button.configuration?.contentInsets.leading = padding
        }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event) else { return nil }
        if editing || hit === self
            || (hit === content && !(content is UIControl)
                && content.gestureRecognizers?.isEmpty != false)
        {
            return button
        }
        return hit
    }
}
