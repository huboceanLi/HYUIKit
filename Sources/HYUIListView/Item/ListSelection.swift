import UIKit

/// 行选择策略。列表只持有业务 ID，使用当前快照的模型判断可选性。
public struct HYListSelection<Model> {
    /// 一次最多选中一个，选择新行时替换旧行。
    public static var single: Self { Self(limit: 1, replacesPrevious: true) }
    /// 多选，不限制数量。
    public static var multiple: Self { Self(limit: .max, replacesPrevious: false) }
    /// 限制多选数量，达到上限后仍可取消。小于 1 时不允许新增选择。
    public static func multiple(maximumCount: Int) -> Self {
        Self(limit: max(0, maximumCount), replacesPrevious: false)
    }

    let limit: Int
    let replacesPrevious: Bool

    /// 设为 true 时，普通模式保留行原有操作，进入编辑状态才展示选择控件。
    public var onlyWhileEditing = false
    /// 搜索或筛选暂时移除行时保留已选 ID。跨分类复用时仍会重置。
    public var keepsMissingIDs = false
    /// 每次用户操作都重新校验。传入 false 可禁选或锁定已选行。
    public var canSelect: (Model) -> Bool = { _ in true }
    /// 自定义读屏标题。默认沿用内容视图的辅助功能名称。
    public var accessibilityLabel: ((Model) -> String?)?
    /// 可替换默认勾选图，参数依次为行模型和当前选中状态。
    public var indicator: ((Model, Bool) -> UIImage?)?
}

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

/// 选择集合保留操作顺序；索引只用于高频成员查询。重新绑定行时无需扫描所有已选项。
final class ListSelectionState<Model: Identifiable> {
    var configuration: HYListSelection<Model>?
    var editing = false
    var toggle: ((Model.ID) -> Void)?
    var onChange: (([Model.ID]) -> Void)?
    private(set) var ids: [Model.ID] = []
    private(set) var selected = Set<Model.ID>()

    var active: HYListSelection<Model>? {
        guard let configuration, editing || !configuration.onlyWhileEditing else { return nil }
        return configuration
    }

    func replace(_ values: [Model.ID], indices: [Model.ID: Int]) -> Set<Model.ID>? {
        var next: [Model.ID] = []
        var members = Set<Model.ID>()
        if let configuration, configuration.limit > 0 {
            for id in values where configuration.keepsMissingIDs || indices[id] != nil {
                guard members.insert(id).inserted else { continue }
                next.append(id)
                if next.count == configuration.limit { break }
            }
        }
        guard next != ids else { return nil }
        let changed = selected.symmetricDifference(members)
        ids = next
        selected = members
        return changed
    }
}
