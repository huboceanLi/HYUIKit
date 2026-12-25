import UIKit

/// 一个方向复用一个指示器。只调整滚动边界，不向虚拟列表插入占位行。
@MainActor
final class ScrollRefreshPresentation {
    let config: HYScrollRefresh
    let edge: ScrollRefreshEdge
    private weak var host: UIView?
    private weak var reservedScroller: UIScrollView?
    private var originalInset: CGFloat = 0
    private lazy var viewport: UIView = {
        let view = UIView()
        view.clipsToBounds = true
        view.isUserInteractionEnabled = false
        return view
    }()
    private var indicator: (any HYScrollRefreshIndicator)?
    private var dismissal: DispatchWorkItem?
    private var state = HYScrollRefreshState.idle
    private var top: CGFloat = 0

    init(_ config: HYScrollRefresh, edge: ScrollRefreshEdge, host: UIView) {
        self.config = config
        self.edge = edge
        self.host = host
    }

    private var height: CGFloat {
        min(config.height, max(0, (host?.bounds.height ?? 0) - top))
    }

    func targetOffset(in scroll: UIScrollView) -> CGFloat {
        let insets = scroll.contentInset
        let extra = reservedScroller == nil ? height : 0
        if edge == .top { return -insets.top - extra }
        // 短列表优先使用末行下方已有的空白。
        return max(0, scroll.contentSize.height - scroll.bounds.height + insets.bottom + extra)
    }

    func reserveSpace(in scroll: UIScrollView, reveal: Bool) {
        originalInset = edge == .top ? scroll.contentInset.top : scroll.contentInset.bottom
        reservedScroller = scroll
        updateInset(in: scroll, value: originalInset + height)
        guard reveal else { return }
        // 已经拉过停留点时交给系统回弹。自定义高度大于触发距离时需补足剩余距离。
        let offset = scroll.contentOffset.y
        let target = targetOffset(in: scroll)
        let beyond = edge == .top ? offset < target : offset > target
        if !scroll.isDecelerating || !beyond { move(scroll, to: target) }
    }

    func alignToEdge() {
        guard let scroll = reservedScroller, !scroll.isDragging else { return }
        move(scroll, to: targetOffset(in: scroll))
    }

    func releaseSpace() {
        guard let scroll = reservedScroller else { return }
        reservedScroller = nil
        let offset = scroll.contentOffset.y
        let limit = max(0, scroll.contentSize.height - scroll.bounds.height + originalInset)
        let target = edge == .top ? max(offset, -originalInset) : min(offset, limit)
        // 用户可能早已滚到其他行，或者正在反向下拉。只收回本方向仍露出的空间。
        if target != offset, !scroll.isDragging {
            move(scroll, to: target)
        }
        updateInset(in: scroll, value: originalInset)
    }

    private func updateInset(in scroll: UIScrollView, value: CGFloat) {
        var insets = scroll.contentInset
        if edge == .top {
            insets.top = value
        } else {
            insets.bottom = value
        }
        if scroll.contentInset != insets { scroll.contentInset = insets }
    }

    private func move(_ scroll: UIScrollView, to y: CGFloat) {
        guard scroll.contentOffset.y != y else { return }
        let animated = scroll.window != nil && !UIAccessibility.isReduceMotionEnabled
        UIView.animate(
            withDuration: animated ? 0.25 : 0, delay: 0,
            options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut]
        ) {
            scroll.contentOffset.y = y
        }
    }

    func layout(top: CGFloat) {
        self.top = top
        guard let host, let indicator, !indicator.isHidden else { return }
        let height = self.height
        var visible = height
        if let scroll = reservedScroller {
            updateInset(in: scroll, value: originalInset + height)
            let gap =
                edge == .top
                ? -scroll.contentOffset.y
                : scroll.bounds.height + scroll.contentOffset.y - scroll.contentSize.height
            visible = min(height, max(0, gap))
        }
        // 滚离边缘时裁掉指示器，保持自定义视图的尺寸，避免遮住正在阅读的行。
        let y = edge == .top ? top : host.bounds.height - visible
        let clip = CGRect(x: 0, y: y, width: host.bounds.width, height: visible)
        if viewport.frame != clip {
            viewport.frame = clip
            viewport.bounds.origin = clip.origin
        }
        let origin = edge == .top ? clip.maxY - height : clip.minY
        let frame = CGRect(x: 0, y: origin, width: host.bounds.width, height: height)
        if indicator.frame != frame { indicator.frame = frame }
    }

    func finishIfLoading(_ result: HYScrollRefreshResult) {
        if state == .loading { show(.finished(result)) }
    }

    func show(_ next: HYScrollRefreshState) {
        guard let host, state != next else { return }
        dismissal?.cancel()
        dismissal = nil
        let wasLoading = state == .loading
        state = next
        if next == .idle {
            indicator?.isHidden = true
            indicator?.update(next)
            return
        }
        if indicator == nil {
            let view = config.makeIndicator?() ?? ScrollRefreshSpinner(edge: edge)
            view.isHidden = true
            view.isUserInteractionEnabled = false
            host.addSubview(viewport)
            viewport.addSubview(view)
            indicator = view
        }
        guard let indicator else { return }
        // 指示器已随滚动离开视口时，仍交付结束状态，但不在当前行上闪现结果。
        viewport.isHidden = wasLoading && viewport.bounds.height == 0
        if indicator.isHidden || indicator.frame.isEmpty || next == .loading {
            indicator.isHidden = false
            host.bringSubviewToFront(viewport)
        }
        layout(top: top)
        if case .finished = next {
            let work = DispatchWorkItem { [weak self] in self?.show(.idle) }
            dismissal = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.65, execute: work)
        }
        indicator.update(next)
    }

    func detach() {
        show(.idle)
        guard let indicator else { return }
        indicator.removeFromSuperview()
        viewport.removeFromSuperview()
        host = nil
    }
}

private final class ScrollRefreshSpinner: UIView, HYScrollRefreshIndicator {
    private let badge = UIView()
    private let icon = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let pullIcon: UIImage?
    private let releaseIcon: UIImage?

    init(edge: ScrollRefreshEdge) {
        pullIcon = UIImage(systemName: edge == .top ? "arrow.down" : "arrow.up")
        releaseIcon = UIImage(systemName: edge == .top ? "arrow.up" : "arrow.down")
        super.init(frame: .zero)
        badge.backgroundColor = .secondarySystemBackground
        icon.contentMode = .center
        addSubview(badge)
        badge.addSubview(icon)
        badge.addSubview(spinner)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(36, bounds.width, bounds.height)
        badge.bounds.size = CGSize(width: side, height: side)
        badge.center = CGPoint(x: bounds.midX, y: bounds.midY)
        badge.layer.cornerRadius = side / 2
        icon.frame = badge.bounds
        spinner.center = CGPoint(x: side / 2, y: side / 2)
    }

    func update(_ state: HYScrollRefreshState) {
        if case .pulling(let progress) = state {
            if icon.image !== pullIcon { icon.image = pullIcon }
            badge.alpha = progress
            return
        }
        badge.alpha = 1
        spinner.stopAnimating()
        switch state {
        case .idle, .pulling: icon.image = nil
        case .ready: icon.image = releaseIcon
        case .loading:
            icon.image = nil
            spinner.startAnimating()
        case .finished(.success): icon.image = UIImage(systemName: "checkmark")
        case .finished(.failure): icon.image = UIImage(systemName: "exclamationmark.triangle")
        case .finished(.noMoreData): icon.image = UIImage(systemName: "minus")
        }
    }
}
