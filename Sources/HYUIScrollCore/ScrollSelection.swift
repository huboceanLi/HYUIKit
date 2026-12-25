import UIKit

/// 列表和网格的选择策略。列表只持有业务 ID，使用当前快照的模型判断可选性。
public struct HYScrollSelection<Model> {
    /// 一次最多选中一个，选择新行时替换旧行。
    public static var single: Self { Self(limit: 1, replacesPrevious: true) }
    /// 多选，不限制数量。
    public static var multiple: Self { Self(limit: .max, replacesPrevious: false) }
    /// 限制多选数量，达到上限后仍可取消。小于 1 时不允许新增选择。
    public static func multiple(maximumCount: Int) -> Self {
        Self(limit: max(0, maximumCount), replacesPrevious: false)
    }

    @_spi(Engine) public let limit: Int
    @_spi(Engine) public let replacesPrevious: Bool

    /// 设为 true 时，普通模式保留内容原有操作，进入编辑状态才展示选择控件。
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

/// 选择集合保留操作顺序；索引只用于高频成员查询。重新绑定行时无需扫描所有已选项。
@_spi(Engine) public final class ScrollSelectionState<Model: Identifiable> {
    public init() {}
    public var configuration: HYScrollSelection<Model>?
    public var direction: UIUserInterfaceLayoutDirection = .leftToRight
    public var editing = false
    public var toggle: ((Model.ID) -> Void)?
    public var onChange: (([Model.ID]) -> Void)?
    public private(set) var ids: [Model.ID] = []
    public private(set) var selected = Set<Model.ID>()

    public var active: HYScrollSelection<Model>? {
        guard let configuration, editing || !configuration.onlyWhileEditing else { return nil }
        return configuration
    }

    public func replace(_ values: [Model.ID], indices: [Model.ID: Int]) -> Set<Model.ID>? {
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

    /// 手动和控件激活都走同一条禁选、锁定和数量校验路径。
    public func toggling(_ id: Model.ID, in items: [Model], indices: [Model.ID: Int]) -> [Model.ID]?
    {
        guard let selection = active, let index = indices[id],
            selection.canSelect(items[index])
        else { return nil }
        if selected.contains(id) {
            return ids.filter { $0 != id }
        } else if selection.replacesPrevious {
            if let previous = ids.first, let old = indices[previous],
                !selection.canSelect(items[old])
            {
                return nil
            }
            return [id]
        } else {
            guard ids.count < selection.limit else { return nil }
            return ids + [id]
        }
    }
}
