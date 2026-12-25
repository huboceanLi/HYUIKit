@_spi(Engine) import HYUIScrollCore
import UIKit

/// 按稳定 ID 更新的纵向虚拟网格。宿主决定外框，内部只布局当前视口。
/// 请使用值模型，并将影响显示和注册类型的字段纳入等值比较。
public final class HYGridView<Model: Identifiable & Equatable, Content: UIView>: UIView {
    typealias Tile = GridTile<Model, Content>
    let engine: GridNode<Model, Content>
    let scrolling = GridScrolling()
    private let choices = ScrollSelectionState<Model>()
    private let registration: (Model) -> GridRegistration<Model, Content>
    private var sections: [HYGridSection<Model>] = []
    private var geometry: GridGeometry?
    private var indices: [Model.ID: Int] = [:]
    private var visible: Range<Int> = 0..<0
    private var pendingAnchor: HYGridAnchor<Model.ID>?
    private var lastSize = CGSize.zero
    private var layoutDirty = true
    private var suspended = false
    private var rendering = false
    private var needsRender = false
    private var updatedIDs = Set<Model.ID>()
    private var refreshAll = false
    private var animatedUpdate = false
    private var pendingSnapshot: (() -> Void)?
    private var prefetchRevision = 0
    private var prefetched: [Model.ID: Model] = [:]
    private var headers: [Int: UIView] = [:]
    private var footers: [Int: UIView] = [:]

    /// 最近接受的数据，分组时按展示顺序展开。
    public private(set) var items: [Model] = []
    /// 默认三列正方形。改变规则会保留顶部附近的阅读位置。
    public var layout: HYGridLayout { didSet { if layout != oldValue { invalidateGeometry() } } }
    /// 列间距，单位为点，默认零。
    public var itemSpacing: CGFloat = 0 {
        didSet { if itemSpacing != oldValue { invalidateGeometry() } }
    }
    /// 行间距，也是相邻组间距，单位为点。
    public var lineSpacing: CGFloat = 0 {
        didSet { if lineSpacing != oldValue { invalidateGeometry() } }
    }
    /// 内容内边距，相对当前阅读方向。宿主负责外部安全区。
    public var contentInsets = NSDirectionalEdgeInsets.zero {
        didSet { if contentInsets != oldValue { invalidateGeometry() } }
    }
    /// 默认不吸顶。开启后组头在下一组到达前停留在顶部。
    public var pinsSectionHeaders = false {
        didSet { if pinsSectionHeaders != oldValue { invalidateGeometry() } }
    }

    /// 当前可见内容的标识，按数据源顺序排列。
    public var visibleIDs: [Model.ID] { visible.map { items[$0].id } }
    /// 当前原生滚动位置，单位为点。
    public var contentOffset: CGPoint { engine.scroll.contentOffset }
    /// 设置纵向位置，自动限制在可滚动范围。需要跨布局恢复时使用锚点。
    public func setContentOffset(y: CGFloat, animated: Bool = false) {
        guard y.isFinite else { return }
        layoutIfNeeded()
        scrolling.refresh?.beginNewScroll()
        setOffset(y, animated: animated)
    }

    /// 首次进入视口时调用，适合启动播放或图片请求。
    public var onWillDisplay: ((Content, Model) -> Void)?
    /// 结束展示时调用，先于复用清理。
    public var onDidEndDisplaying: ((Content, Model) -> Void)?
    /// 前后各预取指定行数的资源。可见内容的请求应独立持有。
    public var prefetch: HYGridPrefetch<Model>? {
        didSet {
            prefetchRevision &+= 1
            let previous = prefetched
            prefetched.removeAll()
            if !previous.isEmpty { oldValue?.cancel(Array(previous.values)) }
            render(force: true)
        }
    }
    /// 原生滚动事件。无需替换内部代理。
    public var onScroll: ((HYGridScrollEvent) -> Void)? {
        get { scrolling.event }
        set { scrolling.event = newValue }
    }

    /// 创建一种内容的网格。每个网格最多保留 reuseLimit 个闲置节点，限制在 0...256。
    public convenience init(
        columns: Int = 3, reuseLimit: Int = 64, makeView: @escaping () -> Content,
        prepareForReuse: @escaping (Content) -> Void = { _ in },
        configure: @escaping (Content, Model) -> Void
    ) {
        let kind = GridRegistration(make: makeView, clean: prepareForReuse, bind: configure)
        self.init(columns: columns, limit: reuseLimit, registration: { _ in kind })
    }

    /// 异构网格通过 item 选择已经创建的注册。复用上限由所有注册共享。
    public convenience init(
        columns: Int = 3, reuseLimit: Int = 64, item: @escaping (Model) -> HYGridItem<Model>
    ) where Content == UIView {
        self.init(columns: columns, limit: reuseLimit, registration: { item($0).registration })
    }

    private init(
        columns: Int, limit: Int,
        registration: @escaping (Model) -> GridRegistration<Model, Content>
    ) {
        self.registration = registration
        layout = .columns(columns)
        engine = GridNode(limit: limit)
        super.init(frame: .zero)
        addSubview(engine.root.view)
        engine.scroll.delegate = scrolling
        scrolling.didMove = { [weak self] in self?.render() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// 替换数据。重复 ID 会拒绝整个快照，旧内容不变。
    /// 在请求外提交不同模型将使当前加载失效，请在 request.finish 的闭包内提交结果。
    @discardableResult
    public func apply(_ models: [Model], animated: Bool = false) -> Bool {
        apply(sections: [.init(items: models)], animated: animated)
    }

    /// 更新并尽量保留指定边缘的业务 ID 和像素位移。
    @discardableResult
    public func apply(_ models: [Model], preserving edge: HYGridAnchorEdge, animated: Bool = false)
        -> Bool
    {
        apply(sections: [.init(items: models)], preserving: edge, animated: animated)
    }

    /// 一次提交所有分组。展示回调中连续提交时，在本轮结束后应用最后一份有效快照。
    @discardableResult
    public func apply(
        sections: [HYGridSection<Model>], preserving edge: HYGridAnchorEdge? = nil,
        animated: Bool = false
    ) -> Bool {
        let sections = sections.filter {
            !$0.items.isEmpty || ($0.header?.height ?? 0) > 0 || ($0.footer?.height ?? 0) > 0
        }
        let models = sections.count == 1 ? sections[0].items : sections.flatMap(\.items)
        var positions: [Model.ID: Int] = [:]
        positions.reserveCapacity(models.count)
        for (index, model) in models.enumerated() {
            guard positions.updateValue(index, forKey: model.id) == nil else { return false }
        }
        if let refresh = scrolling.refresh, !refresh.isCommitting {
            refresh.stopGesture()
            if refresh.current != nil && models != items { refresh.cancel() }
        }
        pendingSnapshot = { [weak self] in
            guard let self else { return }
            if let edge {
                let survivors = visible.lazy.filter { positions[self.items[$0].id] != nil }
                pendingAnchor = anchor(
                    at: edge, index: edge == .top ? survivors.first : survivors.last)
            }
            if let pendingAnchor, positions[pendingAnchor.id] == nil { self.pendingAnchor = nil }
            self.sections = sections
            items = models
            indices = positions
            visible = 0..<0
            removeSupplementaries()
            layoutDirty = true
            animatedUpdate = animated && !UIAccessibility.isReduceMotionEnabled
            setSelectedIDs(choices.ids)
        }
        render(force: true)
        return true
    }

    /// 验证异步结果仍属于该视图和模型。模型等值比较应包含图片地址或资源版本。
    public func isDisplaying(_ model: Model, in view: Content) -> Bool {
        guard let tile = engine.displayed[model.id] else { return false }
        return tile.content === view && tile.model == model
    }

    /// 局部更新当前展示中的指定 ID，离屏项下次进入时读取最新配置。
    public func reconfigure(ids: [Model.ID]) {
        updatedIDs.formUnion(ids.filter { indices[$0] != nil })
        render(force: true)
    }

    /// 主题或外部配置变化后重新配置当前内容和分组视图。
    public func invalidatePresentation() {
        refreshAll = true
        render(force: true)
    }

    // MARK: - 布局和可见节点

    private func invalidateGeometry() {
        layoutDirty = true
        setNeedsLayout()
    }

    /// 在容器变宽、变窄或阅读方向改变时重新计算列宽。
    public override func layoutSubviews() {
        super.layoutSubviews()
        if lastSize != bounds.size
            || geometry?.rtl != (effectiveUserInterfaceLayoutDirection == .rightToLeft)
            || geometry?.scale != traitCollection.displayScale || engine.scroll.frame != bounds
        {
            layoutDirty = true
        }
        render()
    }

    /// 暂时隐藏时停止展示和预取，保留当前阅读位置及选择。
    public override var isHidden: Bool {
        didSet { if oldValue != isHidden { render(force: true) } }
    }

    /// 离窗时取消预取和加载，回到窗口后恢复节点。
    public override func didMoveToWindow() {
        super.didMoveToWindow()
        suspended = window == nil
        if suspended { cancelLoading() }
        render(force: true)
    }

    private func rebuildLayout() {
        let anchor = pendingAnchor ?? (contentOffset.y > 0 ? captureAnchor() : nil)
        layoutDirty = false
        lastSize = bounds.size
        scrolling.updating = true
        defer { scrolling.updating = false }
        engine.root.frame = bounds
        let next = GridGeometry(
            width: bounds.width, scale: traitCollection.displayScale,
            rtl: effectiveUserInterfaceLayoutDirection == .rightToLeft, layout: layout,
            insets: contentInsets, itemSpacing: itemSpacing, lineSpacing: lineSpacing,
            sections: sections, pinned: pinsSectionHeaders)
        geometry = next
        let scroll = engine.scroll
        scroll.contentSize = CGSize(width: bounds.width, height: next.contentHeight)
        if !bounds.isEmpty, next.available > 0 {
            pendingAnchor = nil
            let y = anchor.flatMap(targetOffset) ?? scroll.contentOffset.y
            if !scroll.isDragging { setOffset(y, animated: false) }
        } else {
            pendingAnchor = anchor
        }
        scrolling.refresh?.layout(topInset: 0)
        scrolling.refresh?.restoreLoadingPosition()
    }

    // 业务回调可能同步提交新快照。先完成当前展示周期，避免重入时清理同一节点两次。
    private func render(force: Bool = false) {
        guard !rendering else {
            needsRender = true
            return
        }
        rendering = true
        var force = force
        repeat {
            needsRender = false
            let commit = pendingSnapshot
            pendingSnapshot = nil
            commit?()
            let changed = layoutDirty
            if changed { rebuildLayout() }
            updateViewport(force: force || changed)
            force = true
        } while needsRender
        rendering = false
    }

    private func updateViewport(force: Bool) {
        guard let geometry else { return }
        let rect = suspended || isHidden ? .zero : engine.scroll.bounds
        let groups = geometry.visibleGroups(in: rect)
        let range = geometry.visibleItems(in: rect, groups: groups)
        if refreshAll { removeSupplementaries() }
        updateSupplementaries(geometry, groups: groups, rect: rect)
        updateEmptyView()
        guard force || range != visible else { return }
        let previous = visible
        visible = range
        let dirty = updatedIDs
        updatedIDs.removeAll(keepingCapacity: true)
        let all = refreshAll
        refreshAll = false
        let animated = animatedUpdate
        animatedUpdate = false
        if force {
            for id in engine.displayed.keys {
                if let index = indices[id], range.contains(index) { continue }
                retire(id)
            }
        } else {
            for index in previous where !range.contains(index) { retire(items[index].id) }
        }
        for number in groups {
            let group = geometry.groups[number]
            for index in group.range.clamped(to: range) where force || !previous.contains(index) {
                let model = items[index]
                let frame = geometry.frame(at: index, in: group)
                display(
                    model, frame: frame, rebind: all || dirty.contains(model.id), animated: animated
                )
            }
        }
        engine.trimIdleNodes()
        if !headers.isEmpty {
            for header in headers.values { engine.scroll.bringSubviewToFront(header) }
        }
        updatePrefetch(range, columns: geometry.columns)
    }

    private func retire(_ id: Model.ID) {
        guard let tile = engine.displayed.removeValue(forKey: id), let model = tile.model else {
            return
        }
        onDidEndDisplaying?(tile.content, model)
        engine.retire(tile)
    }

    private func display(_ model: Model, frame: CGRect, rebind: Bool, animated: Bool) {
        let id = model.id
        var tile = engine.displayed[id]
        let changed = tile?.model != model || rebind
        if changed {
            let kind = registration(model)
            if let old = tile, old.registration !== kind {
                retire(id)
                tile = nil
            }
            if tile == nil {
                tile = engine.obtain(kind)
                engine.displayed[id] = tile
            }
        }
        guard let tile else { return }
        let entering = tile.model == nil
        tile.model = model
        if entering {
            tile.node.frame = frame
            if animated { tile.control.alpha = 0 }
        }
        let position = {
            tile.node.frame = frame
            tile.control.alpha = 1
        }
        if animated && (entering || tile.node.frame != frame) {
            UIView.animate(
                withDuration: 0.22, delay: 0,
                options: [.beginFromCurrentState, .allowUserInteraction],
                animations: position)
        } else if tile.node.frame != frame {
            position()
        }
        if changed {
            tile.registration.bind(tile.content, model)
        }
        if changed
            || tile.control.effectiveUserInterfaceLayoutDirection
                != effectiveUserInterfaceLayoutDirection
        {
            updateInteraction(tile, model: model)
        }
        if entering { onWillDisplay?(tile.content, model) }
    }

    // MARK: - 预取与分组

    private func updatePrefetch(_ range: Range<Int>, columns: Int) {
        guard let prefetch else { return }
        var next: [Model.ID: Model] = [:]
        var start: [Model] = []
        if !range.isEmpty && prefetch.rows > 0 {
            let count = min(prefetch.rows, items.count / columns + 1) * columns
            let before = max(0, range.lowerBound - count)..<range.lowerBound
            let after = range.upperBound..<min(items.count, range.upperBound + count)
            for segment in [before, after] {
                for index in segment {
                    let model = items[index]
                    next[model.id] = model
                    if prefetched[model.id] != model { start.append(model) }
                }
            }
        }
        let cancel = prefetched.values.filter { next[$0.id] != $0 }
        let revision = prefetchRevision
        // 取消回调可能同步替换预取策略。只取消真正已启动的资源。
        for model in cancel { prefetched.removeValue(forKey: model.id) }
        if !cancel.isEmpty { prefetch.cancel(cancel) }
        guard revision == prefetchRevision else { return }
        prefetched = next
        if !start.isEmpty { prefetch.start(start) }
    }

    private func removeSupplementaries() {
        for view in headers.values { view.removeFromSuperview() }
        for view in footers.values { view.removeFromSuperview() }
        headers.removeAll()
        footers.removeAll()
    }

    private func updateSupplementaries(_ layout: GridGeometry, groups: Range<Int>, rect: CGRect) {
        for index in headers.keys where !groups.contains(index) {
            headers.removeValue(forKey: index)?.removeFromSuperview()
        }
        for index in footers.keys where !groups.contains(index) {
            footers.removeValue(forKey: index)?.removeFromSuperview()
        }
        for index in groups {
            let group = layout.groups[index]
            let section = sections[index]
            func place(_ descriptor: HYGridSupplementary, y: CGFloat, views: inout [Int: UIView]) {
                let frame = CGRect(
                    x: layout.left, y: y, width: layout.available, height: descriptor.height)
                guard frame.intersects(rect) else {
                    views.removeValue(forKey: index)?.removeFromSuperview()
                    return
                }
                let view = views[index] ?? descriptor.makeView()
                if views[index] == nil {
                    views[index] = view
                    engine.scroll.addSubview(view)
                }
                if view.frame != frame { view.frame = frame }
            }
            if let header = section.header {
                let y = min(group.bottom - header.height, max(rect.minY, group.top))
                place(header, y: layout.pinned ? y : group.top, views: &headers)
            }
            if let footer = section.footer { place(footer, y: group.end, views: &footers) }
        }
    }

    // MARK: - 阅读位置

    /// 记录可见边缘的标识及相对位置。吸顶组头占用的高度不计入顶部位移。
    public func captureAnchor(at edge: HYGridAnchorEdge = .top) -> HYGridAnchor<Model.ID>? {
        anchor(at: edge, index: edge == .top ? visible.first : visible.last)
    }

    private func anchor(at edge: HYGridAnchorEdge, index: Int?) -> HYGridAnchor<Model.ID>? {
        guard let geometry, let index else { return nil }
        let group = geometry.group(at: index)
        let frame = geometry.frame(at: index, in: group)
        let top = geometry.pinned ? group.start - group.top : 0
        let offset =
            edge == .top
            ? frame.minY - engine.scroll.bounds.minY - top : frame.maxY - engine.scroll.bounds.maxY
        return .init(id: items[index].id, edge: edge, offset: offset)
    }

    private func targetOffset(_ anchor: HYGridAnchor<Model.ID>) -> CGFloat? {
        guard let geometry, let index = indices[anchor.id] else { return nil }
        let group = geometry.group(at: index)
        let frame = geometry.frame(at: index, in: group)
        let header = geometry.pinned ? group.start - group.top : 0
        return (anchor.edge == .top ? frame.minY - header : frame.maxY - bounds.height)
            - anchor.offset
    }

    private func setOffset(_ value: CGFloat, animated: Bool) {
        let scroll = engine.scroll
        let limit = max(
            0, scroll.contentSize.height - scroll.bounds.height + scroll.contentInset.bottom)
        let y = min(limit, max(-scroll.contentInset.top, value))
        if y != scroll.contentOffset.y {
            scroll.setContentOffset(
                CGPoint(x: 0, y: y), animated: animated && !UIAccessibility.isReduceMotionEnabled)
        }
    }

    /// 恢复位置，目标不存在返回 false。尚未获得外框时延迟至布局后执行。
    @discardableResult
    public func restoreAnchor(_ anchor: HYGridAnchor<Model.ID>, animated: Bool = false) -> Bool {
        guard indices[anchor.id] != nil else { return false }
        if layoutDirty || rendering || bounds.isEmpty {
            pendingAnchor = anchor
            invalidateGeometry()
            return true
        }
        guard let y = targetOffset(anchor) else { return false }
        scrolling.refresh?.beginNewScroll()
        setOffset(y, animated: animated)
        return true
    }

    /// 滚动到指定 ID。首尾不足一屏时停靠在最近可达位置。
    public func scrollToItem(id: Model.ID, animated: Bool = true) {
        restoreAnchor(.init(id: id), animated: animated)
    }

    // MARK: - 点击和选择

    /// 点击或键盘激活。开启选择时由选择策略接管。
    public var onTap: ((Model) -> Void)? { didSet { refreshInteraction() } }
    /// 默认不启用选择。单选、多选和编辑模式与列表使用相同规则。
    public var selection: HYGridSelection<Model>? {
        get { choices.configuration }
        set {
            choices.configuration = newValue
            setSelectedIDs(choices.ids)
            refreshInteraction()
        }
    }
    /// 编辑时整格响应选择，覆盖内部控件的点击。
    public var isEditing: Bool {
        get { choices.editing }
        set {
            choices.editing = newValue
            refreshInteraction()
        }
    }
    /// 按选择顺序返回 ID。
    public var selectedIDs: [Model.ID] { choices.ids }
    /// 仅当有序选择结果改变时通知。
    public var onSelectionChange: (([Model.ID]) -> Void)?

    /// 回填已选项，过滤重复、缺失和超限的 ID，允许预选禁选项。
    public func setSelectedIDs(_ ids: [Model.ID]) {
        guard let changed = choices.replace(ids, indices: indices) else { return }
        for id in changed {
            if let tile = engine.displayed[id], let model = tile.model {
                updateInteraction(tile, model: model)
            }
        }
        onSelectionChange?(choices.ids)
    }

    /// 按用户操作规则切换选中状态，禁选或超限返回 false。
    @discardableResult
    public func toggleSelection(id: Model.ID) -> Bool {
        guard let next = choices.toggling(id, in: items, indices: indices) else { return false }
        setSelectedIDs(next)
        return true
    }

    private func refreshInteraction() {
        for tile in engine.displayed.values {
            if let model = tile.model { updateInteraction(tile, model: model) }
        }
    }

    private func updateInteraction(_ tile: Tile, model: Model) {
        let control = tile.control
        let id = model.id
        let policy = choices.active
        control.semanticContentAttribute =
            geometry?.rtl == true ? .forceRightToLeft : .forceLeftToRight
        guard policy != nil || onTap != nil else {
            control.clearAction()
            return
        }
        let button = control.actionButton()
        control.editing = isEditing && policy != nil
        button.isEnabled = policy?.canSelect(model) ?? true
        button.isSelected = policy != nil && choices.selected.contains(id)
        button.accessibilityLabel =
            policy?.accessibilityLabel?(model) ?? tile.content.accessibilityLabel
        control.accessibilityElements =
            control.editing || tile.content.isAccessibilityElement
            ? [button] : [button, tile.content]
        if let policy {
            let icon =
                policy.indicator?(model, button.isSelected)
                ?? UIImage(systemName: button.isSelected ? "checkmark.circle.fill" : "circle")
            control.showIndicator(icon)
        } else {
            control.showIndicator(nil)
        }
        control.activate = { [weak self] in
            guard let self, let index = indices[id] else { return }
            if choices.active == nil { onTap?(items[index]) } else { toggleSelection(id: id) }
        }
    }

    /// 没有数据时显示的自定义背景，默认不展示。
    public var emptyView: UIView? {
        didSet {
            oldValue?.removeFromSuperview()
            updateEmptyView()
        }
    }
    /// 空视图默认跟随上下拖动。关闭时固定在视口。
    public var emptyViewFollowsPull = true { didSet { updateEmptyView() } }

    private func updateEmptyView() {
        guard let emptyView else { return }
        guard items.isEmpty else {
            emptyView.removeFromSuperview()
            return
        }
        if emptyView.superview == nil { insertSubview(emptyView, belowSubview: engine.scroll) }
        emptyView.frame = bounds.offsetBy(dx: 0, dy: emptyViewFollowsPull ? -contentOffset.y : 0)
    }
}
