import HYAsyncDisplayKit
import UIKit

/// 纵向列表的长按排序规则。回调由列表持有，引用宿主时注意避免循环引用。
public struct HYListReordering<Model> {
    /// 允许拖动的行。返回 false 的行保持原位，两侧的行不能越过它。
    public var canMove: (Model) -> Bool

    /// 提起行及切换落点时使用系统触觉反馈。默认开启，实际效果取决于设备和系统设置。
    public var hapticsEnabled: Bool

    /// 顺序实际改变后在主线程回调一次，参数为更新后的完整模型数组。
    public var onMove: ([Model]) -> Void

    /// 默认允许移动所有普通行。吸顶组头始终固定。
    public init(
        canMove: @escaping (Model) -> Bool = { _ in true },
        hapticsEnabled: Bool = true,
        onMove: @escaping ([Model]) -> Void
    ) {
        self.canMove = canMove
        self.hapticsEnabled = hapticsEnabled
        self.onMove = onMove
    }
}

/// 拖动时保留原始索引，只在视觉上为拖动行腾出空位。
struct ListReorderGap {
    let source: Int
    let height: CGFloat
    private(set) var destination: Int

    init(source: Int, height: CGFloat) {
        self.source = source
        self.height = height
        destination = source
    }

    // 向下移动时，被越过的最后一行已向上让位，空位结束于它原来的底边。
    func top(in target: CGRect) -> CGFloat {
        destination > source ? target.maxY - height : target.minY
    }

    func offset(at index: Int) -> CGFloat {
        if source < index && index <= destination { return -height }
        if destination <= index && index < source { return height }
        return 0
    }

    // 空位旁边的行可能已经让位。反向拖动时要从原始索引取出同一行。
    func neighbor(below: Bool) -> Int {
        if below { return destination < source ? destination : destination + 1 }
        return destination > source ? destination : destination - 1
    }

    /// 用拖动方向上的前沿判断是否越过相邻行中线，兼容不同高度的行。
    mutating func update(
        center: CGFloat, frame: (Int) -> CGRect?, canMove: (Int) -> Bool
    ) {
        // 在同一帧内允许连续越过多行。中线两侧留出容差，避免手指微动导致反复换位。
        for below in [true, false] {
            let edge = center + (below ? height : -height) / 2
            while true {
                let index = neighbor(below: below)
                guard let rect = frame(index) else { break }
                let middle = rect.midY + offset(at: index)
                guard below ? edge > middle + 2 : edge < middle - 2, canMove(index)
                else { break }
                destination += below ? 1 : -1
            }
        }
    }
}

/// 用列表坐标记录松手位置和空位，供事务完成后衔接动画。
struct ListReorderDrop {
    let top: CGFloat
    let previewCenter: CGFloat
}

/// 高层列表只在松手时提交一次事务。拖动期间仅调整已加载行的呈现位置。
@MainActor
final class ListReorderCoordinator: NSObject, UIGestureRecognizerDelegate {
    private weak var list: HYListViewNode?
    private weak var swipe: ListSwipeCoordinator?
    private let canMove: (Int) -> Bool
    private let commit: (Int, Int, ListReorderDrop) -> Void
    private let selection: UISelectionFeedbackGenerator?
    private let press = UILongPressGestureRecognizer()
    private var gap: ListReorderGap?
    private var preview: UIView?
    private var grabOffset: CGFloat = 0
    private var scrollLink: HYSharedDisplayLinkDriver.Link?
    private var speed: CGFloat = 0
    private static let shiftKey = "HYListReorder.shift"

    init(
        list: HYListViewNode, swipe: ListSwipeCoordinator?, hapticsEnabled: Bool,
        canMove: @escaping (Int) -> Bool, commit: @escaping (Int, Int, ListReorderDrop) -> Void
    ) {
        self.list = list
        self.swipe = swipe
        self.canMove = canMove
        self.commit = commit
        selection = hapticsEnabled ? UISelectionFeedbackGenerator() : nil
        super.init()
        press.minimumPressDuration = 0.4
        press.delegate = self
        press.addTarget(self, action: #selector(handlePress))
        list.view.addGestureRecognizer(press)
    }

    func detach() {
        cancel()
        press.view?.removeGestureRecognizer(press)
    }

    func cancel() {
        if gap != nil { finish(commitMove: false) }
        // 外部快照可能在长按计时期间替换了手指下方的行。
        press.isEnabled = false
        press.isEnabled = true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch)
        -> Bool
    {
        var view = touch.view
        while let child = view, child !== press.view {
            if child is UIScrollView || child is UISlider || child is UISwitch
                || child is UITextField
            {
                return false
            }
            view = child.superview
        }
        return true
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let list, !list.isTracking, swipe?.hasActiveSwipe != true else { return false }
        let point = gestureRecognizer.location(in: list.view)
        var covered = false
        list.forEachItemHeaderNode { header in
            if header.frame.contains(point) { covered = true }
        }
        guard !covered, let index = list.itemIndexAtPoint(point) else { return false }
        return canMove(index) && (canMove(index - 1) || canMove(index + 1))
    }

    @objc private func handlePress() {
        let point = press.location(in: press.view)
        switch press.state {
        case .began:
            begin(at: point)
        case .changed:
            move(to: point.y)
        case .ended:
            move(to: point.y)
            finish(commitMove: true)
        case .cancelled, .failed:
            finish(commitMove: false)
        default:
            break
        }
    }

    private func begin(at point: CGPoint) {
        guard let list, let index = list.itemIndexAtPoint(point),
            let node = list.itemNodeAtIndex(index), let snapshot = node.snapshotForReordering()
        else { return }
        list.stopScrolling()
        let frame = node.apparentFrame
        gap = ListReorderGap(source: index, height: frame.height)
        grabOffset = frame.midY - point.y
        let card = UIView(frame: frame)
        card.isUserInteractionEnabled = false
        card.accessibilityElementsHidden = true
        card.backgroundColor = list.view.backgroundColor ?? .systemBackground
        card.layer.shadowPath = UIBezierPath(rect: card.bounds).cgPath
        card.layer.shadowRadius = 9
        card.layer.shadowOffset = CGSize(width: 0, height: 3)
        snapshot.frame = card.bounds
        card.addSubview(snapshot)
        list.view.addSubview(card)
        preview = card
        node.isHidden = true
        if !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.18) {
                card.transform = CGAffineTransform(scaleX: 0.98, y: 0.98)
                card.layer.shadowOpacity = 0.22
            }
        }
        if let selection {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            selection.prepare()
        }
    }

    private func move(to y: CGFloat) {
        guard let list, let preview else { return }
        let height = list.view.bounds.height
        preview.center.y = min(height, max(0, y + grabOffset))
        updateGap()
        let edge = min(64, height / 4)
        guard edge > 0 else { return }
        let penetration = max(0, y - height + edge) - max(0, edge - y)
        let fraction = min(1, abs(penetration) / edge)
        speed = (penetration < 0 ? -1 : 1) * 520 * fraction * fraction
        if speed == 0 {
            stopScrolling()
        } else if scrollLink == nil {
            scrollLink = HYSharedDisplayLinkDriver.shared.add(framesPerSecond: .max) {
                [weak self] duration in self?.scroll(duration: duration)
            }
        }
    }

    private func scroll(duration: CGFloat) {
        guard let list, let gap, canMove(gap.neighbor(below: speed > 0)),
            list.scrollForReordering(speed * min(duration, 1 / 30))
        else {
            stopScrolling()
            return
        }
        updateGap(scrolled: true)
    }

    private func stopScrolling() {
        scrollLink?.invalidate()
        scrollLink = nil
    }

    private func updateGap(scrolled: Bool = false) {
        guard let list, let preview, var gap else { return }
        let previous = gap.destination
        gap.update(
            center: preview.center.y, frame: { list.itemNodeAtIndex($0)?.apparentFrame },
            canMove: canMove)
        // 遇到锁定行时限制预览，避免手指已经越界却看起来仍能落在另一侧。
        if let target = list.itemNodeAtIndex(gap.destination) {
            let center = gap.top(in: target.apparentFrame) + gap.height / 2
            let below = preview.center.y > center
            if !canMove(gap.neighbor(below: below)) {
                preview.center.y = center
            }
        }
        guard scrolled || previous != gap.destination else { return }
        self.gap = gap
        if previous != gap.destination {
            selection?.selectionChanged()
            selection?.prepare()
        }
        // 自动滚动会换入新节点，源行离开再返回时仍要隐藏。
        if list.view.subviews.last !== preview { list.view.bringSubviewToFront(preview) }
        list.forEachItemNode { node in
            guard let row = node as? HYListViewItemNode, let index = row.index else { return }
            if index == gap.source { row.isHidden = true }
            self.shift(row.layer, by: gap.offset(at: index))
        }
    }

    // 只改变呈现层，列表仍用真实 frame 计算可见范围与预加载。反向时从屏幕上的位置接续。
    private func shift(_ layer: CALayer, by offset: CGFloat) {
        let current = layer.animation(forKey: Self.shiftKey) as? CABasicAnimation
        guard (current?.toValue as? CGFloat ?? 0) != offset else { return }
        let animation = CABasicAnimation(keyPath: "position.y")
        animation.isAdditive = true
        animation.fromValue =
            (layer.presentation()?.position.y ?? layer.position.y) - layer.position.y
        animation.toValue = offset
        animation.duration = UIAccessibility.isReduceMotionEnabled ? 0 : 0.2
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        animation.isRemovedOnCompletion = offset == 0
        animation.fillMode = .forwards
        layer.add(animation, forKey: Self.shiftKey)
    }

    private func finish(commitMove: Bool) {
        stopScrolling()
        guard let list, let gap, let preview else { return }
        self.gap = nil
        self.preview = nil
        preview.removeFromSuperview()
        list.forEachItemNode { node in
            node.layer.removeAnimation(forKey: Self.shiftKey)
            if (node as? HYListViewItemNode)?.index == gap.source { node.isHidden = false }
        }
        guard commitMove, let row = list.itemNodeAtIndex(gap.destination) else { return }
        if gap.destination == gap.source {
            Self.settle(row, from: preview.center.y)
        } else {
            let drop = ListReorderDrop(
                top: gap.top(in: row.apparentFrame), previewCenter: preview.center.y)
            commit(gap.source, gap.destination, drop)
        }
    }

    static func settle(_ row: HYListViewItemNode, from center: CGFloat) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let settle = CASpringAnimation(keyPath: "position.y")
        settle.isAdditive = true
        settle.fromValue = center - row.apparentFrame.midY
        settle.toValue = 0
        settle.damping = 24
        settle.stiffness = 260
        settle.duration = settle.settlingDuration
        row.layer.add(settle, forKey: "HYListReorder.settle")
    }
}
