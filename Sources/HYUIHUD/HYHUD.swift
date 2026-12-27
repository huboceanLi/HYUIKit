import HYUIDesign
import UIKit

/// 每次展示返回独立句柄。宿主弱引用，丢弃句柄不会提前关闭正在执行的任务。
@MainActor public final class HYHUD {
    /// 从请求开始计时，单位为秒。非有限值和负数按零处理。
    public struct Configuration {
        /// 短任务在延迟内结束不会闪现。
        public var delay: TimeInterval
        /// 已经显示的任务至少保留该时长。超时和立即关闭优先。
        public var minimumDuration: TimeInterval
        /// 自动清理时间，nil 表示由调用方关闭。
        public var timeout: TimeInterval?
        /// 为 true 时在当前容器中拦截触摸，其他窗口不受影响。
        public var blocksInteraction: Bool
        /// 提示文字随当前任务分别设置，不影响同一窗口里的其他任务。
        public var adjustsLineHeightForContent: Bool

        public init(
            delay: TimeInterval = 0, minimumDuration: TimeInterval = 0,
            timeout: TimeInterval? = 30, blocksInteraction: Bool = true, adjustsLineHeightForContent: Bool = true
        ) {
            self.delay = delay
            self.minimumDuration = minimumDuration
            self.timeout = timeout
            self.blocksInteraction = blocksInteraction
            self.adjustsLineHeightForContent = adjustsLineHeightForContent
        }
    }

    /// 文案可以在显示过程中更新，nil 隐藏文案。
    public var message: String? {
        didSet { surface?.refresh() }
    }

    private weak var surface: HUDSurface?
    fileprivate let configuration: Configuration
    fileprivate let content: UIView?
    fileprivate var ready = false
    fileprivate var shownAt: TimeInterval?
    private var closing = false
    private var jobs: [DispatchWorkItem] = []

    private init(message: String?, configuration: Configuration, content: UIView?) {
        self.message = message
        self.configuration = configuration
        self.content = content
    }

    /// 同一容器只创建一个浮层，显示最近就绪的任务。关闭后恢复仍在进行的上一个任务。
    /// 自定义 content 替代系统指示器，使用 sizeThatFits 提供尺寸，内部布局由业务控制。
    @discardableResult public static func show(
        in host: UIView, message: String? = nil,
        configuration: Configuration = .init(), content: UIView? = nil
    ) -> HYHUD {
        let layer =
            host.subviews.compactMap { $0 as? HUDSurface }.first ?? HUDSurface(frame: host.bounds)
        if layer.superview == nil { host.addSubview(layer) }
        host.bringSubviewToFront(layer)
        let safeContent: UIView? = content.flatMap { layer.isDescendant(of: $0) ? nil : $0 }
        let handle = HYHUD(message: message, configuration: configuration, content: safeContent)
        handle.surface = layer
        layer.handles.append(handle)
        if let timeout = configuration.timeout {
            handle.schedule(after: timeout) { $0.remove() }
        }
        guard handle.surface != nil else { return handle }
        handle.schedule(after: configuration.delay) { hud in
            hud.ready = true
            hud.surface?.refresh()
        }
        return handle
    }

    /// 只关闭自己的请求。可重复调用；立即关闭可以跳过已安排的最短展示时间。
    public func dismiss(immediately: Bool = false) {
        guard surface != nil else { return }
        if immediately {
            remove()
            return
        }
        guard !closing else { return }
        closing = true
        guard let shownAt else {
            remove()
            return
        }
        let elapsed = ProcessInfo.processInfo.systemUptime - shownAt
        schedule(after: configuration.minimumDuration - elapsed) { $0.remove() }
    }

    private func schedule(after seconds: TimeInterval, action: @escaping @MainActor (HYHUD) -> Void)
    {
        guard seconds.isFinite, seconds > 0 else {
            action(self)
            return
        }
        let job = DispatchWorkItem { [weak self] in
            guard let self, self.surface != nil else { return }
            action(self)
        }
        jobs.append(job)
        DispatchQueue.main.asyncAfter(deadline: .now() + min(seconds, 31_536_000), execute: job)
    }

    private func remove() {
        for job in jobs { job.cancel() }
        jobs.removeAll()
        let old = surface
        surface = nil
        old?.handles.removeAll { $0 === self }
        old?.refresh()
    }

    deinit { for job in jobs { job.cancel() } }
}

private final class HUDSurface: UIView {
    var handles: [HYHUD] = []
    private let card = UIView()
    private let label = HYAdaptiveLabel()
    private let spinner = UIActivityIndicatorView(style: .large)
    private weak var indicator: UIView?

    override init(frame: CGRect) {
        super.init(frame: frame)
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        isHidden = true
        card.layer.cornerRadius = 16
        card.clipsToBounds = true
        label.textAlignment = .center
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        addSubview(card)
        card.addSubview(label)
        hyDesignSource().bind(self, key: "HYHUD") { view, snapshot, _ in
            view.card.backgroundColor = snapshot.design.color(.canvas)
            view.spinner.color = snapshot.design.color(.primary)
            view.spinner.accessibilityLabel = snapshot.text("hy.status.loading")
            view.label.textColor = snapshot.design.color(.textPrimary)
            view.label.font = snapshot.design.font(HYFont.size(15).medium)
            view.setNeedsLayout()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func refresh() {
        guard let current = handles.last(where: { $0.ready }) else {
            isHidden = true
            spinner.stopAnimating()
            if indicator?.superview === card { indicator?.removeFromSuperview() }
            indicator = nil
            if handles.isEmpty { removeFromSuperview() }
            return
        }
        if current.shownAt == nil { current.shownAt = ProcessInfo.processInfo.systemUptime }
        isHidden = false
        // 后来的非阻塞任务不能放开仍处于阻塞状态的前一个任务。
        isUserInteractionEnabled = handles.contains {
            $0.ready && $0.configuration.blocksInteraction
        }
        accessibilityViewIsModal = isUserInteractionEnabled
        backgroundColor = isUserInteractionEnabled ? UIColor.black.withAlphaComponent(0.14) : .clear
        label.adjustsLineHeightForContent = current.configuration.adjustsLineHeightForContent
        let next = current.content ?? spinner
        if indicator !== next || next.superview !== card {
            if indicator?.superview === card { indicator?.removeFromSuperview() }
            indicator = next
            card.addSubview(next)
        }
        if next === spinner { spinner.startAnimating() } else { spinner.stopAnimating() }
        label.text = current.message
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let indicator else { return }
        let area = bounds.inset(by: safeAreaInsets)
        let padding = min(16, min(area.width, area.height) / 4)
        let width = min(300, max(0, area.width - 2 * padding))
        let height = max(0, area.height - 2 * padding)
        let limit = CGSize(width: width, height: height)
        let fit = indicator.sizeThatFits(limit)
        let icon = CGSize(
            width: min(width, max(0, fit.width)), height: min(height, max(0, fit.height)))
        let text = label.sizeThatFits(limit)
        let gap = text.height == 0 ? 0 : min(10, height - icon.height)
        let textHeight = min(height - icon.height - gap, ceil(text.height))
        let w = min(width, max(44, icon.width, ceil(text.width))) + 2 * padding
        let h = icon.height + gap + textHeight + 2 * padding
        card.frame = CGRect(x: area.midX - w / 2, y: area.midY - h / 2, width: w, height: h)
        indicator.frame = CGRect(
            x: (w - icon.width) / 2, y: padding, width: icon.width, height: icon.height)
        label.frame = CGRect(
            x: padding, y: indicator.frame.maxY + gap, width: w - padding * 2, height: textHeight)
    }
}
