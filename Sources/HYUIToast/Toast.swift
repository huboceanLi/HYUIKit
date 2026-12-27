import UIKit
@_exported import HYUIDesign

/// 每个容器独立排队。页面、分栏或窗口由调用方指定，组件不会查找全局窗口。
@MainActor
public enum HYToast {
    /// 展示区域。默认贴近键盘或安全区底部。
    public enum Position { case top, center, bottom }

    /// 自动模式下，单条图文使用宽卡片，多条提示优先按内容宽度并排。
    public enum Width { case automatic, compact, full }

    /// 默认去重并排队。replace 会移除当前容器内所有可见和等待的提示。
    public enum Policy { case enqueue, replace }

    /// 内置图标使用独立资源包，加载失败时回退到系统符号。
    public enum Icon {
        case success, error, warning
        /// 使用调用方提供的静态图片。
        case image(UIImage)
        /// 安装 HYUIToast/Lottie 后加载指定 Bundle 中的 JSON，名称不带扩展名。未安装时回退到系统图标。
        case lottie(String, bundle: Bundle = .main)
        /// 首次展示时创建一个独立的 24 pt 装饰视图，不接收触摸。
        case custom(@MainActor () -> UIView)
    }

    /// 提示右侧的操作。仅点击时执行一次，超时或主动隐藏时不调用。
    public struct Action {
        let title: String
        let handler: @MainActor () -> Void

        /// 标题由宿主本地化。访问持有提示的页面时，请在闭包中弱引用页面。
        public init(_ title: String, handler: @escaping @MainActor () -> Void) {
            self.title = title
            self.handler = handler
        }
    }

    /// 保留早期四参数函数签名，供已保存方法引用的调用方继续使用。
    public static func show(_ message: String, in host: UIView, design: HYDesign, duration: TimeInterval?) {
        show(message, in: host, design: design, duration: duration, icon: nil)
    }

    /// 在指定容器内展示本地化提示。空白文案及尚未退出的重复文案会被忽略。
    /// - Parameters:
    ///   - design: 入队时保存的设计快照。
    ///   - duration: 真正可见后的停留秒数。0 表示常驻，0.5 至 30 以外的其他值沿用配置。
    ///   - icon: 左侧图标。省略时保留原有纯文字样式。
    ///   - position: 同一位置和底部参考线的消息可并排，不同位置按批次排队。
    ///   - bottomSpacing: 相对安全区、键盘或避让区域上沿的额外距离，无需重复加安全区。
    ///   - bottomGuide: 底部栏的布局参考区域，须属于 host 或其子视图。无效时使用默认区域。
    ///   - width: full 强制整行，compact 按内容收缩。
    ///   - policy: 默认排队，需立即替换时传入 replace。
    ///   - action: 右侧操作，仅按钮拦截触摸。
    public static func show(_ message: String, in host: UIView, design: HYDesign? = nil,
                            context: HYDesignContext? = nil, duration: TimeInterval? = nil, icon: Icon? = nil, position: Position = .bottom,
                            bottomSpacing: CGFloat = 20, bottomGuide: UILayoutGuide? = nil,
                            width: Width = .automatic, policy: Policy = .enqueue, action: Action? = nil,
                            adjustsLineHeightForContent: Bool = true) {
        guard !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let rail = host.subviews.compactMap { $0 as? ToastRail }.first ?? ToastRail(in: host)
        let guide = position == .bottom ? bottomGuide : nil
        let spacing = bottomSpacing.isFinite ? max(0, bottomSpacing) : 20
        let source = context ?? (design == nil ? rail.hyDesignSource(tracksHierarchy: false) : nil)
        let request = ToastRequest(message: message, design: source?.snapshot.design ?? design ?? .current,
                                   duration: duration, icon: icon,
                                   position: position, spacing: spacing, guide: guide,
                                   width: width, action: action, context: source,
                                   adjustsLineHeightForContent: adjustsLineHeightForContent)
        host.bringSubviewToFront(rail)
        rail.enqueue(request, policy: policy)
    }

    /// 带勾选动画的成功提示，使用当前容器的队列。
    public static func success(_ message: String, in host: UIView, design: HYDesign? = nil,
                            context: HYDesignContext? = nil, duration: TimeInterval? = nil,
                            adjustsLineHeightForContent: Bool = true) {
        show(message, in: host, design: design, context: context, duration: duration, icon: .success,
             adjustsLineHeightForContent: adjustsLineHeightForContent)
    }

    /// 错误提示，默认与警告使用相同的提示动画。
    public static func error(_ message: String, in host: UIView, design: HYDesign? = nil,
                            context: HYDesignContext? = nil, duration: TimeInterval? = nil,
                            adjustsLineHeightForContent: Bool = true) {
        show(message, in: host, design: design, context: context, duration: duration, icon: .error,
             adjustsLineHeightForContent: adjustsLineHeightForContent)
    }

    /// 带提示动画的警告。
    public static func warning(_ message: String, in host: UIView, design: HYDesign? = nil,
                            context: HYDesignContext? = nil, duration: TimeInterval? = nil,
                            adjustsLineHeightForContent: Bool = true) {
        show(message, in: host, design: design, context: context, duration: duration, icon: .warning,
             adjustsLineHeightForContent: adjustsLineHeightForContent)
    }

    /// 立即移除指定容器内的全部提示（含常驻和等待项），不影响其他容器。
    public static func hide(in host: UIView) {
        host.subviews.compactMap { $0 as? ToastRail }.forEach { $0.removeFromSuperview() }
    }
}

@MainActor
struct ToastRequest {
    let message: String
    let design: HYDesign
    let duration: TimeInterval?
    let icon: HYToast.Icon?
    let position: HYToast.Position
    let spacing: CGFloat
    weak var guide: UILayoutGuide?
    let width: HYToast.Width
    let action: HYToast.Action?
    var context: HYDesignContext? = nil
    var adjustsLineHeightForContent = true
}

/// 布局和定时由容器持有。等待项只保存请求，进入可见候选范围才创建卡片。
private final class ToastRail: UIView {
    private let area: HYContentArea
    private var requests: [ToastRequest] = []
    private var cards: [ToastCard] = []
    private weak var currentGuide: UILayoutGuide?
    private var guideLink: CADisplayLink?

    // 由显示链持有弱引用代理，窗口销毁时不会反向保留整个提示队列。
    @MainActor private final class GuideObserver: NSObject {
        weak var rail: ToastRail?

        @objc func tick(_ link: CADisplayLink) {
            guard let rail, rail.currentGuide?.owningView != nil else {
                link.invalidate()
                rail?.setGuide(nil)
                return
            }
            rail.updateFrame(in: rail.area.frame)
        }
    }

    init(in host: UIView) {
        area = HYContentArea(in: host, preferBottom: true)
        super.init(frame: .zero)
        host.addSubview(self)
        area.onLayout = { [weak self] rect in self?.updateFrame(in: rect) }
    }

    private func updateFrame(in area: CGRect) {
        var rect = area
        if let guide = currentGuide, let owner = guide.owningView, let host = superview,
            owner === host || owner.isDescendant(of: host)
        {
            let limit = owner.convert(guide.layoutFrame, to: host).minY
            rect.size.height = min(area.height, max(0, limit - area.minY))
        }
        if frame != rect { frame = rect }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        hyRefreshDesignContext()
    }

    override func willMove(toSuperview newSuperview: UIView?) {
        if newSuperview == nil {
            reset()
            area.removeFromSuperview()
        }
        super.willMove(toSuperview: newSuperview)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        hyRefreshDesignContext()
        if window == nil { cards.forEach { $0.suspend() } }
        updateGuideTracking()
        setNeedsLayout()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        setNeedsLayout()
    }

    // 透明区域和卡片正文均不阻挡底层页面的滚动、点击和手势。
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event), hit is UIButton else { return nil }
        return hit
    }

    private func reset() {
        cards.forEach { $0.removeFromSuperview() }
        cards.removeAll()
        requests.removeAll()
        setGuide(nil)
    }

    func enqueue(_ request: ToastRequest, policy: HYToast.Policy) {
        if policy == .replace { reset() }
        guard !requests.contains(where: { $0.message == request.message }) else { return }
        requests.append(request)
        refill()
    }

    private func setGuide(_ guide: UILayoutGuide?) {
        currentGuide = guide
        updateGuideTracking()
        area.setNeedsLayout()
    }

    // 外部布局参考可以独立移动，且没有布局回调。只在带参考的提示可见期间读取其位置。
    private func updateGuideTracking() {
        guard currentGuide != nil, window != nil else {
            guideLink?.invalidate()
            guideLink = nil
            return
        }
        guard guideLink == nil else { return }
        let observer = GuideObserver()
        observer.rail = self
        let link = CADisplayLink(target: observer, selector: #selector(GuideObserver.tick(_:)))
        link.add(to: .main, forMode: .common)
        guideLink = link
    }

    private func refill() {
        guard let first = requests.first else { removeFromSuperview(); return }
        let guide = first.guide.flatMap { guide -> UILayoutGuide? in
            guard let host = superview, let owner = guide.owningView,
                  owner === host || owner.isDescendant(of: host) else { return nil }
            return guide
        }
        setGuide(guide)
        while cards.count < requests.count {
            let next = requests[cards.count]
            guard cards.count < (next.context?.snapshot.design ?? next.design).components.toast.maxCount,
                  next.position == first.position, next.guide === first.guide else { break }
            let card = ToastCard(request: next)
            card.onDismiss = { [weak self, weak card] in
                guard let self, let card, let index = self.cards.firstIndex(of: card) else { return }
                self.cards.remove(at: index)
                self.requests.remove(at: index)
                card.removeFromSuperview()
                self.refill()
            }
            addSubview(card)
            cards.append(card)
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        hyRefreshDesignContext()
        updateFrame(in: area.frame)
        guard window != nil, let first = requests.first else { return }
        let spacing = first.position == .bottom ? (cards.map { $0.request.spacing }.max() ?? 0) : 20
        let frames = ToastLayout.frames(in: bounds.size, spacing: spacing,
            alignment: first.position == .bottom ? 1 : first.position == .center ? 0.5 : 0,
            items: cards.map { $0.measure() },
            allowsRow: !traitCollection.preferredContentSizeCategory.isAccessibilityCategory)
        for (index, card) in cards.enumerated() {
            guard index < frames.count else { card.suspend(); continue }
            var frame = frames[index]
            if cards.first?.effectiveUserInterfaceLayoutDirection == .rightToLeft { frame.origin.x = bounds.width - frame.maxX }
            card.frame = frame
            if card.isHidden { card.layoutIfNeeded() }
            card.present()
        }
    }
}
