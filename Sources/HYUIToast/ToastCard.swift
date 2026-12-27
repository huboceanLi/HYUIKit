import HYUIDesign
import UIKit

/// 单条提示独立持有视图和计时。隐藏等待时暂停倒计时，重新排版不重新播报。
final class ToastCard: UIView {
    let request: ToastRequest
    private var design: HYDesign
    var onDismiss: (() -> Void)?
    private let blur = UIVisualEffectView()
    private let tint = UIView()
    private let message: HYAdaptiveLabel
    private let icon: UIView?
    private let button: UIButton?
    private var remaining: TimeInterval
    private var started: TimeInterval?
    private var timeout: DispatchWorkItem?
    private var hasAppeared = false
    private var closing = false
    private var animated: Bool { design.animation.enabled && !UIAccessibility.isReduceMotionEnabled }

    init(request: ToastRequest) {
        self.request = request
        design = request.context?.snapshot.design ?? request.design
        remaining = request.duration.flatMap { $0 == 0 || (0.5...30).contains($0) ? $0 : nil }
            ?? design.components.toast.duration
        message = design.label(request.message, HYFont.system.fixed.size(14).regular)
        icon = request.icon.map { ToastIcon.make($0) }
        button = request.action?.title.isEmpty == false ? UIButton(type: .system) : nil
        super.init(frame: .zero)
        message.adjustsLineHeightForContent = request.adjustsLineHeightForContent
        isHidden = true
        clipsToBounds = true
        layer.cornerRadius = design.components.toast.cornerRadius
        layer.cornerCurve = .circular
        addSubview(blur)
        addSubview(tint)
        if let icon {
            icon.isUserInteractionEnabled = false
            icon.accessibilityElementsHidden = true
            addSubview(icon)
        }
        let foreground = design.palette["toastText"] == nil ? UIColor.white : design.color(.init(rawValue: "toastText"))
        message.textColor = foreground
        message.lineBreakMode = .byWordWrapping
        message.accessibilityLabel = request.message
        addSubview(message)
        if let button {
            button.setTitle(request.action?.title, for: .normal)
            button.setTitleColor(foreground, for: .normal)
            button.titleLabel?.font = design.font(HYFont.system.fixed.f15.regular)
            button.titleLabel?.adjustsFontForContentSizeCategory = false
            button.titleLabel?.numberOfLines = 0
            button.titleLabel?.lineBreakMode = .byWordWrapping
            button.titleLabel?.textAlignment = .center
            button.addTarget(self, action: #selector(performAction), for: .touchUpInside)
            addSubview(button)
        }
        applyMaterial()
        request.context?.bind(self, key: "HYToast") { card, snapshot, _ in
            let design = snapshot.design
            card.design = design
            snapshot.apply(to: card)
            card.layer.cornerRadius = design.components.toast.cornerRadius
            let color = design.palette["toastText"] == nil ? UIColor.white : design.color(.init(rawValue: "toastText"))
            card.message.text = snapshot.text(card.request.message)
            card.message.accessibilityLabel = card.message.text
            card.message.textColor = color
            card.message.font = design.font(HYFont.size(14).regular)
            card.message.adjustsFontForContentSizeCategory = design.fonts.dynamicType
            if let action = card.request.action, let button = card.button {
                button.setTitle(snapshot.text(action.title), for: .normal)
                button.setTitleColor(color, for: .normal)
                button.titleLabel?.font = design.font(HYFont.f15.regular)
                button.titleLabel?.adjustsFontForContentSizeCategory = design.fonts.dynamicType
            }
            card.applyMaterial()
            card.setNeedsLayout()
            card.superview?.setNeedsLayout()
        }
        NotificationCenter.default.addObserver(self, selector: #selector(applyMaterial),
            name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(motionChanged),
            name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    @objc private func applyMaterial() {
        let solid = design.theme.material == .solid || UIAccessibility.isReduceTransparencyEnabled
        blur.effect = solid ? nil : UIBlurEffect(style: .dark)
        // 降低透明度或资源缺失时使用不透明深色底，保持文字和白色线条可读。
        tint.backgroundColor = solid || design.palette["toastTint"] == nil
            ? UIColor(white: 0.13, alpha: 1) : design.color(.init(rawValue: "toastTint"))
    }

    @objc private func motionChanged() {
        if !animated { ToastIcon.start(icon, animated: false) }
    }

    // 固定装饰区，按钮至少 44 pt。长操作或大字号改放在正文下方。
    private var iconSpace: CGFloat { icon == nil ? 0 : ToastLayout.iconSize + ToastLayout.contentSpacing }
    private var buttonSpace: CGFloat {
        guard let button, let title = button.currentTitle, let font = button.titleLabel?.font else { return 0 }
        let width = (title as NSString).size(withAttributes: [.font: font]).width
        return max(44, ceil(width) + 2 * ToastLayout.contentSpacing) + ToastLayout.contentSpacing
    }

    func measure() -> ToastLayout.Item {
        let text = message.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))
        let fill = request.width == .full || (request.width == .automatic && (icon != nil || button != nil))
        return ToastLayout.Item(naturalWidth: ceil(text.width) + 2 * ToastLayout.padding + iconSpace + buttonSpace,
                                fillsLine: fill, requiresLine: request.width == .full) { [self] width in
            contentHeight(width: width, layout: false)
        }
    }

    // 测量和布局共享相同的换行规则。高度被压缩时优先给操作留出空间。
    @discardableResult
    private func contentHeight(width: CGFloat, layout: Bool) -> CGFloat {
        let padding = min(ToastLayout.padding, width / 6)
        let inner = width - padding * 2
        let leading = inner >= iconSpace + message.font.pointSize ? iconSpace : 0
        let stacked = button != nil && (buttonSpace > (inner - leading) * 0.45 ||
            traitCollection.preferredContentSizeCategory.isAccessibilityCategory)
        let textWidth = max(1, inner - leading - (stacked ? 0 : buttonSpace))
        let textHeight = ceil(message.sizeThatFits(CGSize(width: textWidth, height: .greatestFiniteMagnitude)).height)
        let actionHeight: CGFloat
        if stacked, let button, let title = button.currentTitle, let font = button.titleLabel?.font {
            let rect = (title as NSString).boundingRect(with: CGSize(width: inner, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font], context: nil)
            actionHeight = HYTextLineMetrics.height(for: button, minimum: max(44, ceil(rect.height) + 8),
                                                  enabled: request.adjustsLineHeightForContent)
        } else {
            actionHeight = 0
        }
        var height = max(ToastLayout.iconSize, textHeight) + 2 * ToastLayout.padding + actionHeight
        if !stacked, let button {
            height = HYTextLineMetrics.height(for: button, minimum: height, enabled: request.adjustsLineHeightForContent)
        }
        guard layout else { return height }
        // 极矮区域限制按钮行数，同时为提示正文预留至少一行。
        let minimumTextHeight = min(ceil(message.font.lineHeight), max(0, bounds.height - 44))
        let lineHeight = max(minimumTextHeight, bounds.height - actionHeight)
        func place(_ view: UIView?, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat) {
            let left = effectiveUserInterfaceLayoutDirection == .rightToLeft ? width - x - w : x
            view?.frame = CGRect(x: left, y: y, width: w, height: h)
        }
        let side = ToastLayout.iconSize
        icon?.isHidden = leading == 0 || lineHeight < side
        place(icon, x: padding, y: (lineHeight - side) / 2, w: side, h: side)
        place(message, x: padding + leading, y: 0, w: textWidth, h: lineHeight)
        if stacked {
            place(button, x: padding, y: lineHeight, w: inner, h: bounds.height - lineHeight)
        } else if button != nil {
            let buttonWidth = buttonSpace - ToastLayout.contentSpacing
            place(button, x: width - padding - buttonWidth, y: 0, w: buttonWidth, h: bounds.height)
        }
        return height
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        blur.frame = bounds
        tint.frame = bounds
        contentHeight(width: bounds.width, layout: true)
    }

    func present() {
        guard isHidden, !closing else { return }
        isHidden = false
        if !hasAppeared {
            hasAppeared = true
            alpha = animated ? 0 : 1
            UIView.animate(withDuration: animated ? 0.2 : 0, delay: 0, options: [.allowUserInteraction]) {
                self.alpha = 1
            }
            ToastIcon.start(icon, animated: animated)
            UIAccessibility.post(notification: .announcement, argument: message.text)
        }
        guard remaining > 0 else { return }
        started = ProcessInfo.processInfo.systemUptime
        let task = DispatchWorkItem { [weak self] in self?.dismiss() }
        timeout = task
        DispatchQueue.main.asyncAfter(deadline: .now() + remaining, execute: task)
    }

    func suspend() {
        guard !isHidden else { return }
        isHidden = true
        timeout?.cancel()
        if let started {
            remaining = max(0.001, remaining - (ProcessInfo.processInfo.systemUptime - started))
            self.started = nil
        }
    }

    override func willMove(toSuperview newSuperview: UIView?) {
        if newSuperview == nil {
            timeout?.cancel()
            onDismiss = nil
        }
        super.willMove(toSuperview: newSuperview)
    }

    @objc private func performAction() {
        guard !closing, !isHidden, onDismiss != nil else { return }
        dismiss()
        request.action?.handler()
    }

    private func dismiss() {
        guard !closing else { return }
        closing = true
        button?.isEnabled = false
        timeout?.cancel()
        UIView.animate(withDuration: animated ? 0.2 : 0, animations: {
            self.alpha = 0
        }, completion: { [weak self] _ in self?.onDismiss?() })
    }
}
