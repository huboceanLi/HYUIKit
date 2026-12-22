import UIKit

/// 一个方向只创建一个视图。浮在列表边缘，不修改虚拟列表的滚动范围和行索引。
@MainActor
final class ListRefreshPresentation {
    let config: HYListRefresh
    let edge: ListRefreshEdge
    private weak var host: UIView?
    private var indicator: (any HYListRefreshIndicator)?
    private var dismissal: DispatchWorkItem?
    private var state = HYListRefreshState.idle
    private var top: CGFloat = 0

    init(_ config: HYListRefresh, edge: ListRefreshEdge, host: UIView) {
        self.config = config
        self.edge = edge
        self.host = host
    }

    func layout(top: CGFloat) {
        self.top = top
        guard let host, let indicator, !indicator.isHidden else { return }
        let height = min(config.height, max(0, host.bounds.height - top))
        let y = edge == .top ? top : host.bounds.height - height
        let frame = CGRect(x: 0, y: y, width: host.bounds.width, height: height)
        if indicator.frame != frame { indicator.frame = frame }
    }

    func finishIfLoading(_ result: HYListRefreshResult) {
        if state == .loading { show(.finished(result)) }
    }

    func show(_ next: HYListRefreshState) {
        guard let host, state != next else { return }
        dismissal?.cancel()
        dismissal = nil
        state = next
        if next == .idle {
            indicator?.isHidden = true
            indicator?.update(next)
            return
        }
        if indicator == nil {
            let view = config.makeIndicator?() ?? ListRefreshSpinner(edge: edge)
            view.isHidden = true
            view.isUserInteractionEnabled = false
            host.addSubview(view)
            indicator = view
        }
        guard let indicator else { return }
        if indicator.isHidden || indicator.frame.isEmpty {
            indicator.isHidden = false
            host.bringSubviewToFront(indicator)
            layout(top: top)
        }
        if case .finished = next {
            let work = DispatchWorkItem { [weak self] in self?.show(.idle) }
            dismissal = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.65, execute: work)
        }
        indicator.update(next)
    }

    func detach() {
        show(.idle)
        indicator?.removeFromSuperview()
        host = nil
    }
}

private final class ListRefreshSpinner: UIView, HYListRefreshIndicator {
    private let badge = UIView()
    private let icon = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let pullIcon: UIImage?
    private let releaseIcon: UIImage?

    init(edge: ListRefreshEdge) {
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

    func update(_ state: HYListRefreshState) {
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
