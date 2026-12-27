import HYUIDesign
import UIKit

/// 分页描述，工厂只在页面进入视口且未命中缓存时调用。每次返回一个未挂载的独立实例。
public struct HYPage<ID: Hashable>: Identifiable {
    /// 稳定标识。同一标识保留已创建的页面，改变标识可替换实现。
    public let id: ID
    /// 标题或本地化键。相同标题可以对应不同页面。
    public let title: String
    fileprivate let make: @MainActor () -> PagerContent

    /// 创建普通视图页面。组件只负责内容视图的外框。
    public init(id: ID, title: String, makeView: @escaping @MainActor () -> UIView) {
        self.id = id
        self.title = title
        make = { .view(makeView()) }
    }

    /// 创建控制器页面。由分页控制器负责父子关系及出现、消失通知。
    public init(id: ID, title: String, makeController: @escaping @MainActor () -> UIViewController)
    {
        self.id = id
        self.title = title
        make = { .controller(makeController()) }
    }
}

private enum PagerContent {
    case view(UIView)
    case controller(UIViewController)

    @MainActor var view: UIView {
        switch self {
        case .view(let view): return view
        case .controller(let controller): return controller.view
        }
    }

    var controller: UIViewController? {
        if case .controller(let controller) = self { return controller }
        return nil
    }
}

/// 支持视图与控制器混排的横向分页。作为子控制器使用时由宿主决定根视图外框。
public final class HYPager<ID: Hashable>: UIViewController {
    private let strip = UIScrollView()
    private let pagesView = HorizontalPages()
    private let underline = UIView()
    /// 默认按当前文字的实际笔画增高。关闭后恢复原生行高。
    public var adjustsLineHeightForContent = true {
        didSet {
            guard oldValue != adjustsLineHeightForContent else { return }
            viewIfLoaded?.setNeedsLayout()
        }
    }

    private var buttons: [UIButton] = []
    private var pages: [HYPage<ID>] = []
    private var indices: [ID: Int] = [:]
    private var cached: [ID: PagerContent] = [:]
    private var recent: [ID] = []
    private var visible: [ID] = []
    private var appeared = Set<ID>()
    private var showing = false
    private var rtl = false
    private var aligning = false
    private var requiresAlignment = true
    private var titlesDirty = true
    private var previousPosition: CGFloat?
    private var capacity = 3
    private lazy var source = view.hyDesignSource()

    /// 当前选中页。手势翻页在停稳时提交，空列表时为 nil。
    public private(set) var selectedID: ID?

    /// 同时保留的页面总数，默认 3，最少 1。手势横跨两页时保留两个可见页。
    public var cacheLimit: Int {
        get { capacity }
        set {
            capacity = max(1, newValue)
            trimCache()
        }
    }

    /// 自定义指示器。按视图原始尺寸或固有尺寸测量，跟随标题移动。nil 恢复默认下划线。
    public var indicatorView: UIView? {
        didSet {
            guard oldValue !== indicatorView else { return }
            oldValue?.removeFromSuperview()
            if let indicatorView {
                indicatorSize = indicatorView.bounds.size
                strip.addSubview(indicatorView)
            }
            underline.isHidden = indicatorView != nil
            viewIfLoaded?.setNeedsLayout()
        }
    }
    private var indicatorSize = CGSize.zero

    /// 在默认样式之后按 ID 和选中状态定制标题。选中或主题变化时会再次调用。
    public var configureTitle: ((UIButton, ID, Bool) -> Void)? {
        didSet {
            guard isViewLoaded else { return }
            rebuildTitles()
        }
    }

    /// 手势、点击或代码切换到另一页时通知一次，提交快照不触发。
    public var onSelectionChange: ((ID) -> Void)?
    /// 逻辑页进度，第一页为 0，翻到第二页一半时为 0.5。与阅读方向无关。
    public var onProgress: ((CGFloat) -> Void)?
    /// 页面开始进入可见区域。拖动时相邻两页都可能显示，取消拖动后会结束预览。
    public var onWillDisplay: ((ID, UIView) -> Void)?
    /// 页面离开可见区域或容器消失，用于停止播放和清理临时资源。
    public var onDidEndDisplaying: ((ID, UIView) -> Void)?

    /// 创建空的分页控制器。可在首次布局前调用 apply。
    public init(cacheLimit: Int = 3) {
        capacity = max(1, cacheLimit)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// 安装标题栏和分页区域，跟随宿主的设计环境。
    public override func viewDidLoad() {
        super.viewDidLoad()
        for scrollView in [strip, pagesView] {
            scrollView.contentInsetAdjustmentBehavior = .never
            scrollView.showsHorizontalScrollIndicator = false
            scrollView.scrollsToTop = false
            view.addSubview(scrollView)
        }
        strip.addSubview(underline)
        underline.layer.cornerRadius = 1.5
        pagesView.onPosition = { [weak self] in self?.updateViewport() }
        pagesView.onSettle = { [weak self] in self?.finishPaging() }
        source.bind(self) { pager, snapshot, _ in
            snapshot.apply(to: pager.view)
            pager.view.backgroundColor = snapshot.design.color(.background)
            pager.view.tintColor = snapshot.design.color(.primary)
            pager.underline.backgroundColor = pager.view.tintColor
            pager.invalidateTitles()
        }
        rebuildTitles()
    }

    /// 只为可见页转发生命周期，缓存中的子控制器不会收到误触发的展示通知。
    public override var shouldAutomaticallyForwardAppearanceMethods: Bool { false }

    /// 容器开始显示时恢复可见页。
    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        showing = true
        for id in visible { display(id) }
    }

    /// 容器开始退出时暂停当前各页。
    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        showing = false
        for id in visible { endDisplay(id) }
    }

    /// 系统字号改变时更新标题和分页区域。
    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.preferredContentSizeCategory
            != previousTraitCollection?.preferredContentSizeCategory
        {
            invalidateTitles()
        }
    }

    /// 删除的页面立即释放，排序变化保留原实例和选择。重复 ID 或显式指定不存在的页返回 false。
    @discardableResult
    public func apply(_ pages: [HYPage<ID>], selecting id: ID? = nil) -> Bool {
        var positions: [ID: Int] = [:]
        for (index, page) in pages.enumerated() {
            guard positions.updateValue(index, forKey: page.id) == nil else { return false }
        }
        if let id, positions[id] == nil { return false }
        let retained = selectedID.flatMap { positions[$0] == nil ? nil : $0 }
        selectedID = id ?? retained ?? pages.first?.id
        requiresAlignment = true
        previousPosition = nil
        self.pages = pages
        indices = positions
        for old in recent where positions[old] == nil { discard(old) }
        visible.removeAll { positions[$0] == nil }
        if isViewLoaded { rebuildTitles() }
        return true
    }

    /// 定位到指定页面。首次布局前也可调用。跨越多页或启用减弱动态效果时直接跳转。
    @discardableResult
    public func select(id: ID, animated: Bool = true) -> Bool {
        guard let index = indices[id] else { return false }
        let changed = selectedID != id
        selectedID = id
        if isViewLoaded {
            let width = pagesView.bounds.width
            let target = CGPoint(x: CGFloat(physical(index)) * width, y: 0)
            let nearby = abs(target.x - pagesView.contentOffset.x) <= width
            if !requiresAlignment, animated, nearby, width > 0, view.window != nil,
                !UIAccessibility.isReduceMotionEnabled, UIView.areAnimationsEnabled
            {
                pagesView.setContentOffset(target, animated: true)
            } else {
                requiresAlignment = true
            }
            invalidateTitles()
            if requiresAlignment { view.layoutIfNeeded() }
        }
        if changed, selectedID == id { onSelectionChange?(id) }
        return true
    }

    /// 系统请求释放内存时丢弃离屏页面。
    public override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        for id in recent where !visible.contains(id) { discard(id) }
    }

    /// 旋转、分屏、语言变化或窗口缩放时按标识重新定位。
    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let area = view.bounds.inset(by: view.safeAreaInsets)
        guard area.width > 0, area.height > 0, !pages.isEmpty else {
            requiresAlignment = true
            strip.isHidden = true
            pagesView.isHidden = true
            updateVisible([])
            return
        }
        strip.isHidden = false
        pagesView.isHidden = false
        let rightToLeft = view.effectiveUserInterfaceLayoutDirection == .rightToLeft
        if titlesDirty { styleTitles() }
        let minimum = max(44, ceil(titleFont.lineHeight) + 16)
        let titleHeight = buttons.reduce(minimum) { height, button in
            max(height, HYTextLineMetrics.height(for: button, minimum: minimum, enabled: adjustsLineHeightForContent))
        }
        let height = min(area.height, titleHeight)
        let barFrame = CGRect(x: area.minX, y: area.minY, width: area.width, height: height)
        let body = CGRect(
            x: area.minX, y: barFrame.maxY, width: area.width, height: area.height - height)
        let resize = pagesView.bounds.size != body.size || rightToLeft != rtl
        rtl = rightToLeft
        aligning = true
        if strip.frame != barFrame || titlesDirty || resize {
            strip.frame = barFrame
            layoutTitles()
            titlesDirty = false
        }
        pagesView.frame = body
        if resize || requiresAlignment {
            let width = body.width
            pagesView.contentSize = CGSize(width: CGFloat(pages.count) * width, height: body.height)
            if let selectedID, let index = indices[selectedID] {
                pagesView.setContentOffset(
                    CGPoint(x: CGFloat(physical(index)) * width, y: 0), animated: false)
            }
            for (id, child) in cached {
                if let index = indices[id] { child.view.frame = pageFrame(index) }
            }
        }
        aligning = false
        requiresAlignment = false
        updateViewport()
    }

    private var titleFont: UIFont { source.snapshot.design.font(HYFont.f15.medium) }

    private func physical(_ index: Int) -> Int { rtl ? pages.count - 1 - index : index }

    private func pageFrame(_ index: Int) -> CGRect {
        let size = pagesView.bounds.size
        return CGRect(
            x: CGFloat(physical(index)) * size.width, y: 0, width: size.width, height: size.height)
    }

    private func invalidateTitles() {
        titlesDirty = true
        viewIfLoaded?.setNeedsLayout()
    }

    private func rebuildTitles() {
        for button in buttons { button.removeFromSuperview() }
        buttons = pages.map { page in
            let button = UIButton(type: .system)
            button.addAction(
                UIAction { [weak self, id = page.id] _ in
                    self?.select(id: id)
                }, for: .primaryActionTriggered)
            strip.addSubview(button)
            return button
        }
        invalidateTitles()
    }

    private func styleTitles() {
        let snapshot = source.snapshot
        let font = titleFont
        for (page, button) in zip(pages, buttons) {
            let selected = selectedID == page.id
            button.setTitle(snapshot.text(page.title), for: .normal)
            button.setTitleColor(
                snapshot.design.color(selected ? .primary : .textPrimary), for: .normal)
            button.titleLabel?.font = font
            button.accessibilityTraits = selected ? [.button, .selected] : .button
            configureTitle?(button, page.id, selected)
        }
    }

    private func layoutTitles() {
        let width = strip.bounds.width
        let widths = buttons.map {
            min(width, max(44, ceil($0.sizeThatFits(strip.bounds.size).width) + 28))
        }
        let total = widths.reduce(0, +)
        let extra = max(0, width - total) / CGFloat(buttons.count)
        var x: CGFloat = 0
        for physicalIndex in pages.indices {
            let index = physical(physicalIndex)
            let slot = widths[index] + extra
            buttons[index].frame = CGRect(x: x, y: 0, width: slot, height: strip.bounds.height)
            x += slot
        }
        strip.contentSize = CGSize(width: x, height: strip.bounds.height)
    }

    private func updateIndicator(_ position: CGFloat) {
        let first = buttons[Int(position)].frame
        let second = buttons[Int(ceil(position))].frame
        let center = first.midX + (second.midX - first.midX) * (position - floor(position))
        let indicator = indicatorView ?? underline
        let intrinsic = indicator.intrinsicContentSize
        let w = indicatorSize.width > 0 ? indicatorSize.width : max(0, intrinsic.width)
        let h = indicatorSize.height > 0 ? indicatorSize.height : max(0, intrinsic.height)
        let width = min(first.width, indicatorView != nil && w > 0 ? w : 24)
        let height = min(strip.bounds.height, indicatorView != nil && h > 0 ? h : 3)
        indicator.frame = CGRect(
            x: center - width / 2, y: strip.bounds.height - height, width: width, height: height)
        if !strip.isDragging {
            strip.contentOffset.x = min(
                max(0, strip.contentSize.width - strip.bounds.width),
                max(0, center - strip.bounds.width / 2))
        }
    }

    private var position: CGFloat {
        let offset = pagesView.contentOffset.x / pagesView.bounds.width
        let last = CGFloat(pages.count - 1)
        let clamped = max(0, min(last, rtl ? last - offset : offset))
        return abs(clamped - clamped.rounded()) * pagesView.bounds.width < 0.5
            ? clamped.rounded() : clamped
    }

    // 每一帧只更新指示器和可见边界，页面构造和缓存维护仅在跨页时发生。
    private func updateViewport() {
        guard !aligning, !requiresAlignment, !pages.isEmpty, pagesView.bounds.width > 0 else {
            return
        }
        guard pagesView.bounds.height > 0 else {
            updateVisible([])
            return
        }
        let value = position
        updateIndicator(value)
        let first = Int(value)
        let last = Int(ceil(value))
        if visible.count != last - first + 1 || visible.first != pages[first].id
            || visible.last != pages[last].id
        {
            updateVisible((first...last).map { pages[$0].id })
        }
        guard !requiresAlignment, value != previousPosition else { return }
        previousPosition = value
        onProgress?(value)
    }

    private func finishPaging() {
        guard !aligning, !requiresAlignment, !pages.isEmpty, pagesView.bounds.width > 0 else {
            return
        }
        let id = pages[Int(position.rounded())].id
        guard selectedID != id else { return }
        selectedID = id
        invalidateTitles()
        onSelectionChange?(id)
    }

    private func updateVisible(_ ids: [ID]) {
        let previous = visible
        visible = ids
        for id in previous where !ids.contains(id) {
            endDisplay(id)
            // 保留数据和控制器，离屏视图脱离窗口，让内部列表、动画和图片任务收到真实离窗事件。
            cached[id]?.view.removeFromSuperview()
        }
        for id in ids where !previous.contains(id) {
            guard let index = indices[id] else { continue }
            if cached[id] == nil {
                let child = pages[index].make()
                guard !requiresAlignment, indices[id] == index else { continue }
                if let controller = child.controller {
                    guard controller !== self, controller.parent == nil,
                        controller.viewIfLoaded?.superview == nil
                    else { continue }
                    addChild(controller)
                } else if child.view.superview != nil
                    || cached.values.contains(where: { $0.view === child.view })
                {
                    continue
                }
                cached[id] = child
                child.view.frame = pageFrame(index)
                pagesView.addSubview(child.view)
                child.controller?.didMove(toParent: self)
            } else if let child = cached[id] {
                child.view.frame = pageFrame(index)
                pagesView.addSubview(child.view)
            }
            recent.removeAll { $0 == id }
            recent.append(id)
            display(id)
        }
        trimCache()
    }

    private func display(_ id: ID) {
        guard showing, let child = cached[id], appeared.insert(id).inserted else { return }
        child.controller?.beginAppearanceTransition(true, animated: false)
        child.controller?.endAppearanceTransition()
        onWillDisplay?(id, child.view)
    }

    private func endDisplay(_ id: ID) {
        guard appeared.remove(id) != nil, let child = cached[id] else { return }
        child.controller?.beginAppearanceTransition(false, animated: false)
        child.controller?.endAppearanceTransition()
        onDidEndDisplaying?(id, child.view)
    }

    private func trimCache() {
        while recent.count > capacity, let victim = recent.first(where: { !visible.contains($0) }) {
            discard(victim)
        }
    }

    private func discard(_ id: ID) {
        recent.removeAll { $0 == id }
        endDisplay(id)
        guard let child = cached.removeValue(forKey: id) else { return }
        child.controller?.willMove(toParent: nil)
        child.view.removeFromSuperview()
        child.controller?.removeFromParent()
    }
}

private final class HorizontalPages: UIScrollView, UIScrollViewDelegate {
    var onPosition: (() -> Void)?
    var onSettle: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isPagingEnabled = true
        bounces = false
        delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { onPosition?() }
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { onSettle?() }
    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) { onSettle?() }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { onSettle?() }
    }
}
