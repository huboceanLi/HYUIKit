import HYAsyncDisplayKit
import UIKit

/// 以视口哪一端的行作为阅读位置。
public enum HYListAnchorEdge {
    /// 保留首个可见行的上边缘。
    case top
    /// 保留最后一个可见行的下边缘。
    case bottom
}

/// 以稳定 ID 保存阅读位置。可在重新创建列表后交给 restoreAnchor。
public struct HYListAnchor<ID: Hashable>: Equatable {
    /// 业务行的稳定标识。
    public let id: ID
    /// 定位时使用的视口边缘。
    public let edge: HYListAnchorEdge
    /// 行边缘相对视口同一边缘的位移，单位为点，向下为正。
    public let offset: CGFloat

    /// 创建一个锚点。默认将指定行对齐视口顶部，非有限位移视为零。
    public init(id: ID, edge: HYListAnchorEdge = .top, offset: CGFloat = 0) {
        self.id = id
        self.edge = edge
        self.offset = offset.isFinite ? offset : 0
    }
}

/// 预取已提交的数据所需的资源，例如缩略图。不会主动请求下一页。
public struct HYListPrefetch<Model> {
    let rows: Int
    let start: @MainActor ([Model]) -> Void
    let cancel: @MainActor ([Model]) -> Void

    /// 在视口前后各预取 rows 行，默认 6 行，非正数关闭。回调只包含发生变化的模型。
    /// 行变为可见、移出预取范围、内容改变或列表离窗时取消旧预取。可见行应独立持有其资源请求。
    public init(
        rows: Int = 6, start: @escaping @MainActor ([Model]) -> Void,
        cancel: @escaping @MainActor ([Model]) -> Void
    ) {
        self.rows = max(0, rows)
        self.start = start
        self.cancel = cancel
    }
}

/// 列表的滚动事件。原生偏移可能因虚拟化而重置，保存阅读位置请使用锚点。
public enum HYListScrollEvent {
    /// 用户开始拖动。
    case willBeginDragging
    /// 原生滚动位置变化。deltaY 是引擎重设坐标之前的实际纵向位移，向上浏览旧位置时为负。
    case didScroll(contentOffset: CGPoint, deltaY: CGFloat)
    /// 即将松手。包含原生速度及考虑上下拉留位后的目标位置。
    case willEndDragging(velocity: CGPoint, targetContentOffset: CGPoint)
    /// 用户已松手。
    case didEndDragging(willDecelerate: Bool)
    /// 即将开始惯性滚动。
    case willBeginDecelerating
    /// 惯性滚动结束。
    case didEndDecelerating
    /// 原生或列表定位动画结束。
    case didEndScrollingAnimation
}

/// 只保留当前视口和两侧预取窗口。节点可能在新快照提交后才更新，始终读取引擎正在显示的模型。
@MainActor
final class ListViewport<Model: Identifiable & Equatable, Content: UIView> {
    typealias Row = (model: Model, view: Content)
    private var visible: [Model.ID: Row] = [:]
    private var prefetched: [Model.ID: Model] = [:]
    private var lastRange: ClosedRange<Int>?
    private var updating = false
    private var needsUpdate = false
    private var revision = 0

    var willDisplay: ((Content, Model) -> Void)?
    var didEndDisplaying: ((Content, Model) -> Void)?
    var prefetch: HYListPrefetch<Model>? {
        didSet {
            revision &+= 1
            let old = Array(prefetched.values)
            prefetched.removeAll(keepingCapacity: true)
            lastRange = nil
            if !old.isEmpty { oldValue?.cancel(old) }
        }
    }

    var enabled: Bool {
        willDisplay != nil || didEndDisplaying != nil || prefetch != nil
    }

    func clear() {
        revision &+= 1
        needsUpdate = false
        let previous = visible
        let old = prefetched
        visible = [:]
        prefetched = [:]
        lastRange = nil
        let end = didEndDisplaying
        let cancel = prefetch?.cancel
        for row in previous.values { end?(row.view, row.model) }
        if !old.isEmpty { cancel?(Array(old.values)) }
    }

    func update(_ list: HYListViewNode, force: Bool) {
        guard enabled else { return }
        guard !updating else {
            needsUpdate = true
            return
        }
        updating = true
        defer {
            updating = false
            if needsUpdate {
                needsUpdate = false
                update(list, force: true)
            }
        }

        let revision = self.revision
        let height = list.visibleSize.height
        var first = Int.max
        var last = -1
        var top: CGFloat = 0
        list.forEachItemHeaderNode { node in
            if node.frame.minY <= 0 { top = max(top, node.frame.maxY) }
        }
        list.forEachItemNode { node in
            guard let node = node as? HYListViewItemNode, let index = node.index,
                node.apparentFrame.maxY > top, node.apparentFrame.minY < height
            else { return }
            first = min(first, index)
            last = max(last, index)
        }
        let range = first <= last ? first...last : nil
        // 原生滚动每帧到达，只有行边界改变或事务换绑时才构造差集。
        guard force || range != lastRange else { return }
        lastRange = range
        let items = list.viewportItems
        if willDisplay != nil || didEndDisplaying != nil {
            var next: [Model.ID: Row] = [:]
            list.forEachItemNode { node in
                guard let node = node as? HostedNode<Content>, let index = node.index,
                    range?.contains(index) == true, items.indices.contains(index),
                    let item = items[index] as? HostedListItem<Model, Content>,
                    let view = node.content
                else { return }
                next[item.model.id] = (item.model, view)
            }
            // 吸顶组头的原行只是占位，真正的内容视图由组头节点持有。
            list.forEachItemHeaderNode { node in
                guard node.frame.maxY > 0, node.frame.minY < height,
                    let header = node.item as? HostedListHeader<Model, Content>,
                    let view = node.view as? Content
                else { return }
                next[header.model.id] = (header.model, view)
            }
            // 回调内可能同步隐藏列表或重新绑定分类。只结束已经开始的展示。
            for (id, row) in visible where next[id]?.view !== row.view {
                visible[id] = nil
                didEndDisplaying?(row.view, row.model)
                guard self.revision == revision else { return }
            }
            for (id, row) in next {
                let entering = visible[id] == nil
                visible[id] = row
                if entering { willDisplay?(row.view, row.model) }
                guard self.revision == revision else { return }
            }
        } else {
            visible.removeAll()
        }
        updatePrefetch(items, around: range)
    }

    private func updatePrefetch(_ items: [HYListViewItem], around range: ClosedRange<Int>?) {
        guard let prefetch, prefetch.rows > 0 else { return }
        var next: [Model.ID: Model] = [:]
        var added: [Model] = []
        if let range {
            let count = min(items.count, prefetch.rows)
            for distance in 1..<(count + 1) {
                for index in [range.lowerBound - distance, range.upperBound + distance] {
                    guard items.indices.contains(index),
                        let item = items[index] as? HostedListItem<Model, Content>,
                        !item.isHeader
                    else { continue }
                    let model = item.model
                    next[model.id] = model
                    if prefetched[model.id] != model { added.append(model) }
                }
            }
        }
        let removed = prefetched.values.filter { next[$0.id] != $0 }
        if !removed.isEmpty {
            let revision = self.revision
            for model in removed { prefetched[model.id] = nil }
            prefetch.cancel(removed)
            guard self.revision == revision else { return }
        }
        prefetched = next
        if !added.isEmpty { prefetch.start(added) }
    }
}
