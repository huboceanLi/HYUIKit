import UIKit

/// 可独立使用的悬浮底栏。独立使用时设置 shouldSelect 和 onEvent，嵌入控制器时由控制器处理事件。
@MainActor
public final class HYTabBar: UIView {
    public enum Event: Equatable {
        case willSelect, didSelect, didReselect, didDoubleTap, didLongPress, didTapAction
    }

    /// 对当前底栏的内置标题和角标生效。
    public var adjustsLineHeightForContent: Bool {
        get { configuration.adjustsLineHeightForContent }
        set { configuration.adjustsLineHeightForContent = newValue }
    }

    public var configuration = HYTabBarConfiguration() {
        didSet {
            invalidateIntrinsicContentSize()
            owner?.updateBarHeight()
            refresh()
        }
    }
    public private(set) var items: [HYTabBarItem] = []
    public private(set) var selectedID: String?
    public var shouldSelect: ((HYTabBarItem) -> Bool)?
    public var onEvent: ((Event, HYTabBarItem) -> Void)?
    weak var owner: HYTabBarController?
    private let edge = HYTabBarEdgeView()
    let surface = HYTabBarSurface()
    private struct Press {
        let index: Int
        let origin: CGPoint
        var dragging = false
        var held = false
    }

    private lazy var gesture = HYTabBarSelectionGesture(target: self, action: #selector(track(_:)))
    private var press: Press?
    private var holdTask: DispatchWorkItem?
    private var needsAlignment = true
    private var allowsMotion: Bool {
        window != nil && source.snapshot.design.animation.enabled &&
            !UIAccessibility.isReduceMotionEnabled && UIView.areAnimationsEnabled
    }
    private var controls: [HYTabBarItemView] = []
    private var updating = false
    private var pendingTap: DispatchWorkItem?
    private var tappedID: String?
    private var lastTap: TimeInterval = 0
    // hyRefreshDesignContext 会在视图换层后更新同一个订阅源。
    private lazy var source = hyDesignSource(tracksHierarchy: false)

    private var compact: Bool { traitCollection.verticalSizeClass == .compact }
    /// 胶囊自身的高度。独立接入时用 sizeThatFits 测量含上下留白的完整高度。
    public var contentHeight: CGFloat { compact ? 48 : max(44, configuration.height) }

    private func bottomSpacing(_ safeBottom: CGFloat) -> CGFloat {
        compact ? max(8, safeBottom) : max(21, safeBottom - 13)
    }

    func preferredHeight(safeBottom: CGFloat) -> CGFloat {
        HYTabBarEdgeView.extensionHeight + contentHeight + bottomSpacing(safeBottom)
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityTraits = .tabBar
        addSubview(edge)
        addSubview(surface)
        // 消费真实触摸，避免 UIControl 在松手时再次发送点击。保留读屏和主动 sendActions。
        gesture.cancelsTouchesInView = true
        gesture.delaysTouchesBegan = true
        surface.addGestureRecognizer(gesture)
        source.bind(self, key: "HYTabBar") { bar, snapshot, _ in
            snapshot.apply(to: bar)
            bar.refresh()
        }
        NotificationCenter.default.addObserver(self, selector: #selector(refresh),
            name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh),
            name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh),
            name: UIContentSizeCategory.didChangeNotification, object: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    public override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: preferredHeight(safeBottom: safeAreaInsets.bottom))
    }

    public override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: intrinsicContentSize.height)
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.verticalSizeClass != traitCollection.verticalSizeClass {
            invalidateIntrinsicContentSize()
            owner?.updateBarHeight()
            setNeedsLayout()
        }
        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            refresh()
        }
    }

    public override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    public override func didMoveToSuperview() {
        super.didMoveToSuperview()
        hyRefreshDesignContext()
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        hyRefreshDesignContext()
        if window == nil { cancelInteraction() }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        guard !controls.isEmpty else { return }
        let safe = safeAreaInsets
        // 固定高度的宿主优先保留点击区域，再分配悬浮留白。
        let height = min(contentHeight, max(0, bounds.height - safe.top))
        let bottom = min(bottomSpacing(safe.bottom), max(0, bounds.height - safe.top - height))
        let safeWidth = max(0, bounds.width - safe.left - safe.right)
        let margin: CGFloat = compact ? (bottom <= 28 ? 20 : 12) : 21
        let available = max(0, safeWidth - 2 * margin)
        let width = min(available, compact ? CGFloat(items.count) * 56 + 8 : 500)
        let x = bounds.minX + safe.left + (safeWidth - width) / 2
        let y = bounds.maxY - bottom - height
        surface.frame = CGRect(x: x, y: y, width: width, height: height)
        let edgeTop = max(bounds.minY, y - HYTabBarEdgeView.extensionHeight)
        edge.frame = CGRect(x: bounds.minX, y: edgeTop, width: bounds.width, height: bounds.maxY - edgeTop)

        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let slotWidth = max(0, width - 8) / CGFloat(controls.count)
        var changed = needsAlignment
        for (index, control) in controls.enumerated() {
            let slot = rtl ? controls.count - 1 - index : index
            let frame = CGRect(x: 4 + CGFloat(slot) * slotWidth, y: 0, width: slotWidth, height: height)
            if control.frame != frame { changed = true }
            control.frame = frame
            control.normal.frame = frame
            // 放大中的展示层使用 bounds 和 center 排版，保持点击区域不变。
            control.highlightedFace.bounds.size = frame.size
            control.highlightedFace.center = control.center
        }
        if changed {
            needsAlignment = false
            cancelInteraction()
        }
    }

    /// 渐变和胶囊外的留白允许底下的列表继续接收滚动手势。
    public override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let frame = surface.frame
        guard !controls.isEmpty, frame.contains(point) else { return false }
        return UIBezierPath(roundedRect: frame, cornerRadius: min(frame.width, frame.height) / 2).contains(point)
    }

    private func lensFrame(_ index: Int) -> CGRect {
        let frame = controls[index].frame
        return frame.insetBy(dx: 0, dy: min(4, frame.height / 2))
    }

    private func alignSelection(animated: Bool, cancelled: Bool = false) {
        let target = items.firstIndex { $0.id == selectedID }.map { lensFrame($0) } ?? .zero
        surface.lens.settle(on: target, animated: animated && allowsMotion, cancelled: cancelled)
    }

    /// 横向边缘的 4 点留白归最近的项目，滑出底栏时不提交选择。
    private func index(at point: CGPoint) -> Int? {
        guard surface.bounds.contains(point) else { return nil }
        return controls.indices.min { abs(controls[$0].center.x - point.x) < abs(controls[$1].center.x - point.x) }
    }

    @objc private func track(_ recognizer: HYTabBarSelectionGesture) {
        switch recognizer.state {
        case .began: beginPreview(at: recognizer.point)
        case .changed: movePreview(to: recognizer.point)
        case .ended: endPreview(at: recognizer.point)
        case .cancelled, .failed: endPreview(at: nil)
        default: break
        }
    }

    /// 视觉预览不改变 selectedID，不创建页面，也不调用业务选择回调。
    func beginPreview(at point: CGPoint) {
        guard !updating, owner?.canSwitchPages != false, press == nil,
              let index = index(at: point), items[index].isEnabled else { return }
        press = Press(index: index, origin: point)
        if !items[index].isAction && allowsMotion { surface.lens.press(lensFrame(index)) }
        let task = DispatchWorkItem { [weak self] in
            guard let self, let press = self.press, !press.dragging else { return }
            let id = self.items[press.index].id
            // 长按期间仍保持镜片浮起。未发生后续拖动时，抬手只回落，不再触发点击。
            self.press?.held = true
            self.longPress(id)
        }
        holdTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.2, configuration.longPressDuration), execute: task)
    }

    func movePreview(to point: CGPoint) {
        guard var state = press else { return }
        let dx = point.x - state.origin.x
        if !state.dragging {
            guard hypot(dx, point.y - state.origin.y) >= 6 else { return }
            holdTask?.cancel()
            cancelTap()
            guard !items[state.index].isAction, abs(dx) > abs(point.y - state.origin.y) else {
                endPreview(at: nil)
                return
            }
            state.dragging = true
            press = state
        }
        let frame = lensFrame(state.index)
        let edge = frame.width / 2 + 4
        let x = max(edge, min(frame.midX + dx, surface.bounds.width - edge))
        if allowsMotion {
            surface.lens.drag(to: x)
        } else {
            surface.lens.settle(on: frame.offsetBy(dx: x - frame.midX, dy: 0), animated: false)
        }
    }

    /// 触摸结束后才调用一次业务拦截。拒绝、失效和取消时收回镜片，拖过操作项不触发操作。
    func endPreview(at point: CGPoint?) {
        guard let state = press else { return }
        press = nil
        holdTask?.cancel()
        holdTask = nil
        guard let point, let index = index(at: point), items[index].isEnabled,
              (state.dragging ? !items[index].isAction : (!state.held && state.index == index)) else {
            alignSelection(animated: true, cancelled: true)
            return
        }
        let id = items[index].id
        let unchanged = selectedID == id
        if state.dragging && unchanged {
            alignSelection(animated: true)
            return
        }
        let accepted = activate(id, userTap: !state.dragging)
        if !accepted || unchanged || items[index].isAction {
            alignSelection(animated: true, cancelled: !accepted)
        }
    }

    /// 页面转场、项目重建、窗口脱离和旋转时，丢弃尚未提交的手势及回落动画。
    func cancelInteraction() {
        press = nil
        holdTask?.cancel()
        holdTask = nil
        cancelTap()
        alignSelection(animated: false)
    }

    @objc private func refresh() {
        let snapshot = source.snapshot
        if !allowsMotion { cancelInteraction() }
        edge.isHidden = items.isEmpty
        surface.isHidden = items.isEmpty
        edge.backgroundColor = snapshot.design.color(.canvas).withAlphaComponent(0.6)
        surface.update(design: snapshot.design, configuration: configuration,
                       dark: traitCollection.userInterfaceStyle == .dark)
        for index in controls.indices { render(index, animated: false) }
        setNeedsLayout()
    }

    private func render(_ index: Int, animated: Bool) {
        let item = items[index]
        controls[index].update(item, selected: item.id == selectedID, configuration: configuration,
                               snapshot: source.snapshot, animate: animated)
    }

    /// 整体替换配置，优先保留仍可用的选中项，否则选择第一个可用页面。空数组清空底栏。
    /// 空标识、重复标识、无效指定项或控制器缺少页面工厂时返回 false，保留原状态。
    @discardableResult
    public func setItems(_ items: [HYTabBarItem], selectedID: String? = nil) -> Bool {
        apply(items, requested: selectedID, replacing: nil)
    }

    @discardableResult
    func apply(_ next: [HYTabBarItem], requested: String?, replacing: String?) -> Bool {
        guard !updating, Set(next.map(\.id)).count == next.count,
              next.allSatisfy({ !$0.id.isEmpty && (owner == nil || $0.isAction || $0.makePage != nil) }),
              owner?.canSwitchPages != false else { return false }
        let pages = next.filter { !$0.isAction && $0.isEnabled }
        if let requested, !pages.contains(where: { $0.id == requested }) { return false }
        let selection = requested ?? pages.first(where: { $0.id == selectedID })?.id ?? pages.first?.id
        updating = true
        defer { updating = false }
        let current = pages.first { $0.id == selection }
        let page = current.flatMap { owner?.prepare($0, replace: $0.id == replacing) }
        guard owner == nil || current == nil || page != nil else { return false }

        cancelInteraction()
        needsAlignment = true
        controls.forEach {
            $0.normal.removeFromSuperview()
            $0.highlightedFace.removeFromSuperview()
            $0.removeFromSuperview()
        }
        controls.removeAll()
        items = next
        selectedID = selection
        controls = next.map { item in
            let control = HYTabBarItemView(item, context: source)
            let id = item.id
            control.onTap = { [weak self] in self?.activate(id, userTap: true) }
            surface.lens.normal.addSubview(control.normal)
            surface.lens.highlighted.addSubview(control.highlightedFace)
            surface.effectView.contentView.addSubview(control)
            return control
        }
        refresh()
        owner?.install(page, replacing: replacing, animated: false)
        return true
    }

    /// 只刷新对应的展示项，不切换页面、不重建动画和自定义视图。
    @discardableResult
    public func setBadge(_ badge: HYTabBarBadge, for id: String, animated: Bool = true) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return false }
        guard items[index].badge != badge else { return true }
        items[index].badge = badge
        render(index, animated: animated)
        return true
    }

    /// 主动选择也经过业务拦截，不参与双击检测。纯操作项只触发 didTapAction。
    @discardableResult
    public func selectTab(_ id: String) -> Bool {
        if press != nil { cancelInteraction() }
        return activate(id, userTap: false)
    }

    @discardableResult
    func activate(_ id: String, userTap: Bool) -> Bool {
        guard !updating, owner?.canSwitchPages != false,
              let index = items.firstIndex(where: { $0.id == id && $0.isEnabled }) else { return false }
        updating = true
        defer { updating = false }
        let item = items[index]
        guard owner?.shouldSelect(item) ?? shouldSelect?(item) ?? true else { return false }
        let now = CACurrentMediaTime()
        let double = userTap && tappedID == id && now - lastTap <= configuration.doubleTapInterval
        cancelTap()
        if item.isAction {
            send(.didTapAction, item)
        } else if double {
            send(.didDoubleTap, item)
        } else {
            if userTap {
                tappedID = id
                lastTap = now
            }
            if selectedID == id {
                if userTap && configuration.doubleTapInterval > 0 {
                    // 仅延迟重复点击。首次切换即时完成，双击不会额外触发一次重复点击。
                    let task = DispatchWorkItem { [weak self] in
                        guard let self, self.tappedID == id, self.lastTap == now,
                              self.owner?.canSwitchPages != false else { return }
                        self.cancelTap()
                        if let current = self.items.first(where: { $0.id == id }) {
                            self.send(.didReselect, current)
                        }
                    }
                    pendingTap = task
                    DispatchQueue.main.asyncAfter(deadline: .now() + configuration.doubleTapInterval, execute: task)
                } else {
                    send(.didReselect, item)
                }
            } else {
                let page = owner?.prepare(item, replace: false)
                guard owner == nil || page != nil else { cancelTap(); return false }
                send(.willSelect, item)
                let previous = items.firstIndex { $0.id == selectedID }
                selectedID = id
                if let previous { render(previous, animated: false) }
                render(index, animated: true)
                alignSelection(animated: true)
                owner?.install(page, replacing: nil, animated: configuration.animatesPageChanges)
                send(.didSelect, items[index])
            }
        }
        return true
    }

    func longPress(_ id: String) {
        cancelTap()
        guard !updating, owner?.canSwitchPages != false,
              let item = items.first(where: { $0.id == id && $0.isEnabled }) else { return }
        send(.didLongPress, item)
    }

    private func cancelTap() {
        pendingTap?.cancel()
        pendingTap = nil
        tappedID = nil
    }

    private func send(_ event: Event, _ item: HYTabBarItem) {
        if let owner { owner.handle(event, item: item) }
        else { onEvent?(event, item) }
    }
}
