@_exported import HYUIDesign
import UIKit

/// 可直接放入列表行、栈视图或覆盖在图标上的未读角标。使用固有尺寸，不拦截触摸。
/// 手动布局时，宿主应在布局回调中读取 intrinsicContentSize 并设置角标的外框。
@MainActor
public final class HYBadgeView: UIView {
    public enum Badge: Equatable {
        case none
        case dot
        /// 非正数隐藏，超过 99 显示 99+，读屏使用实际数量。
        case count(Int)

        public var isVisible: Bool {
            switch self {
            case .none: return false
            case .dot: return true
            case .count(let value): return value > 0
            }
        }

        fileprivate var text: String? {
            guard case .count(let value) = self, value > 0 else { return nil }
            return value > 99 ? "99+" : String(value)
        }
    }

    /// 默认无角标。可见时直接赋值会播放数字切换动效。
    public var badge: Badge {
        get { value }
        set { setBadge(newValue, animated: true) }
    }

    /// 默认按当前文字的实际笔画增高。关闭后恢复原生行高。
    public var adjustsLineHeightForContent = true {
        didSet {
            guard oldValue != adjustsLineHeightForContent else { return }
            bubble?.adjustsLineHeightForContent = adjustsLineHeightForContent
            resize()
        }
    }

    private var value: Badge = .none
    private var bubble: BadgeBubble?
    private var design: HYDesign
    private lazy var localization = HYLocalization()

    /// 省略配置时继承所在视图的 Context。显式 context 优先于固定 design。
    public init(_ badge: Badge = .none, design: HYDesign? = nil, context: HYDesignContext? = nil) {
        self.design = context?.snapshot.design ?? design ?? HYDesignContext.shared.snapshot.design
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        // 列表优先压缩标题，同时允许宿主给角标预留更大的固定区域。
        setContentHuggingPriority(.defaultHigh, for: .horizontal)
        setContentHuggingPriority(.defaultHigh, for: .vertical)
        setContentCompressionResistancePriority(UILayoutPriority(999), for: .horizontal)
        setContentCompressionResistancePriority(UILayoutPriority(999), for: .vertical)
        if let context {
            bind(to: context)
        } else if design == nil {
            bind(to: hyDesignSource(tracksHierarchy: false))
        }
        setBadge(badge, animated: false)
        NotificationCenter.default.addObserver(
            self, selector: #selector(motionChanged),
            name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// 重新绑定到指定的动态配置，保留当前未读数。
    public func bind(to context: HYDesignContext) {
        context.bind(self, key: "HYBadgeView") { view, snapshot, _ in
            view.design = snapshot.design
            view.localization = snapshot.localization
            snapshot.apply(to: view)
            view.bubble?.apply(snapshot.design)
            view.updateAccessibility()
            view.motionChanged()
        }
    }

    /// 列表复用可传 false，立即结束上一轮动画并展示目标状态。
    public func setBadge(_ badge: Badge, animated: Bool) {
        let animate =
            animated && window != nil && !isHidden && design.animation.enabled
            && !UIAccessibility.isReduceMotionEnabled && UIView.areAnimationsEnabled
        if !animate { stopMotion() }
        guard value != badge else { return }
        let wasVisible = value.isVisible
        value = badge
        updateAccessibility()
        if !badge.isVisible {
            guard wasVisible, let bubble else { return }
            // 退场期间保持尺寸，旧动画的完成回调不能收起后来出现的气泡。
            bubble.dismiss(animated: animate) { [weak self, weak bubble] in
                guard let self, let bubble, self.bubble === bubble else { return }
                self.bubble = nil
                self.resize()
            }
            return
        }
        if !wasVisible {
            bubble?.removeFromSuperview()
            let next = BadgeBubble(design: design)
            addSubview(next)
            next.adjustsLineHeightForContent = adjustsLineHeightForContent
            bubble = next
        }
        bubble?.display(badge.text, animated: animate)
        resize()
    }

    private func updateAccessibility() {
        isAccessibilityElement = value.isVisible
        guard value.isVisible else {
            accessibilityLabel = nil
            return
        }
        let unread = localization.text("hy.status.unread", fallback: "Unread")
        if case .count(let count) = value {
            accessibilityLabel = "\(unread) \(count)"
        } else {
            accessibilityLabel = unread
        }
    }

    public override var intrinsicContentSize: CGSize { bubble?.bounds.size ?? .zero }
    public override func sizeThatFits(_ size: CGSize) -> CGSize { intrinsicContentSize }

    private func resize() {
        invalidateIntrinsicContentSize()
        superview?.setNeedsLayout()
        setNeedsLayout()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        hyRefreshDesignContext()
        bubble?.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    @objc private func motionChanged() {
        if !design.animation.enabled || UIAccessibility.isReduceMotionEnabled { stopMotion() }
    }

    private func stopMotion() {
        guard let bubble else { return }
        bubble.stopMotion()
        if !value.isVisible {
            bubble.removeFromSuperview()
            self.bubble = nil
            resize()
        }
    }

    public override var isHidden: Bool {
        didSet { if isHidden { stopMotion() } }
    }

    public override func didMoveToSuperview() {
        super.didMoveToSuperview()
        hyRefreshDesignContext()
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        hyRefreshDesignContext()
        if window == nil { stopMotion() }
    }
}
