import HYAsyncDisplayKit
import UIKit

/// 纵向列表的长按排序规则。回调由列表持有，引用宿主时注意避免循环引用。
public struct HYListReordering<Model> {
    /// 允许拖动的行。返回 false 的行保持原位，两侧的行不能越过它。
    public var canMove: (Model) -> Bool

    /// 提起行及切换落点时使用系统触觉反馈。默认开启，实际效果取决于设备和系统设置。
    public var hapticsEnabled: Bool

    /// 顺序实际改变后在主线程回调一次，参数为更新后的完整模型数组。分组模式默认只通知二维位置。
    public var onMove: ([Model]) -> Void

    private(set) var sections: (isHeader: (Model) -> Bool, move: (IndexPath, IndexPath) -> Void)?

    /// 默认允许移动所有普通行。单列表模式下吸顶组头始终固定。
    public init(
        canMove: @escaping (Model) -> Bool = { _ in true },
        hapticsEnabled: Bool = true,
        onMove: @escaping ([Model]) -> Void
    ) {
        self.canMove = canMove
        self.hapticsEnabled = hapticsEnabled
        self.onMove = onMove
    }

    /// 按组和行排序。每组以一个组头模型开始，空组也要保留组头。
    ///
    /// 组头可以被越过，但不能被提起。canMove 只判断普通行，锁定行仍不可跨越。
    /// onMove 提供移动前的源位置和移动后的目标位置，section 和 row 均从 0 开始，不计组头。
    public static func grouped(
        isHeader: @escaping (Model) -> Bool,
        canMove: @escaping (Model) -> Bool = { _ in true },
        hapticsEnabled: Bool = true,
        onMove: @escaping (IndexPath, IndexPath) -> Void
    ) -> Self {
        var rules = Self(canMove: canMove, hapticsEnabled: hapticsEnabled, onMove: { _ in })
        rules.sections = (isHeader, onMove)
        return rules
    }
}

/// 仅在提交移动时换算二维下标，拖动过程中不扫描整个快照。
struct ListReorderSections {
    private let headers: [Int]
    private let count: Int

    init<Model>(_ models: [Model], isHeader: (Model) -> Bool) {
        headers = models.indices.filter { isHeader(models[$0]) }
        count = models.count
    }

    func index(of path: IndexPath, removing source: IndexPath? = nil) -> Int? {
        guard headers.first == 0, path.count == 2, headers.indices.contains(path.section),
            path.row >= 0
        else {
            return nil
        }
        let start = headers[path.section] + 1
        let end = path.section + 1 < headers.count ? headers[path.section + 1] : count
        let canAppend = source != nil && source?.section != path.section
        guard path.row < end - start || (canAppend && path.row == end - start) else { return nil }
        // 跨组向下移动时，先移除源行会让目标组头提前一位。
        let shift = (source?.section ?? path.section) < path.section ? 1 : 0
        return start + path.row - shift
    }

    func positions(from source: Int, to destination: Int) -> (IndexPath, IndexPath)? {
        // 组头按原顺序保留。移除源行后，它下方的组头都会提前一位。
        func headerAfterRemoval(_ index: Int) -> Int {
            index > source ? index - 1 : index
        }
        guard headers.first == 0, let from = headers.lastIndex(where: { $0 < source }),
            let to = headers.lastIndex(where: { headerAfterRemoval($0) < destination })
        else { return nil }
        let start = IndexPath(row: source - headers[from] - 1, section: from)
        let end = IndexPath(row: destination - headerAfterRemoval(headers[to]) - 1, section: to)
        return (start, end)
    }
}

enum ListReorderRole {
    case fixed
    case sectionHeader
    case item
}

/// 手指决定滚速，整行高度决定预览边界。预览贴边后手指仍能继续加速。
struct ListReorderViewport {
    let height: CGFloat
    let rowHeight: CGFloat

    var scale: CGFloat { min(1, height / max(1, rowHeight)) }

    func center(for requested: CGFloat) -> CGFloat {
        let limit = min(height / 2, rowHeight / 2 + 6)
        return min(height - limit, max(limit, requested))
    }

    func speed(at finger: CGFloat) -> CGFloat {
        let edge = min(64, height / 4)
        guard edge > 0 else { return 0 }
        let distance = max(0, finger - height + edge) - max(0, edge - finger)
        let fraction = min(1, abs(distance) / edge)
        return (distance < 0 ? -1 : 1) * 520 * fraction * fraction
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
    private let role: (Int) -> ListReorderRole
    private let commit: (Int, Int, ListReorderDrop) -> Void
    private let selection: UISelectionFeedbackGenerator?
    private let press = UILongPressGestureRecognizer()
    private var gap: ListReorderGap?
    var isMoving: Bool { gap != nil }
    var onFinish: (() -> Void)?
    private var preview: UIView?
    private var grabOffset: CGFloat = 0
    private var scrollLink: HYSharedDisplayLinkDriver.Link?
    private var fingerY: CGFloat = 0
    private static let shiftKey = "HYListReorder.shift"

    init(
        list: HYListViewNode, swipe: ListSwipeCoordinator?, hapticsEnabled: Bool,
        role: @escaping (Int) -> ListReorderRole,
        commit: @escaping (Int, Int, ListReorderDrop) -> Void
    ) {
        self.list = list
        self.swipe = swipe
        self.role = role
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
        return role(index) == .item && (canCross(index - 1) || canCross(index + 1))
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
        fingerY = point.y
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
        let viewport = ListReorderViewport(height: list.view.bounds.height, rowHeight: frame.height)
        let scale = viewport.scale
        card.transform = CGAffineTransform(scaleX: scale, y: scale)
        card.center.y = viewport.center(for: frame.midY)
        preview = card
        node.isHidden = true
        if !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.18) {
                card.transform = CGAffineTransform(scaleX: scale * 0.98, y: scale * 0.98)
                card.layer.shadowOpacity = 0.22
            }
        }
        if let selection {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            selection.prepare()
        }
    }

    private func canCross(_ index: Int) -> Bool { role(index) != .fixed }

    private var viewport: ListReorderViewport {
        ListReorderViewport(height: list?.view.bounds.height ?? 0, rowHeight: gap?.height ?? 0)
    }

    private func move(to y: CGFloat) {
        guard gap != nil else { return }
        fingerY = y
        updateGap()
        if viewport.speed(at: y) == 0 {
            stopScrolling()
        } else if scrollLink == nil {
            scrollLink = HYSharedDisplayLinkDriver.shared.add(framesPerSecond: .max) {
                [weak self] duration in self?.scroll(duration: duration)
            }
        }
    }

    private func scroll(duration: CGFloat) {
        guard let list, let gap else { return }
        var distance = viewport.speed(at: fingerY) * min(duration, 1 / 30)
        // 到达分区尽头仍可能只露出半行，继续滚到空位完整可见再停止。
        if !canCross(gap.neighbor(below: distance > 0)),
            let target = list.itemNodeAtIndex(gap.destination)
        {
            let top = gap.top(in: target.apparentFrame)
            if distance > 0 {
                distance = min(distance, max(0, top + gap.height - viewport.height))
            } else {
                var visibleTop: CGFloat = 0
                list.forEachItemHeaderNode { header in
                    if header.frame.minY <= 0 { visibleTop = max(visibleTop, header.frame.maxY) }
                }
                distance = max(distance, min(0, top - visibleTop))
            }
        }
        guard abs(distance) > 0.001, list.scrollForReordering(distance) else {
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
        let viewport = self.viewport
        // 起拖行可能只露出一小部分。视觉上的回收不能让静止的手指触发换位。
        let requested = fingerY + grabOffset
        var center = viewport.center(for: requested)
        var logicalCenter = center
        if requested != center, let original = list.itemNodeAtIndex(gap.source)?.apparentFrame.midY
        {
            if original < center { logicalCenter = max(original, min(requested, center)) }
            if original > center { logicalCenter = min(original, max(requested, center)) }
        }
        gap.update(
            center: logicalCenter, frame: { list.itemNodeAtIndex($0)?.apparentFrame },
            canMove: canCross)
        // 遇到锁定行时限制预览，避免手指已经越界却看起来仍能落在另一侧。
        if let target = list.itemNodeAtIndex(gap.destination) {
            let slot = gap.top(in: target.apparentFrame) + gap.height / 2
            if !canCross(gap.neighbor(below: center > slot)) {
                center = viewport.center(for: slot)
            }
        }
        preview.center.y = center
        guard scrolled || previous != gap.destination else { return }
        self.gap = gap
        if previous != gap.destination {
            selection?.selectionChanged()
            selection?.prepare()
        }
        if list.view.subviews.last !== preview { list.view.bringSubviewToFront(preview) }
        applyOffsets(for: gap, in: list)
    }

    // 自动滚动会换入新节点，源行离开再返回时仍要隐藏。
    private func applyOffsets(for gap: ListReorderGap, in list: HYListViewNode) {
        // 行顶和前一组底部分别计算，按点对齐以容纳浮点舍入误差。
        var headerOffsets: [CGFloat: CGFloat] = [:]
        list.forEachItemNode { node in
            guard let row = node as? HYListViewItemNode, let index = row.index else { return }
            if index == gap.source { row.isHidden = true }
            let offset = gap.offset(at: index)
            if offset != 0, row.headers() != nil, self.role(index) == .sectionHeader {
                headerOffsets[row.apparentFrame.minY.rounded()] = offset
            }
            self.shift(row.layer, by: offset)
        }
        // 吸顶组头由独立节点绘制。按让位后的组起点和下一组起点重新限制吸顶位置。
        list.forEachItemHeaderNode { header in
            guard let bottom = header.naturalOriginY else { return }
            let top = header.frame.minY - header.internalStickLocationDistance
            let start = top + (headerOffsets[top.rounded()] ?? 0)
            let end = bottom + (headerOffsets[bottom.rounded()] ?? 0)
            let y = min(max(0, start), end - header.frame.height)
            self.shift(header.layer, by: y - header.frame.minY)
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
        defer { onFinish?() }
        self.preview = nil
        preview.removeFromSuperview()
        list.forEachItemNode { node in
            node.layer.removeAnimation(forKey: Self.shiftKey)
            if (node as? HYListViewItemNode)?.index == gap.source { node.isHidden = false }
        }
        list.forEachItemHeaderNode { $0.layer.removeAnimation(forKey: Self.shiftKey) }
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
