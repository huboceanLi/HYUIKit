import UIKit

/// 只给有操作的行增加容器。移动容器可以保留业务视图自己的 transform 和布局。
final class ListSwipeRow: UIView, UIGestureRecognizerDelegate {
    private let coordinator: ListSwipeCoordinator
    private let content: UIView
    private let body = UIView()
    private let pan = ListSwipePan(target: nil, action: nil)
    private var actions = HYListSwipeActions()
    private var accessibilityActions: [UIAccessibilityCustomAction] = []
    private var menu: ListSwipeMenu?
    private var animator: UIViewPropertyAnimator?
    private var initialDistance: CGFloat = 0
    private var distance: CGFloat = 0
    private(set) var isDragging = false
    private(set) var isRevealed = false

    init(content: UIView, coordinator: ListSwipeCoordinator) {
        self.content = content
        self.coordinator = coordinator
        super.init(frame: .zero)
        clipsToBounds = true
        isMultipleTouchEnabled = true
        addSubview(body)
        body.addSubview(content)
        pan.addTarget(self, action: #selector(handlePan))
        pan.allowedScrollTypesMask = .continuous
        pan.delegate = self
        addGestureRecognizer(pan)
        coordinator.register(self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// 由列表布局决定行尺寸，重新绑定期间保持业务视图的容器与行等宽。
    override var frame: CGRect {
        didSet {
            if oldValue.size != frame.size {
                close(animated: false)
                body.frame = bounds
            }
        }
    }

    /// 脱离窗口后清除进行中的拖动，避免重新显示时露出旧操作。
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { close(animated: false) }
    }

    func setTouches(_ range: ClosedRange<Int>) {
        // 从仅单指切换到仅双指时，先放宽上界，避免上下界暂时倒置。
        pan.maximumNumberOfTouches = max(pan.maximumNumberOfTouches, range.upperBound)
        pan.minimumNumberOfTouches = range.lowerBound
        pan.maximumNumberOfTouches = range.upperBound
    }

    func bind(_ actions: HYListSwipeActions) {
        self.actions = actions
        accessibilityActions = (actions.leading + actions.trailing).map { action in
            UIAccessibilityCustomAction(name: action.title) { [weak self] sender in
                guard let self, self.accessibilityActions.contains(where: { $0 === sender }) else {
                    return false
                }
                self.performAction(action)
                return true
            }
        }
        let target = accessibilityTarget
        target.accessibilityCustomActions =
            (target.accessibilityCustomActions ?? []) + accessibilityActions
    }

    // 有选择容器时，菜单操作仍要挂在 VoiceOver 能直接访问的控件上。
    private var accessibilityTarget: UIView {
        if let row = content as? ListSelectionView { return row.selectionButton }
        return content
    }

    // 在业务方重新配置内容前，仅移除本次绑定添加的辅助操作。
    func unbind() {
        close(animated: false)
        let target = accessibilityTarget
        target.accessibilityCustomActions = target.accessibilityCustomActions?.filter { action in
            !accessibilityActions.contains { $0 === action }
        }
        accessibilityActions.removeAll()
        actions = HYListSwipeActions()
    }

    func containsAction(_ view: UIView?) -> Bool {
        guard let menu, let view else { return false }
        return view.isDescendant(of: menu)
    }

    private func options(onLeft: Bool) -> [HYListSwipeAction] {
        actions.actions(
            onLeft: onLeft, rightToLeft: effectiveUserInterfaceLayoutDirection == .rightToLeft)
    }

    // MARK: - 手势仲裁

    private var direction: CGPoint {
        let offset = pan.translation(in: self)
        return offset == .zero ? pan.velocity(in: self) : offset
    }

    /// 先判断方向和该侧是否可用，尽早把纵向手势交还给列表。
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === pan else {
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }
        let delta = direction
        guard bounds.width > 44, abs(delta.x) > abs(delta.y),
            pan.numberOfTouches > 0 || pan.minimumNumberOfTouches == 1,
            menu != nil || !options(onLeft: delta.x > 0).isEmpty
        else { return false }
        return coordinator.canBegin(self)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch)
        -> Bool
    {
        var view = touch.view
        while let candidate = view, candidate !== self {
            if candidate is UISlider || candidate is UISwitch || candidate is UITextField
                || candidate is UIScrollView
            {
                return false
            }
            view = candidate.superview
        }
        return true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        // 可侧滑的方向优先交给行，未配置的方向仍交给分页容器。
        if other === coordinator.scrollPan { return true }
        guard let pager = other.view as? ListSegmentPager else { return false }
        return other === pager.panGestureRecognizer
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldRequireFailureOf other: UIGestureRecognizer
    ) -> Bool {
        other is UIScreenEdgePanGestureRecognizer
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        other is ListSwipePan && coordinator.policy.allowsSimultaneousRows
    }

    // MARK: - 拖动与收起

    @objc private func handlePan() {
        if pan.state == .began { beginDrag(towardRight: direction.x > 0) }
        updateDrag(translation: pan.translation(in: self).x)
        if pan.state != .began && pan.state != .changed {
            endDrag(velocity: pan.velocity(in: self).x, cancelled: pan.state != .ended)
        }
    }

    func beginDrag(towardRight: Bool) {
        let onLeft = menu?.onLeft ?? towardRight
        let items = options(onLeft: onLeft)
        guard !isDragging, bounds.width > 44, !items.isEmpty, coordinator.begin(self) else {
            return
        }
        // 松手动画还在进行时，下一次拖动从屏幕上的当前位置接手。
        initialDistance =
            menu == nil ? 0 : abs(body.layer.presentation()?.frame.minX ?? body.frame.minX)
        distance = initialDistance
        animator?.stopAnimation(true)
        animator = nil
        if menu == nil {
            let menu = ListSwipeMenu(
                actions: items, onLeft: onLeft, size: bounds.size,
                allowsFullSwipe: actions.allowsFullSwipe
            ) { [weak self] source, action in
                guard let self, self.menu === source, self.isRevealed else { return }
                self.performAction(action)
            }
            insertSubview(menu, belowSubview: body)
            self.menu = menu
        }
        isDragging = true
        isRevealed = false
        menu?.isUserInteractionEnabled = false
        body.isUserInteractionEnabled = false
    }

    func updateDrag(translation: CGFloat) {
        guard isDragging, let menu else { return }
        distance = initialDistance + (menu.onLeft ? translation : -translation)
        display(menu.motion.displayedDistance(distance))
    }

    func endDrag(velocity: CGFloat, cancelled: Bool) {
        guard isDragging, let menu else { return }
        isDragging = false
        let destination = menu.motion.destination(
            distance: distance, velocity: menu.onLeft ? velocity : -velocity, cancelled: cancelled)
        switch destination {
        case .closed: close(animated: true)
        case .open: settle(open: true, animated: true)
        case .perform:
            if let first = menu.actions.first { performAction(first) }
        }
    }

    private func display(_ distance: CGFloat) {
        guard let menu else { return }
        body.frame = bounds.offsetBy(dx: menu.onLeft ? distance : -distance, dy: 0)
        menu.update(distance: distance)
    }

    private func performAction(_ action: HYListSwipeAction) {
        close(animated: true)
        action.handler()
    }

    func close(animated: Bool) {
        guard menu != nil else { return }
        if animated, animator != nil, !isRevealed { return }
        if isDragging {
            isDragging = false
            pan.isEnabled = false
            pan.isEnabled = true
        }
        settle(open: false, animated: animated)
    }

    private func settle(open: Bool, animated: Bool) {
        guard let menu else { return }
        animator?.stopAnimation(true)
        animator = nil
        isRevealed = open
        menu.isUserInteractionEnabled = open
        let target = open ? menu.motion.menuWidth : 0
        guard animated, UIView.areAnimationsEnabled, !UIAccessibility.isReduceMotionEnabled else {
            display(target)
            finishSettling()
            return
        }
        let animation = UIViewPropertyAnimator(duration: 0.22, curve: .easeOut) { [weak self] in
            self?.display(target)
        }
        animation.addCompletion { [weak self] _ in self?.finishSettling() }
        animator = animation
        animation.startAnimation()
    }

    private func finishSettling() {
        animator = nil
        if !isRevealed {
            menu?.removeFromSuperview()
            menu = nil
            body.isUserInteractionEnabled = true
        }
    }
}
