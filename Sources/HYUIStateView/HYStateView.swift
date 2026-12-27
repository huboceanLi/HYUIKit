import HYUIDesign
import UIKit

/// 可独立使用的空数据、错误或权限提示页。业务决定展示时机和重试逻辑。
/// 正常高度下居中，内容在大字号或矮窗口中放不下时可滚动。
@MainActor
public final class HYStateView: UIView {
    /// 标题，可传入本地化键或原文。空字符串不占高度。
    public var title: String {
        didSet { if title != oldValue { refreshText() } }
    }

    /// 辅助说明，允许多行。
    public var message: String? {
        didSet { if message != oldValue { refreshText() } }
    }

    /// 等比显示的插图，默认隐藏。自定义插图优先。
    public var image: UIImage? {
        get { artwork.image }
        set {
            artwork.image = newValue
            updateContent()
        }
    }

    /// 替换默认插图，例如加载动画。视图需通过 sizeThatFits 提供尺寸。
    public var illustrationView: UIView? {
        didSet {
            if let illustrationView,
                scroll.isDescendant(of: illustrationView) || illustrationView === contentView
            {
                self.illustrationView = oldValue
                return
            }
            replace(oldValue, with: illustrationView)
        }
    }

    /// 替换整组内置内容。设为 nil 后恢复最新的标题、说明、插图及操作。
    public var contentView: UIView? {
        didSet {
            if let contentView,
                scroll.isDescendant(of: contentView) || contentView === illustrationView
            {
                self.contentView = oldValue
                return
            }
            replace(oldValue, with: contentView)
        }
    }

    /// 内容区域最大宽度，默认 420 点。在宽窗口中维持合适的阅读宽度。
    public var maximumContentWidth: CGFloat = 420 {
        didSet { if oldValue != maximumContentWidth { invalidateContentSize() } }
    }

    /// 四周及相邻内容的间距，负值按零处理。
    public var spacing: CGFloat = 16 {
        didSet { if oldValue != spacing { invalidateContentSize() } }
    }

    private struct Action {
        let title: String
        let handler: () -> Void
    }

    private let scroll = UIScrollView()
    private let artwork = UIImageView()
    /// 默认按当前文字的实际笔画增高。关闭后恢复原生行高。
    public var adjustsLineHeightForContent = true {
        didSet {
            guard oldValue != adjustsLineHeightForContent else { return }
            heading.adjustsLineHeightForContent = adjustsLineHeightForContent
            detail.adjustsLineHeightForContent = adjustsLineHeightForContent
            invalidateContentSize()
        }
    }

    private let heading = HYAdaptiveLabel()
    private let detail = HYAdaptiveLabel()
    private let primaryButton = UIButton(type: .system)
    private let secondaryButton = UIButton(type: .system)
    private var primary: Action?
    private var secondary: Action?
    private var lastWidth: CGFloat = 0

    /// 创建默认状态页，插图、说明和操作按钮均可省略。
    public init(title: String, message: String? = nil, image: UIImage? = nil) {
        self.title = title
        self.message = message
        super.init(frame: .zero)
        scroll.scrollsToTop = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.delaysContentTouches = false
        addSubview(scroll)
        artwork.image = image
        artwork.contentMode = .scaleAspectFit
        artwork.isAccessibilityElement = false
        heading.accessibilityTraits.insert(.header)
        for label in [heading, detail] {
            label.textAlignment = .center
            label.numberOfLines = 0
        }
        for view in [artwork, heading, detail, primaryButton, secondaryButton] {
            scroll.addSubview(view)
        }
        primaryButton.addAction(
            UIAction { [weak self] _ in self?.primary?.handler() }, for: .primaryActionTriggered)
        secondaryButton.addAction(
            UIAction { [weak self] _ in self?.secondary?.handler() }, for: .primaryActionTriggered)
        hyDesignSource(tracksHierarchy: false).bind(self, key: "HYStateView.theme") {
            page, snapshot, _ in
            let design = snapshot.design
            page.heading.font = design.font(HYFont.size(20).semibold, style: .headline)
            page.detail.font = design.font(HYFont.f15.regular, style: .subheadline)
            page.heading.adjustsFontForContentSizeCategory = design.fonts.dynamicType
            page.detail.adjustsFontForContentSizeCategory = design.fonts.dynamicType
            page.heading.textColor = design.color(.textPrimary)
            page.detail.textColor = design.color(.textSecondary)
            page.artwork.tintColor = design.color(.primary)
            page.refreshText()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// 更新主操作并覆盖旧回调。标题为空或未传回调时移除该操作。
    public func setAction(_ title: String?, handler: (() -> Void)? = nil) {
        primary = action(title, handler)
        refreshText()
    }

    /// 更新次级操作并覆盖旧回调。标题为空或未传回调时移除该操作。
    public func setSecondaryAction(_ title: String?, handler: (() -> Void)? = nil) {
        secondary = action(title, handler)
        refreshText()
    }

    /// 自定义内容的尺寸发生变化时调用。Frame 宿主可重新执行 sizeThatFits。
    public func invalidateContentSize() {
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    /// 在新容器内重新查找样式。
    public override func didMoveToSuperview() {
        super.didMoveToSuperview()
        hyRefreshDesignContext()
    }

    /// 跨窗口移动时重新绑定主题。
    public override func didMoveToWindow() {
        super.didMoveToWindow()
        hyRefreshDesignContext()
    }

    /// 更新系统字体缩放后的内容尺寸。
    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.preferredContentSizeCategory
            != traitCollection.preferredContentSizeCategory
        {
            refreshText()
        }
    }

    private func action(_ title: String?, _ handler: (() -> Void)?) -> Action? {
        guard let title, !title.isEmpty, let handler else { return nil }
        return Action(title: title, handler: handler)
    }

    private func refreshText() {
        let snapshot = hyDesignSource(tracksHierarchy: false).snapshot
        heading.text = snapshot.text(title)
        detail.text = message.map { snapshot.text($0) }
        if let primary {
            primaryButton.configuration = snapshot.design.buttonStyle(
                snapshot.text(primary.title), role: .primary)
        }
        if let secondary {
            secondaryButton.configuration = snapshot.design.buttonStyle(
                snapshot.text(secondary.title), role: .secondary)
        }
        updateContent()
    }

    private func replace(_ previous: UIView?, with next: UIView?) {
        guard previous !== next else { return }
        if previous?.superview === scroll { previous?.removeFromSuperview() }
        if let next { scroll.addSubview(next) }
        updateContent()
    }

    private func updateContent() {
        let custom = contentView != nil
        artwork.isHidden = custom || illustrationView != nil || image == nil
        heading.isHidden = custom || heading.text?.isEmpty != false
        detail.isHidden = custom || detail.text?.isEmpty != false
        primaryButton.isHidden = custom || primary == nil
        secondaryButton.isHidden = custom || secondary == nil
        // 替换整页时移除插图，避免改写业务视图原有的隐藏状态。
        if let illustrationView, illustrationView !== contentView {
            if custom, illustrationView.superview === scroll {
                illustrationView.removeFromSuperview()
            } else if !custom, illustrationView.superview == nil {
                scroll.addSubview(illustrationView)
            }
        }
        invalidateContentSize()
    }

    private struct Item {
        let view: UIView
        let size: CGSize
    }

    // 统一测量内置行和业务视图。自定义正文占满阅读宽度，图片和操作保持自然宽度。
    private func measurements(_ width: CGFloat) -> (items: [Item], height: CGFloat) {
        let gap = max(0, spacing)
        let available = min(max(0, maximumContentWidth), max(0, width - 2 * gap))
        guard available > 0 else { return ([], 0) }
        let limit = CGSize(width: available, height: .greatestFiniteMagnitude)
        let views: [UIView]
        if let contentView {
            views = [contentView]
        } else {
            views = [illustrationView ?? artwork, heading, detail, primaryButton, secondaryButton]
        }
        var items = [Item]()
        var height: CGFloat = 0
        for view in views where !view.isHidden && view.superview === scroll {
            let size: CGSize
            if view === contentView {
                size = CGSize(width: available, height: view.hyContentHeight(for: available))
            } else if view === artwork {
                let side = min(124, available)
                size = CGSize(width: side, height: side)
            } else {
                let fit = view.sizeThatFits(limit)
                guard fit.height.isFinite, fit.height < .greatestFiniteMagnitude else { continue }
                let button = view === primaryButton || view === secondaryButton
                let fittedWidth =
                    button || view === illustrationView
                    ? min(available, max(0, ceil(fit.width))) : available
                var fittedHeight = max(button ? 44 : 0, ceil(fit.height))
                if button, let action = view as? UIButton {
                    fittedHeight = HYTextLineMetrics.height(for: action, minimum: fittedHeight, enabled: adjustsLineHeightForContent)
                }
                size = CGSize(width: fittedWidth, height: fittedHeight)
            }
            guard size.width > 0, size.height > 0 else { continue }
            height += gap + size.height
            items.append(Item(view: view, size: size))
        }
        return (items, items.isEmpty ? 0 : height + gap)
    }

    /// 给定宽度下，完整显示全部内容所需的自然高度。
    public override func sizeThatFits(_ size: CGSize) -> CGSize {
        let width = max(0, size.width)
        return CGSize(width: width, height: measurements(width).height)
    }

    /// 宽度由宿主决定。实际宽度变化时重新计算文本换行和固有高度。
    public override var intrinsicContentSize: CGSize {
        let width =
            bounds.width > 0 ? bounds.width : max(0, maximumContentWidth) + 2 * max(0, spacing)
        return CGSize(width: UIView.noIntrinsicMetric, height: measurements(width).height)
    }

    /// 内容超出高度时开启纵向滚动，空间充足时把手势交给外层列表。
    public override func layoutSubviews() {
        super.layoutSubviews()
        if lastWidth != bounds.width {
            lastWidth = bounds.width
            invalidateIntrinsicContentSize()
        }
        scroll.frame = bounds
        let layout = measurements(bounds.width)
        let contentHeight = max(layout.height, bounds.height)
        let extent = CGSize(width: bounds.width, height: contentHeight)
        if scroll.contentSize != extent { scroll.contentSize = extent }
        if layout.items.isEmpty {
            for child in [artwork, heading, detail, primaryButton, secondaryButton] {
                child.frame = .zero
            }
            if contentView?.superview === scroll { contentView?.frame = .zero }
            if illustrationView?.superview === scroll { illustrationView?.frame = .zero }
        }
        scroll.isScrollEnabled = layout.height > bounds.height
        let gap = max(0, spacing)
        var y = (contentHeight - layout.height) / 2 + gap
        for item in layout.items {
            item.view.frame = CGRect(
                x: (bounds.width - item.size.width) / 2, y: y,
                width: item.size.width, height: item.size.height)
            y += item.size.height + gap
        }
    }
}
