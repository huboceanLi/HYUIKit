import UIKit

/// 带分段标题的横向分页列表。主线程使用，各分类共享同一种行视图和绑定方式。
///
/// 稳定的分类 ID 用于保留选择和阅读位置。仅为进入视口的分类请求数据，
/// 最多保留三个列表实例。业务数据应由宿主持有，不能绑定到某一个列表实例。
public final class HYListSegmentedView<
    Segment: Identifiable & Equatable, Row: Identifiable & Equatable, Content: UIView
>: UIView {
    private typealias List = HYListView<Row, Content>
    private let title: (Segment) -> String
    private let items: (Segment) -> [Row]
    private let makeList: () -> List
    private var header: ListCollapsingHeader?
    private weak var verticalDriver: List?
    /// 控制分段标题的测量，每一页的列表仍可单独设置索引行高。
    public var adjustsLineHeightForContent: Bool {
        get { bar.adjustsLineHeightForContent }
        set {
            guard newValue != bar.adjustsLineHeightForContent else { return }
            bar.adjustsLineHeightForContent = newValue
            needsRealignment = true
            setNeedsLayout()
        }
    }
    private let bar = ListSegmentBar(frame: .zero)
    private let pager = ListSegmentPager(frame: .zero)
    private var segments: [Segment] = []
    private var indices: [Segment.ID: Int] = [:]
    private var pages: [Segment.ID: List] = [:]
    private var recent: [Segment.ID] = []
    private var positions: [Segment.ID: List.ReadingPosition] = [:]
    private var visible: ClosedRange<Int>?
    private var needsRealignment = true
    private var isAligning = false
    private var rightToLeft = false

    /// 所有分类共享的顶部视图。默认随纵向滚动完全收起，设为 nil 移除。
    public var headerView: UIView? {
        get { header?.content }
        set { setHeader(newValue) }
    }

    /// 顶部折叠进度变化时通知。0 为展开，1 为分段栏吸顶。
    public var onHeaderProgressChange: ((CGFloat) -> Void)? {
        didSet { header?.onProgress = onHeaderProgressChange }
    }

    /// 设置共享页头。省略高度时按内容测量，pinnedHeight 指收起后保留在分段栏上方的底部高度。
    /// 高度单位为点，保留高度等于总高度时页头固定。每个分页只提供行内容。
    public func setHeader(_ view: UIView?, height: CGFloat? = nil, pinnedHeight: CGFloat = 0) {
        guard view != nil || header != nil else { return }
        if header == nil {
            let header = ListCollapsingHeader()
            self.header = header
            header.onProgress = onHeaderProgressChange
            addSubview(header)
        }
        header?.configure(view, height: height, pinnedHeight: pinnedHeight)
        needsRealignment = true
        setNeedsLayout()
    }

    /// 页头内容变化后重新测量自动高度。窗口尺寸和动态字号变化时自动处理。
    public func invalidateHeaderLayout() {
        header?.invalidate()
        needsRealignment = true
        setNeedsLayout()
    }

    /// 当前选中的分类。没有分类时为 nil，交互翻页在停稳后更新。
    public private(set) var selectedID: Segment.ID?

    /// 当前列表，首次有效布局前为 nil。列表实例会跨分类复用，请勿长期持有。
    public var selectedList: HYListView<Row, Content>? {
        selectedID.flatMap { pages[$0] }
    }

    /// 选中标记，默认使用下划线。改变标记不重建列表。
    public var indicator: HYListSegmentIndicator {
        get { bar.indicator }
        set { bar.indicator = newValue }
    }

    /// 是否允许手势翻页。关闭后仍可点击标题或调用 select 切换。
    public var isPagingEnabled: Bool {
        get { pager.isScrollEnabled }
        set {
            guard pager.isScrollEnabled != newValue else { return }
            pager.isScrollEnabled = newValue
            alignToSelection()
        }
    }

    /// 首次创建或跨分类复用列表时绑定当前分类的加载操作、骨架和空页面。在首次布局前设置。
    /// 每次绑定前清空旧上下拉配置、恢复 makeList 的骨架样式和空页面。相同分类重新显示时保留配置和请求。
    public var onPageBind: ((Segment, HYListView<Row, Content>) -> Void)?

    /// 点击、翻页或代码切换到不同分类时回调一次。提交快照不触发回调。
    public var onSelectionChange: ((Segment.ID) -> Void)?

    /// 再次点击当前标题时调用，可用于回到列表顶部。
    public var onReselect: ((Segment.ID) -> Void)?

    /// 创建分段列表。三个闭包均由组件持有，引用宿主时注意避免循环引用。
    ///
    /// - Parameters:
    ///   - title: 分类的显示标题，可重复。空间足够时等宽显示，否则按内容横向滚动。
    ///   - items: 按分类提供已准备好的行快照。行 ID 在该分类内须唯一，重复时显示空列表。
    ///     避免在此闭包中同步加载资源。外部数据变化后调用 reload(id:)。
    ///   - makeList: 创建独立的列表实例。组头、侧滑、行高和绑定都沿用 HYListView 的配置。
    public init(
        title: @escaping (Segment) -> String,
        items: @escaping (Segment) -> [Row],
        makeList: @escaping () -> HYListView<Row, Content>
    ) {
        self.title = title
        self.items = items
        self.makeList = makeList
        super.init(frame: .zero)
        clipsToBounds = true
        bar.onTap = { [weak self] page in self?.tap(page) }
        pager.isPagingEnabled = true
        pager.showsHorizontalScrollIndicator = false
        pager.contentInsetAdjustmentBehavior = .never
        pager.scrollsToTop = false
        pager.bounces = false
        pager.onBegin = { [weak self] in self?.selectedList?.endPageInteraction() }
        pager.onScroll = { [weak self] in self?.renderPages() }
        pager.onFinish = { [weak self] in self?.finishPaging() }
        pager.delegate = pager
        addSubview(pager)
        addSubview(bar)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// 更新分类。默认保留选中 ID，选中项被删除时选中原位置的下一项或末项。
    /// 分类 ID 重复或显式指定的 ID 不存在时返回 false，保留原快照。
    @discardableResult
    public func apply(_ segments: [Segment], selectedID preferred: Segment.ID? = nil) -> Bool {
        var next: [Segment.ID: Int] = [:]
        for (index, segment) in segments.enumerated() {
            guard next.updateValue(index, forKey: segment.id) == nil else { return false }
        }
        if let preferred, next[preferred] == nil { return false }
        let oldIndex = selectedID.flatMap { indices[$0] } ?? 0
        let fallback = segments.isEmpty ? nil : segments[min(oldIndex, segments.count - 1)].id
        let retained: Segment.ID? = selectedID.flatMap { next[$0] == nil ? nil : $0 }
        let selection = preferred ?? retained ?? fallback
        guard self.segments != segments || selectedID != selection else { return true }
        if selectedID != selection { selectedList?.closeSwipeActions(animated: false) }

        // 仅更新已创建且数据变化的页面，重排不会重建列表。
        for (id, list) in pages {
            guard let index = next[id], let old = indices[id] else {
                list.cancelLoading()
                list.routeVerticalPan(to: nil)
                list.onPageOffsetChange = nil
                list.removeFromSuperview()
                pages[id] = nil
                continue
            }
            if self.segments[old] != segments[index] {
                update(list, for: segments[index])
            }
        }
        recent.removeAll { next[$0] == nil }
        positions = positions.filter { next[$0.key] != nil }
        self.segments = segments
        indices = next
        selectedID = selection
        needsRealignment = true
        setNeedsLayout()
        return true
    }

    /// 只刷新指定分类。尚未创建或已回收的页面会在下次显示时自动读取最新数据。
    public func reload(id: Segment.ID) {
        guard let list = pages[id], let index = indices[id] else { return }
        update(list, for: segments[index])
    }

    private func update(_ list: List, for segment: Segment) {
        if !list.apply(items(segment)) { list.apply([]) }
    }

    /// 按 ID 切换。相邻页支持平滑过渡，跨多页直接定位以避免加载途经的分类。
    /// 无效 ID 返回 false，已选中的页面不会重复通知。
    @discardableResult
    public func select(id: Segment.ID, animated: Bool = true) -> Bool {
        guard let index = indices[id] else { return false }
        layoutIfNeeded()
        let width = pager.bounds.width
        guard width > 0, pager.bounds.height > 0, !needsRealignment else {
            commitSelection(id)
            return true
        }
        let target = CGFloat(mirror(index)) * width
        let distance = abs(pager.contentOffset.x - target)
        let animate =
            animated && UIView.areAnimationsEnabled && !UIAccessibility.isReduceMotionEnabled
            && distance > 0 && distance <= width
        selectedList?.endPageInteraction()
        pager.setContentOffset(CGPoint(x: target, y: 0), animated: animate)
        if !animate {
            renderPages()
            commitSelection(id)
        }
        return true
    }

    /// 旋转、分屏和窗口缩放后重新对齐到选中页，避免旧宽度对应的页码漂移。
    public override func layoutSubviews() {
        super.layoutSubviews()
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        guard bounds.width > 0, bounds.height > 0,
            needsRealignment || rtl != rightToLeft || pager.frame.width != bounds.width
                || pager.frame.maxY != bounds.height
        else { return }
        if needsRealignment || rtl != rightToLeft {
            rightToLeft = rtl
            bar.rightToLeft = rtl
            bar.setTitles(
                segments.indices.map { title(segments[mirror($0)]) }, traits: traitCollection)
        }
        let height = min(bounds.height, bar.preferredHeight)
        header?.measure(in: CGSize(width: bounds.width, height: bounds.height - height))
        bar.frame = CGRect(x: 0, y: header?.frame.maxY ?? 0, width: bounds.width, height: height)
        bar.layoutIfNeeded()
        // 分页视口从吸顶位置开始，折叠时不改变任何列表的尺寸。
        let top = height + (header?.pinned ?? 0)
        isAligning = true
        pager.frame = CGRect(x: 0, y: top, width: bounds.width, height: bounds.height - top)
        isAligning = false
        needsRealignment = false
        alignToSelection()
    }

    /// 字体大小变化时重新测量标题，保留选中项和已加载列表。
    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.preferredContentSizeCategory
            != traitCollection.preferredContentSizeCategory
        {
            invalidateHeaderLayout()
        }
    }

    private func alignToSelection() {
        guard !needsRealignment else { return }
        isAligning = true
        visible = nil
        pager.contentSize = CGSize(
            width: CGFloat(segments.count) * pager.bounds.width, height: pager.bounds.height)
        for (id, list) in pages {
            if let index = indices[id] { list.frame = pageFrame(mirror(index)) }
            list.prepareHeader(travel: header?.travel ?? 0, offset: header?.offset ?? 0)
        }
        let page = selectedID.flatMap { indices[$0] }.map(mirror) ?? 0
        pager.setContentOffset(
            CGPoint(x: CGFloat(page) * pager.bounds.width, y: 0), animated: false)

        isAligning = false
        renderPages()
        activateVerticalDriver()
    }

    // 只把当前页的纵向手势挂到共同父视图。页头、标题和列表任意处起滑，都由同一个滚动器减速。
    private func activateVerticalDriver() {
        let next = header?.content == nil ? nil : selectedList
        guard next !== verticalDriver else { return }
        verticalDriver?.routeVerticalPan(to: nil)
        verticalDriver = next
        next?.routeVerticalPan(to: self)
    }

    private func updateHeader(from list: List, offset: CGFloat) {
        guard let header, verticalDriver === list, !needsRealignment, !isAligning,
            header.offset != offset
        else { return }
        header.move(to: offset)
        bar.frame.origin.y = header.frame.maxY
    }

    // 物理页码和数据下标互为镜像，列表内部仍沿用界面的阅读方向。
    private func mirror(_ index: Int) -> Int {
        rightToLeft ? segments.count - 1 - index : index
    }

    private func pageFrame(_ page: Int) -> CGRect {
        let size = pager.bounds.size
        return CGRect(x: CGFloat(page) * size.width, y: 0, width: size.width, height: size.height)
    }

    private func tap(_ page: Int) {
        guard !needsRealignment, segments.indices.contains(page) else { return }
        let id = segments[mirror(page)].id
        if selectedID == id && pager.contentOffset.x == pageFrame(page).minX {
            onReselect?(id)
        } else {
            select(id: id)
        }
    }

    private func commitSelection(_ id: Segment.ID) {
        guard selectedID != id else { return }
        selectedID = id
        positions[id] = nil
        activateVerticalDriver()
        onSelectionChange?(id)
    }

    // MARK: - 分页复用

    private func renderPages() {
        guard !isAligning, !needsRealignment, pager.bounds.width > 0, pager.bounds.height > 0,
            !segments.isEmpty
        else { return }
        let offset = min(
            CGFloat(segments.count - 1), max(0, pager.contentOffset.x / pager.bounds.width))
        // 分屏时宽度可能带小数，忽略不足半点的取整误差，避免停稳后多加载一页。
        let nearBoundary = abs(offset - offset.rounded()) * pager.bounds.width < 0.5
        let position = nearBoundary ? offset.rounded() : offset
        bar.show(position)
        let range = Int(position.rounded(.down))...Int(position.rounded(.up))
        guard visible != range else { return }
        let previous = visible
        visible = range
        for page in range {
            display(page, entering: previous?.contains(page) != true)
        }
        for (id, list) in pages {
            let showing = isVisible(id)
            list.accessibilityElementsHidden = !showing
            list.setPageVisible(showing)
        }
    }

    private func display(_ page: Int, entering: Bool) {
        let segment = segments[mirror(page)]
        let id = segment.id
        recent.removeAll { $0 == id }
        recent.append(id)
        if let cached = pages[id] {
            if entering, let header, header.travel > 0 {
                // 预览相邻页时只临时展开它。若横向手势取消，保留此前的深层阅读位置。
                if header.offset < header.travel, id != selectedID, positions[id] == nil,
                    cached.collapsedDistance == header.travel
                {
                    positions[id] = cached.readingPosition
                }
                if header.offset == header.travel, let anchor = positions.removeValue(forKey: id) {
                    cached.restoreReadingPosition(anchor)
                }
                cached.alignHeader(to: header.offset)
                cached.layoutIfNeeded()
            }
            if id == selectedID { positions[id] = nil }
            return
        }
        let list: List
        // 视口最多跨两页。第三个实例保留给反向滑动，之后优先复用最久未访问的页面。
        if pages.count >= 3, let victim = recent.first(where: { !isVisible($0) }),
            let recycled = pages.removeValue(forKey: victim)
        {
            recent.removeAll { $0 == victim }
            if positions[victim] == nil { positions[victim] = recycled.readingPosition }
            if recycled === verticalDriver {
                recycled.routeVerticalPan(to: nil)
                verticalDriver = nil
            }
            list = recycled
        } else {
            list = makeList()
            pager.addSubview(list)
            list.coordinatePaging(with: pager.panGestureRecognizer)
            list.onPageOffsetChange = { [weak self, weak list] offset in
                guard let list else { return }
                self?.updateHeader(from: list, offset: offset)
            }
        }
        list.setPageVisible(false)
        pages[id] = list
        list.frame = pageFrame(page)
        list.prepareHeader(travel: header?.travel ?? 0, offset: header?.offset ?? 0)
        let anchor = positions.removeValue(forKey: id)
        list.replacePage(with: items(segment), restoring: anchor)
        if let onPageBind {
            list.prepareViewportForPageBinding()
            list.preparePlaceholdersForPageBinding()
            list.pullToRefresh = nil
            list.loadMore = nil
            list.loadMorePreloadDistance = nil
            onPageBind(segment, list)
        }
        if let header {
            if header.offset < header.travel, id != selectedID { positions[id] = anchor }
            list.alignHeader(to: header.offset)
        }
        list.layoutIfNeeded()
    }

    private func isVisible(_ id: Segment.ID) -> Bool {
        guard let index = indices[id] else { return false }
        return visible?.contains(mirror(index)) == true
    }

    private func finishPaging() {
        guard !isAligning, !needsRealignment, pager.bounds.width > 0, !segments.isEmpty else {
            return
        }
        let page = Int((pager.contentOffset.x / pager.bounds.width).rounded())
        guard segments.indices.contains(page) else { return }
        let target = pageFrame(page).minX
        if pager.contentOffset.x != target {
            pager.setContentOffset(CGPoint(x: target, y: 0), animated: false)
        }
        renderPages()
        commitSelection(segments[mirror(page)].id)
    }
}

/// 分页只接收横向移动，纵向滚动和边缘返回交给原来的手势。
final class ListSegmentPager: UIScrollView, UIScrollViewDelegate {
    var onBegin: (() -> Void)?
    var onScroll: (() -> Void)?
    var onFinish: (() -> Void)?

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { onBegin?() }
    func scrollViewDidScroll(_ scrollView: UIScrollView) { onScroll?() }

    // 手势结束、惯性结束和代码动画最终汇入同一条选择通知路径。
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { onFinish?() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { onFinish?() }
    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) { onFinish?() }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === panGestureRecognizer else {
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }
        let velocity = panGestureRecognizer.velocity(in: self)
        let delta = velocity == .zero ? panGestureRecognizer.translation(in: self) : velocity
        guard abs(delta.x) > abs(delta.y) else { return false }
        return delta.x > 0
            ? contentOffset.x > 0 : contentOffset.x + bounds.width < contentSize.width
    }
}
