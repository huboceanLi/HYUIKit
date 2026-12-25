@_spi(Engine) import HYUIScrollCore
import HYAsyncDisplayKit
import UIKit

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
