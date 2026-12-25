import UIKit
import HYUIDesign

/// 在当前页面内协调滚动表单、底部操作区和系统键盘。
@MainActor
public enum HYKeyboard {
    /// 在 viewDidLoad 调用一次。组件负责安装两个视图并排版到当前窗口的可用区域。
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
            scroll.contentInsetAdjustmentBehavior = .never
            scroll.keyboardDismissMode = interactive ? .interactive : .none
            if interactive {
                scroll.bounces = true
                scroll.alwaysBounceVertical = true
                scroll.panGestureRecognizer.addTarget(
                    bar, action: #selector(KeyboardBar.trackKeyboard))
            }
            host.addSubview(scroll)
        }

        // 底部区域独立接收拖动，避免长表单滚动或回弹时带走按钮。
        bar.scrollsToTop = false
        bar.showsVerticalScrollIndicator = false
        bar.delaysContentTouches = false
        bar.addSubview(bottomView)
        area.onLayout = { [weak scrollView, weak bar, weak bottomView] frame in
            guard let scrollView, let bar, let bottomView else { return }
            let width = min(
                max(0, maximumWidth ?? frame.width),
                max(0, frame.width - 2 * max(0, horizontalInset)))
            let height = bottomView.hyContentHeight(for: width)
            let barHeight = min(frame.height, height + max(0, spacing))
            let barY = frame.maxY - barHeight
            bar.frame = CGRect(x: frame.minX, y: barY, width: frame.width, height: barHeight)
            bar.contentSize = bar.bounds.size
            bar.buttonSize = CGSize(width: width, height: min(height, barHeight))
            bar.setNeedsLayout()
            scrollView.frame = CGRect(
                x: frame.minX, y: frame.minY, width: frame.width, height: frame.height - barHeight)
        }
        bar.button = bottomView
        bar.area = area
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
    weak var button: UIView?
    weak var area: HYContentArea?
    var buttonSize = CGSize.zero

    // Catalyst 不一定为单独的 contentOffset 变化触发布局。
    override var bounds: CGRect {
        didSet {
            if bounds.origin != oldValue.origin { positionButton() }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        positionButton()
    }

    private func positionButton() {
        // 操作区本身可跟随手势弹性滚动，按钮始终位于可视范围的顶部。
        button?.frame = CGRect(
            x: bounds.midX - buttonSize.width / 2, y: bounds.minY,
            width: buttonSize.width, height: buttonSize.height)
    }

    override func willMove(toSuperview newSuperview: UIView?) {
        if newSuperview == nil { area?.removeFromSuperview() }
        super.willMove(toSuperview: newSuperview)
    }

    // UIButton 默认会保留已开始的触摸。允许拖动接管长按，避免松手时误提交。
    override func touchesShouldCancel(in view: UIView) -> Bool {
        view is UIButton || super.touchesShouldCancel(in: view)
    }

    @objc func dismiss() {
        superview?.endEditing(true)
    }

    // 交互式收键盘期间，按布局周期合并来自手势的更新。
    @objc func trackKeyboard() {
        guard let area, let host = area.superview else { return }
        let keyboard = host.keyboardLayoutGuide.layoutFrame
        if keyboard.intersects(host.safeAreaLayoutGuide.layoutFrame) {
            area.setNeedsLayout()
        }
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
