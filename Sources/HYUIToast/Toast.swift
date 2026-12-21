import UIKit
@_exported import HYUIDesign

/// 每个容器单独持有提示队列。容器释放后不跨窗口寻找新的展示位置。
@MainActor
public enum HYToast {
    /// 在指定视图内展示提示。相同文案仍在等待或展示时忽略重复调用。
    ///
    /// - Parameters:
    ///   - message: 已本地化的提示，同时用于辅助功能播报。
    ///   - host: 承载提示的页面或局部容器。不同容器各自排队。
    ///   - design: 消息入队时的配置快照。
    ///   - duration: 本次停留秒数，范围 0.5 至 30。省略或越界时沿用配置值。
    public static func show(_ message: String, in host: UIView, design: HYDesign = .current, duration: TimeInterval? = nil) {
        let stack = host.subviews.compactMap { $0 as? ToastStack }.first ?? ToastStack()
        if stack.superview == nil {
            host.addSubview(stack)
            stack.translatesAutoresizingMaskIntoConstraints = false
            let safe = HYContentArea(in: host, preferBottom: true)
            stack.area = safe
            NSLayoutConstraint.activate([
                stack.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
                stack.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor, constant: -28),
                stack.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -22)
            ])
        }
        host.bringSubviewToFront(stack)
        stack.enqueue(message, design: design, duration: duration)
    }
}

// 提示由容器视图持有，队列清空后主动移除，不需要全局窗口或计时器管理器。
private final class ToastStack: UIStackView {
    weak var area: HYContentArea?

    override func willMove(toSuperview newSuperview: UIView?) {
        if newSuperview == nil { area?.removeFromSuperview() }
        super.willMove(toSuperview: newSuperview)
    }

    private var queue = [(String, HYDesign, TimeInterval)]()
    // 集合同时覆盖等待和展示中的消息，直到该条提示移除才允许相同文案再次入队。
    private var showing = Set<String>()
    func enqueue(_ message: String, design: HYDesign, duration: TimeInterval?) {
        guard showing.insert(message).inserted else { return }
        let delay = duration.flatMap { (0.5...30).contains($0) ? $0 : nil } ?? design.components.toast.duration
        queue.append((message, design, delay))
        displayNext()
    }
    // 使用队首消息自己的配置判断容量，按入队顺序补位。计时从真正展示开始。
    private func displayNext() {
        guard let (message, design, delay) = queue.first, arrangedSubviews.count < design.components.toast.maxCount else { return }
        queue.removeFirst()
        isUserInteractionEnabled = false
        spacing = 8
        alignment = .center
        let pill = UIView()
        pill.backgroundColor = design.color(.textPrimary)
        pill.layer.cornerRadius = design.components.toast.cornerRadius
        let label = design.label(message, HYFont.f15.medium, color: .background)
        label.translatesAutoresizingMaskIntoConstraints = false
        pill.addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: pill.topAnchor, constant: 11),
            label.bottomAnchor.constraint(equalTo: pill.bottomAnchor, constant: -11),
            label.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -16)
        ])
        addArrangedSubview(pill)
        UIAccessibility.post(notification: .announcement, argument: message)
        // 页面提前销毁时，延时回调不应延长容器和提示视图的生命周期。
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak pill] in
            guard let self else { return }
            pill?.removeFromSuperview()
            self.showing.remove(message)
            self.displayNext()
            if self.showing.isEmpty { self.removeFromSuperview() }
        }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        guard let area, area.bounds.width > 0 else { return }
        // 根据当前字体与文案测量总宽度，折叠、旋转或窗口缩放后重新决定横排还是纵排。
        let needed = arrangedSubviews.reduce(CGFloat.zero) { sum, view in
            sum + view.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width + spacing
        }
        let direction: NSLayoutConstraint.Axis = needed > area.bounds.width - 28 ? .vertical : .horizontal
        if direction != axis { axis = direction }
    }
}
