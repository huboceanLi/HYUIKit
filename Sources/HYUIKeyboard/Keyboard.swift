import UIKit
import HYUIDesign

/// 在当前页面内协调滚动表单、底部操作区和系统键盘。
@MainActor
public enum HYKeyboard {
    /// 在 viewDidLoad 调用一次。组件负责安装两个视图并约束到当前窗口的可用区域。
    /// - Parameters:
    ///   - controller: 持有表单的页面。键盘收起后底部回到安全区。
    ///   - scrollView: 尚未设置外部约束的纵向滚动视图。宿主负责其内容布局。
    ///   - bottomView: 有固有高度或内部高度约束的按钮或工具栏。横向填满指定边距以内的区域。
    ///   - spacing: 操作区与键盘或底部安全区的间距。负值按零处理，空间不足时允许压缩。
    ///   - horizontalInset: 操作区左右最小边距。
    ///   - maximumWidth: 操作区最大宽度，默认不限制。
    ///   - interactive: 允许从表单和操作区下滑收起键盘。关闭后仍会避让键盘。
    ///   - dismissOnTap: 点击空白处结束编辑。控件与文本视图保留原有触摸行为。
    public static func attach(to controller: UIViewController, scrollView: UIScrollView, bottomView: UIView,
                              spacing: CGFloat = 24, horizontalInset: CGFloat = 0, maximumWidth: CGFloat? = nil,
                              interactive: Bool = true, dismissOnTap: Bool = false) {
        let host: UIView = controller.view
        let area = HYContentArea(in: host, preferBottom: true)
        let bar = KeyboardBar()
        for scroll in [scrollView, bar] {
            scroll.translatesAutoresizingMaskIntoConstraints = false
            scroll.contentInsetAdjustmentBehavior = .never
            scroll.keyboardDismissMode = interactive ? .interactive : .none
            if interactive {
                scroll.bounces = true
                scroll.alwaysBounceVertical = true
            }
            host.addSubview(scroll)
        }

        // 底部区域独立接收拖动，避免长表单滚动或回弹时带走按钮。
        bar.scrollsToTop = false
        bar.showsVerticalScrollIndicator = false
        bar.delaysContentTouches = false
        bar.addSubview(bottomView)
        bottomView.translatesAutoresizingMaskIntoConstraints = false
        let frame = bar.frameLayoutGuide
        let gap = bottomView.bottomAnchor.constraint(equalTo: frame.bottomAnchor, constant: -max(0, spacing))
        gap.priority = UILayoutPriority(998)
        let inside = bottomView.bottomAnchor.constraint(lessThanOrEqualTo: frame.bottomAnchor)
        // 极小窗口连按钮本身都放不下时，保留按钮的最小高度并由操作区裁剪。
        inside.priority = UILayoutPriority(999)
        let width = bottomView.widthAnchor.constraint(equalTo: frame.widthAnchor, constant: -2 * max(0, horizontalInset))
        width.priority = UILayoutPriority(998)
        if let maximumWidth {
            bottomView.widthAnchor.constraint(lessThanOrEqualToConstant: max(0, maximumWidth)).isActive = true
        }
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: area.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: area.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: area.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bar.topAnchor),
            scrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 0),
            bar.leadingAnchor.constraint(equalTo: area.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: area.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: area.bottomAnchor),
            bar.contentLayoutGuide.widthAnchor.constraint(equalTo: frame.widthAnchor),
            bar.contentLayoutGuide.heightAnchor.constraint(equalTo: frame.heightAnchor),
            bottomView.centerXAnchor.constraint(equalTo: frame.centerXAnchor),
            bottomView.topAnchor.constraint(equalTo: frame.topAnchor),
            width, inside, gap
        ])
        if dismissOnTap {
            for scroll in [scrollView, bar] {
                let tap = UITapGestureRecognizer(target: bar, action: #selector(KeyboardBar.dismiss))
                tap.cancelsTouchesInView = false
                tap.delegate = bar
                scroll.addGestureRecognizer(tap)
            }
        }
    }
}

private final class KeyboardBar: UIScrollView, UIGestureRecognizerDelegate {
    // UIButton 默认会保留已开始的触摸。允许拖动接管长按，避免松手时误提交。
    override func touchesShouldCancel(in view: UIView) -> Bool {
        view is UIButton || super.touchesShouldCancel(in: view)
    }

    @objc func dismiss() {
        superview?.endEditing(true)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer is UITapGestureRecognizer else { return true }
        var current = touch.view
        while let view = current, view !== gestureRecognizer.view {
            if view is UIControl || view is UITextView { return false }
            current = view.superview
        }
        return true
    }
}
