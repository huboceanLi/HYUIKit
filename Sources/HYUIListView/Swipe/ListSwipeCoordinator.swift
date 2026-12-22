import UIKit

/// 同一列表共享手势归属，不跨窗口或列表保存展开状态。
final class ListSwipeCoordinator: NSObject, UIGestureRecognizerDelegate {
    private let rows = NSHashTable<ListSwipeRow>.weakObjects()
    private(set) weak var scrollPan: UIPanGestureRecognizer?
    private lazy var dismissTap = UITapGestureRecognizer(target: self, action: #selector(dismiss))

    var policy = HYListSwipeTouchPolicy() {
        didSet {
            guard oldValue != policy else { return }
            for row in rows.allObjects {
                row.close(animated: false)
                row.setTouches(policy.touchesPerRow)
            }
        }
    }

    func attach(to view: UIView, scrollPan: UIPanGestureRecognizer) {
        self.scrollPan = scrollPan
        dismissTap.delegate = self
        dismissTap.delaysTouchesBegan = true
        view.addGestureRecognizer(dismissTap)
    }

    func register(_ row: ListSwipeRow) {
        rows.add(row)
        row.setTouches(policy.touchesPerRow)
    }

    var hasActiveSwipe: Bool {
        rows.allObjects.contains { $0.isDragging || $0.isRevealed }
    }

    func canBegin(_ row: ListSwipeRow) -> Bool {
        policy.allowsSimultaneousRows || !rows.allObjects.contains { $0 !== row && $0.isDragging }
    }

    func begin(_ row: ListSwipeRow) -> Bool {
        if policy.allowsSimultaneousRows { return true }
        // 两根手指可能在同一轮事件里都通过方向判断，实际起滑时再确认归属。
        guard canBegin(row) else { return false }
        for other in rows.allObjects where other !== row { other.close(animated: true) }
        return true
    }

    func closeAll(animated: Bool) {
        for row in rows.allObjects { row.close(animated: animated) }
    }

    // 操作区内的点按留给按钮。点按正文只收起操作区，避免误触行本身。
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch)
        -> Bool
    {
        var hasOpenRow = false
        for row in rows.allObjects {
            if row.isDragging { return false }
            if row.isRevealed {
                if row.containsAction(touch.view) { return false }
                hasOpenRow = true
            }
        }
        return hasOpenRow
    }

    @objc private func dismiss() {
        closeAll(animated: true)
    }
}

/// 触点不足时也要及时放行纵向滚动。超过上限时取消本次侧滑，不能触发全滑操作。
final class ListSwipePan: UIPanGestureRecognizer {
    private var fingers = Set<UITouch>()
    private var origin: CGPoint?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        fingers.formUnion(touches)
        if fingers.count > maximumNumberOfTouches {
            state = state == .possible ? .failed : .cancelled
            return
        }
        if origin == nil { origin = touches.first?.location(in: view) }
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if state == .possible, fingers.count < minimumNumberOfTouches,
            let origin, let current = touches.first?.location(in: view),
            hypot(current.x - origin.x, current.y - origin.y) > 8
        {
            state = .failed
            return
        }
        super.touchesMoved(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        fingers.subtract(touches)
        super.touchesEnded(touches, with: event)
    }

    override func reset() {
        fingers.removeAll()
        origin = nil
        super.reset()
    }
}
