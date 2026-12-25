import HYAsyncDisplayKit
import UIKit

/// 一种网格内容的注册。请为每种样式创建一次，不同注册之间不会混用视图。
public final class HYGridItem<Model> {
    let registration: GridRegistration<Model, UIView>

    /// 创建时安装固定事件，清理时取消旧任务，配置时覆盖所有可变内容。
    public init<View: UIView>(
        makeView: @escaping () -> View, prepareForReuse: @escaping (View) -> Void = { _ in },
        configure: @escaping (View, Model) -> Void
    ) {
        registration = GridRegistration(
            make: makeView,
            clean: { if let view = $0 as? View { prepareForReuse(view) } },
            bind: { view, model in
                if let view = view as? View { configure(view, model) }
            })
    }
}

final class GridRegistration<Model, Content: UIView> {
    let make: () -> Content
    let clean: (Content) -> Void
    let bind: (Content, Model) -> Void

    init(
        make: @escaping () -> Content, clean: @escaping (Content) -> Void,
        bind: @escaping (Content, Model) -> Void
    ) {
        self.make = make
        self.clean = clean
        self.bind = bind
    }
}

/// 保留内容里的按钮和手势，编辑时由整个单元接管操作。
final class GridControl: UIView {
    let content: UIView
    private var mark: UIImageView?
    var editing = false
    private(set) var button: UIButton?
    var activate: (() -> Void)?

    init(_ content: UIView) {
        self.content = content
        super.init(frame: .zero)
        addSubview(content)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // 纯展示和自带控件的内容不需要额外的按钮、指针交互或无障碍元素。
    func actionButton() -> UIButton {
        if let button {
            button.isHidden = false
            return button
        }
        let action = UIButton(type: .custom)
        action.addTarget(self, action: #selector(performAction), for: .primaryActionTriggered)
        action.isPointerInteractionEnabled = true
        insertSubview(action, at: 0)
        button = action
        setNeedsLayout()
        return action
    }

    func clearAction() {
        guard let button else { return }
        activate = nil
        if button.isTracking { button.cancelTracking(with: nil) }
        button.isHidden = true
        accessibilityElements = nil
        showIndicator(nil)
    }

    @objc private func performAction() { activate?() }

    func showIndicator(_ image: UIImage?) {
        if let image {
            if mark == nil {
                let view = UIImageView()
                view.contentMode = .scaleAspectFit
                view.backgroundColor = .systemBackground
                addSubview(view)
                mark = view
            }
            mark?.image = image
            setNeedsLayout()
        }
        mark?.isHidden = image == nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        button?.frame = bounds
        content.frame = bounds
        guard let mark else { return }
        let side = min(24, bounds.width, bounds.height)
        let margin = min(5, bounds.width - side, bounds.height - side)
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        mark.frame = CGRect(
            x: rtl ? margin : bounds.width - side - margin, y: margin, width: side, height: side)
        mark.layer.cornerRadius = side / 2
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event) else { return nil }
        guard let button, !button.isHidden else { return hit }
        if editing { return button }
        var child: UIView? = hit
        while let view = child, view !== self {
            if view is UIControl || view.gestureRecognizers?.isEmpty == false { return hit }
            child = view.superview
        }
        return button
    }
}

/// 仅展示中的节点持有业务模型。复用时保留节点、宿主和内容视图。
@MainActor
final class GridTile<Model, Content: UIView> {
    let node = ASDisplayNode()
    let registration: GridRegistration<Model, Content>
    let content: Content
    let control: GridControl
    var model: Model?

    init(_ registration: GridRegistration<Model, Content>) {
        self.registration = registration
        content = registration.make()
        control = GridControl(content)
        node.setViewBlock { [control] in control }
    }
}

/// 单个网格的节点树。闲置池按注册隔离，总量受限，避免多种样式各自保留一屏。
@MainActor
final class GridNode<Model: Identifiable, Content: UIView> {
    typealias Tile = GridTile<Model, Content>
    let root = ASDisplayNode()
    let scroll = UIScrollView()
    var displayed: [Model.ID: Tile] = [:]
    private var idle: [Tile] = []
    private let limit: Int

    init(limit: Int) {
        self.limit = min(256, max(0, limit))
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.alwaysBounceVertical = true
        root.setViewBlock { [scroll] in scroll }
    }

    func obtain(_ registration: GridRegistration<Model, Content>) -> Tile {
        if let index = idle.lastIndex(where: { $0.registration === registration }) {
            let tile = idle.remove(at: index)
            tile.control.isHidden = false
            return tile
        }
        let tile = Tile(registration)
        root.addSubnode(tile.node)
        return tile
    }

    func retire(_ tile: Tile) {
        tile.model = nil
        tile.control.clearAction()
        tile.control.layer.removeAllAnimations()
        tile.control.alpha = 1
        tile.control.isHidden = true
        tile.registration.clean(tile.content)
        guard limit > 0 else {
            tile.node.removeFromSupernode()
            return
        }
        idle.append(tile)
    }

    // 同一帧内先退回再分配，允许大屏整页跳转时直接复用旧节点，帧结束后再限制闲置总数。
    func trimIdleNodes() {
        let excess = idle.count - limit
        guard excess > 0 else { return }
        for tile in idle.prefix(excess) { tile.node.removeFromSupernode() }
        idle.removeFirst(excess)
    }
}
