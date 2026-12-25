@_spi(Engine) import HYUIScrollCore
import HYAsyncDisplayKit
import HYSwiftSignalKit
import UIKit

/// 操作由当前行的模型决定，手势规则由同一列表内的行共享。
struct ListSwipeBinding<Model> {
    let coordinator: ListSwipeCoordinator
    let actions: (Model) -> HYListSwipeActions?
}

/// 持有一行的创建和绑定逻辑。只有进入加载范围后才会创建 UIView。
final class HostedListItem<Model: Identifiable & Equatable, Content: UIView>: HYListViewItem {
    let model: Model
    var isHeader: Bool { header?.model.id == model.id }
    private let header: HostedListHeader<Model, Content>?
    private let row: ListRowContent<Model, Content>
    private let pool: ListRowPool<Model, Content>?
    private let selection: ListSelectionState<Model>?
    private let swipe: ListSwipeBinding<Model>?
    var neighborDescriptor: HYAnyEquatable { .noNeighborInfluence }

    init(
        model: Model,
        header: HostedListHeader<Model, Content>?,
        row: ListRowContent<Model, Content>,
        pool: ListRowPool<Model, Content>? = nil,
        selection: ListSelectionState<Model>? = nil,
        swipe: ListSwipeBinding<Model>? = nil
    ) {
        self.model = model
        self.header = header
        self.row = row
        self.pool = pool
        self.selection = selection
        self.swipe = swipe
    }

    private func measure(width: CGFloat) -> CGSize {
        if let header, header.model.id == model.id {
            return CGSize(width: width, height: header.measuredHeight(for: width))
        }
        let inset = selection?.active == nil ? 0 : ListSelectionView.inset(for: width)
        let value = validRowHeight(row.height(model, width - inset))
        return CGSize(width: width, height: value)
    }

    func nodeConfiguredForParams(
        async: @escaping (@escaping () -> Void) -> Void,
        params: HYListViewItemLayoutParams,
        synchronousLoads: Bool,
        neighbors: HYListViewItemNeighbors,
        completion:
            @escaping (
                HYListViewItemNode,
                @escaping () -> (Signal<Void, NoError>?, (HYListViewItemApply) -> Void)
            ) -> Void
    ) {
        let size = measure(width: params.width)
        let node = HostedNode<Content>(layerBacked: false)
        // 使用原生容器，让 VoiceOver 直接遍历行内控件，保留它们的激活操作。
        node.setViewBlock { UIView() }
        node.clipsToBounds = true
        node.contentSize = size
        completion(
            node,
            {
                (nil, { _ in self.bind(node, size: size) })
            })
    }

    func updateNode(
        async: @escaping (@escaping () -> Void) -> Void,
        node: @escaping () -> HYListViewItemNode,
        params: HYListViewItemLayoutParams,
        neighbors: HYListViewItemNeighbors,
        animation: HYListViewItemUpdateAnimation,
        completion:
            @escaping (HYListViewItemNodeLayout, @escaping (HYListViewItemApply) -> Void) -> Void
    ) {
        let size = measure(width: params.width)
        completion(HYListViewItemNodeLayout(contentSize: size, insets: .zero)) { _ in
            guard let current = node() as? HostedNode<Content> else { return }
            self.bind(current, size: size)
        }
    }

    // 节点更新按需执行。把 UIKit 的工作留在主线程的 apply 阶段。
    private func bind(_ node: HostedNode<Content>, size: CGSize) {
        node.swipeRow?.unbind()
        node.groupHeaders = header.map { [$0] }
        if let header {
            header.measuredHeight(for: size.width)
            // 原行只保留高度。唯一的组头视图由引擎定位，避免重复响应点击或读屏。
            if header.model.id == model.id {
                node.releaseContent()
                return
            }
        }
        if node.registration !== row { node.releaseContent() }
        let content = node.content ?? pool?.dequeue(row) ?? row.makeView()
        node.content = content
        node.registration = row
        if let pool {
            node.retire = { [row] view, swipe in
                pool.retire(view, registration: row, swipe: swipe)
            }
        }

        let choice = selection?.active
        if (node.choice != nil) != (choice != nil) {
            node.removeSwipeRow()
            node.choice?.removeFromSuperview()
            node.choice = choice == nil ? nil : ListSelectionView(content: content)
        }
        let body = (node.choice as UIView?) ?? content
        let actions = swipe?.actions(model)
        if let swipe, let actions, !actions.isEmpty {
            let container =
                node.swipeRow ?? ListSwipeRow(content: body, coordinator: swipe.coordinator)
            if node.swipeRow == nil {
                node.swipeRow = container
                node.view.addSubview(container)
            }
            container.frame = CGRect(origin: .zero, size: size)
        } else {
            node.removeSwipeRow()
            if body.superview !== node.view { node.view.addSubview(body) }
        }
        body.frame = CGRect(origin: .zero, size: size)
        if let wrapper = node.choice, let selection {
            wrapper.applyDirection(selection.direction)
            content.frame = wrapper.contentFrame(in: size)
        }
        row.configure(content, model)
        if let choice, let selection {
            let id = model.id
            node.choice?.update(
                model: model, selection: choice, selected: selection.selected.contains(id),
                editing: selection.editing
            ) { [weak selection] in
                selection?.toggle?(id)
            }
        }
        if let actions { node.swipeRow?.bind(actions) }
    }
}

final class HostedNode<Content: UIView>: HYListViewItemNode {
    var content: Content?
    var registration: AnyObject?
    var choice: ListSelectionView?
    var retire: ((Content, ListSwipeRow?) -> Void)?
    var swipeRow: ListSwipeRow?
    var groupHeaders: [HYListViewItemHeader]?

    deinit {
        if let content { retire?(content, swipeRow) }
    }

    func releaseContent() {
        if let content {
            content.removeFromSuperview()
            retire?(content, nil)
        }
        removeSwipeRow()
        choice?.removeFromSuperview()
        choice = nil
        registration = nil
        retire = nil
        content = nil
    }

    override var visibility: HYListViewItemNodeVisibility {
        didSet {
            if case .none = visibility { swipeRow?.close(animated: false) }
        }
    }

    func removeSwipeRow() {
        swipeRow?.removeFromSuperview()
        swipeRow = nil
    }

    override func headers() -> [HYListViewItemHeader]? { groupHeaders }
}

private func validRowHeight(_ value: CGFloat) -> CGFloat {
    value.isFinite && value > 0 ? value : 52
}

/// 同组的行共享一份描述。组头原行滑出预加载范围后，剩余行仍能提供组头内容和高度。
final class HostedListHeader<Model: Identifiable & Equatable, Content: UIView>:
    HYListViewItemHeader, Equatable
{
    let model: Model
    let id: HYListViewItemNode.HeaderId
    let stackingId: HYListViewItemNode.HeaderId? = nil
    let stickDirection: HYListViewItemHeaderStickDirection = .top
    let stickOverInsets = true
    private(set) var height: CGFloat = 52
    private var measuredWidth: CGFloat?
    private let row: ListRowContent<Model, Content>

    init(model: Model, row: ListRowContent<Model, Content>) {
        self.model = model
        self.row = row
        // 同一标识更换组头类型后不能再使用旧节点。
        id = HYListViewItemNode.HeaderId(space: ObjectIdentifier(row), id: model.id)
    }

    static func == (lhs: HostedListHeader, rhs: HostedListHeader) -> Bool {
        lhs.id == rhs.id && lhs.model == rhs.model
    }

    @discardableResult
    func measuredHeight(for width: CGFloat) -> CGFloat {
        guard measuredWidth != width else { return height }
        measuredWidth = width
        height = validRowHeight(row.height(model, width))
        return height
    }

    func combinesWith(other: HYListViewItemHeader) -> Bool {
        id == other.id
    }

    func node(synchronousLoad: Bool) -> HYListViewItemHeaderNode {
        let node = HYListViewItemHeaderNode()
        node.setViewBlock { [row] in row.makeView() }
        return node
    }

    func updateNode(
        _ node: HYListViewItemHeaderNode, previous: HYListViewItemHeader?,
        next: HYListViewItemHeader?
    ) {
        guard let content = node.view as? Content else { return }
        row.configure(content, model)
    }
}
