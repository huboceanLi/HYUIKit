import HYUIDesign
import UIKit

/// 可单独使用的信息行。用 .primaryActionTriggered 监听操作，使用 sizeThatFits 按宽度测量。
/// 标题按当前设计源本地化。首尾附属视图和自定义正文的内部排版由调用方负责。
@MainActor
public final class HYRow: UIControl {
    /// 主标题，传入字符串目录的键或需要直接显示的文字。
    public var title: String {
        didSet { if oldValue != title { updateText() } }
    }

    /// 可换行的辅助说明。设为 nil 或空字符串不占高度。
    public var subtitle: String? {
        didSet { if oldValue != subtitle { updateText() } }
    }

    /// 阅读方向起始侧的图标或其他内容。按 sizeThatFits 测量。
    public var leadingView: UIView? {
        didSet {
            guard canInstall(leadingView) else {
                leadingView = oldValue
                return
            }
            replace(oldValue, with: leadingView)
        }
    }

    /// 尾侧附属视图。优先于系统箭头，设回 nil 时恢复箭头配置。
    public var trailingView: UIView? {
        didSet {
            guard canInstall(trailingView) else {
                trailingView = oldValue
                return
            }
            replace(oldValue, with: trailingView)
        }
    }

    /// 替换默认标题与说明的整个中间区域。设回 nil 时恢复最新文本。
    public var contentView: UIView? {
        didSet {
            guard canInstall(contentView) else {
                contentView = oldValue
                return
            }
            replace(oldValue, with: contentView)
        }
    }

    /// 是否显示指向详情的箭头，默认关闭。
    public var showsDisclosureIndicator = false {
        didSet { if oldValue != showsDisclosureIndicator { updateAppearance() } }
    }

    /// 是否在底部显示与正文起点对齐的一像素分割线。
    public var showsSeparator = false {
        didSet { separator.isHidden = !showsSeparator }
    }

    /// 按阅读方向解释的内边距。负值按零处理。
    public var directionalInsets = NSDirectionalEdgeInsets(
        top: 10, leading: 16, bottom: 10, trailing: 16)
    {
        didSet { if oldValue != directionalInsets { invalidateContentSize() } }
    }

    /// 首尾内容与正文之间的间距，默认 12 点。
    public var spacing: CGFloat = 12 {
        didSet { if oldValue != spacing { invalidateContentSize() } }
    }

    /// 自然高度的下限，默认 52 点。宿主仍可分配更小的外框。
    public var minimumHeight: CGFloat = 52 {
        didSet { if oldValue != minimumHeight { invalidateContentSize() } }
    }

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
    private let arrow = UIImageView(image: UIImage(systemName: "chevron.forward"))
    private let separator = UIView()
    private let highlight = UIView()
    private var lastWidth: CGFloat = 0

    /// 创建一行，默认随所在窗口或就近容器的主题、字号和语言变化。
    public init(title: String, subtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        super.init(frame: .zero)
        heading.numberOfLines = 0
        detail.numberOfLines = 0
        arrow.contentMode = .scaleAspectFit
        arrow.isAccessibilityElement = false
        separator.backgroundColor = .separator
        separator.isHidden = true
        highlight.isHidden = true
        for view in [highlight, heading, detail, arrow, separator] {
            view.isUserInteractionEnabled = false
            addSubview(view)
        }
        addTarget(self, action: #selector(performRowAction), for: .touchUpInside)
        hyDesignSource(tracksHierarchy: false).bind(self, key: "HYRow.theme") { row, snapshot, _ in
            let design = snapshot.design
            row.heading.font = design.font(HYFont.f17.regular)
            row.detail.font = design.font(HYFont.f13.regular, style: .footnote)
            row.heading.adjustsFontForContentSizeCategory = design.fonts.dynamicType
            row.detail.adjustsFontForContentSizeCategory = design.fonts.dynamicType
            row.heading.textColor = design.color(.textPrimary)
            row.detail.textColor = design.color(.textSecondary)
            row.arrow.tintColor = design.color(.textSecondary)
            row.highlight.backgroundColor = design.color(.textPrimary).withAlphaComponent(0.08)
            row.updateText()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// 移到另一容器时重新查找局部样式。
    public override func didMoveToSuperview() {
        super.didMoveToSuperview()
        hyRefreshDesignContext()
    }

    /// 跨窗口复用时切换配置源。
    public override func didMoveToWindow() {
        super.didMoveToWindow()
        hyRefreshDesignContext()
    }

    /// 多行标签的高度随系统字号变化。
    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.preferredContentSizeCategory
            != traitCollection.preferredContentSizeCategory
        {
            invalidateContentSize()
        }
    }

    /// 使用独立背景反馈按压，不更改宿主设置的背景色。
    public override var isHighlighted: Bool {
        didSet { highlight.isHidden = !isHighlighted || !isEnabled }
    }

    /// 禁用行时同步屏蔽自定义附件和读屏激活。
    public override var isEnabled: Bool {
        didSet {
            isUserInteractionEnabled = isEnabled
            highlight.isHidden = !isHighlighted || !isEnabled
            updateAppearance()
        }
    }

    /// 支持键盘聚焦及 Mac 的回车和空格操作，独立附件保持自身焦点。
    public override var canBecomeFocused: Bool { isEnabled && isAccessibilityElement }

    /// 聚焦时通过与点击相同的入口处理键盘激活。
    public override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if isFocused, let code = presses.first?.key?.keyCode,
            code == .keyboardReturnOrEnter || code == .keyboardSpacebar
        {
            performRowAction()
            return
        }
        super.pressesEnded(presses, with: event)
    }

    /// 通过系统激活事件响应 VoiceOver。
    public override func accessibilityActivate() -> Bool {
        guard isEnabled else { return false }
        performRowAction()
        return true
    }

    @objc private func performRowAction() {
        guard isEnabled else { return }
        sendActions(for: .primaryActionTriggered)
    }

    private func updateText() {
        let value = hyDesignSource(tracksHierarchy: false).snapshot
        heading.text = value.text(title)
        detail.text = subtitle.map { value.text($0) }
        updateAppearance()
    }

    // 同一个视图不能同时担任两个槽位，拒绝把祖先视图挂回自身。
    private func canInstall(_ view: UIView?) -> Bool {
        guard let view else { return true }
        return !isDescendant(of: view)
            && [leadingView, contentView, trailingView].filter { $0 === view }.count == 1
    }

    private func replace(_ previous: UIView?, with next: UIView?) {
        guard previous !== next else { return }
        if previous?.superview === self { previous?.removeFromSuperview() }
        if let next { addSubview(next) }
        updateAppearance()
    }

    private func updateAppearance() {
        heading.isHidden = contentView != nil || heading.text?.isEmpty != false
        detail.isHidden = contentView != nil || detail.text?.isEmpty != false
        arrow.isHidden = !showsDisclosureIndicator || trailingView != nil
        // 含独立控件时保留原生的辅助功能遍历顺序，避免开关被整行遮蔽。
        isAccessibilityElement =
            contentView == nil && !(leadingView is UIControl) && !(trailingView is UIControl)
        accessibilityTraits = isEnabled ? .button : [.button, .notEnabled]
        accessibilityLabel = [heading.text, detail.text].compactMap { $0 }.filter { !$0.isEmpty }
            .joined(separator: "\n")
        invalidateContentSize()
    }

    /// 附属视图异步改变自然尺寸时调用，使外部约束布局和下一次 Frame 测量同步更新。
    public func invalidateContentSize() {
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    /// 按宿主提供的宽度计算自然高度，不改变视图位置。
    public override func sizeThatFits(_ size: CGSize) -> CGSize {
        let width = max(0, size.width)
        return CGSize(width: width, height: measure(width).height)
    }

    /// 宽度由宿主提供，首次布局后根据实际宽度更新固有高度。
    public override var intrinsicContentSize: CGSize {
        let width = bounds.width > 0 ? bounds.width : superview?.bounds.width ?? 0
        return CGSize(width: UIView.noIntrinsicMetric, height: measure(width).height)
    }

    private struct Measurements {
        let start: CGFloat
        let end: CGFloat
        let leading: CGSize
        let trailing: CGSize
        let textStart: CGFloat
        let textWidth: CGFloat
        let titleHeight: CGFloat
        let subtitleHeight: CGFloat
        let contentHeight: CGFloat
        let height: CGFloat
    }

    private func fit(_ view: UIView?, width: CGFloat) -> CGSize {
        guard let view, !view.isHidden, width > 0, view.superview === self else { return .zero }
        if view === contentView {
            return CGSize(width: width, height: view.hyContentHeight(for: width))
        }
        let size = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        guard size.height.isFinite, size.height < .greatestFiniteMagnitude else { return .zero }
        return CGSize(
            width: min(width, max(0, ceil(size.width))), height: max(0, ceil(size.height)))
    }

    private func measure(_ width: CGFloat) -> Measurements {
        let start = min(max(0, directionalInsets.leading), width)
        let end = max(start, width - max(0, directionalInsets.trailing))
        let available = end - start
        let gap = max(0, spacing)
        // 空间不足时优先保留尾侧操作，剩余宽度留给可换行的正文。
        let last = fit(trailingView ?? arrow, width: available)
        let afterLast = max(0, available - last.width - (last.width > 0 ? gap : 0))
        let first = fit(leadingView, width: max(0, afterLast - min(44, afterLast) - gap))
        let textOffset = min(afterLast, first.width + (first.width > 0 ? gap : 0))
        let textWidth = afterLast - textOffset
        let titleHeight = fit(heading, width: textWidth).height
        let subtitleHeight = fit(detail, width: textWidth).height
        let lineGap: CGFloat = titleHeight > 0 && subtitleHeight > 0 ? 4 : 0
        let bodyHeight =
            contentView == nil
            ? titleHeight + lineGap + subtitleHeight
            : fit(contentView, width: textWidth).height
        let natural =
            max(first.height, last.height, bodyHeight)
            + max(0, directionalInsets.top) + max(0, directionalInsets.bottom)
        return Measurements(
            start: start, end: end, leading: first, trailing: last, textStart: start + textOffset,
            textWidth: textWidth, titleHeight: titleHeight, subtitleHeight: subtitleHeight,
            contentHeight: bodyHeight, height: max(minimumHeight, natural))
    }

    /// 首尾按书写方向镜像，正文使用测量时相同的宽度和行距。
    public override func layoutSubviews() {
        super.layoutSubviews()
        if lastWidth != bounds.width {
            lastWidth = bounds.width
            invalidateIntrinsicContentSize()
        }
        let layout = measure(bounds.width)
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let top = min(max(0, directionalInsets.top), bounds.height)
        let bottom = max(top, bounds.height - max(0, directionalInsets.bottom))
        let middle = (top + bottom) / 2
        func place(_ view: UIView?, start: CGFloat, size: CGSize, y: CGFloat) {
            guard let view, view.superview === self else { return }
            let minY = min(bottom, max(top, y))
            view.frame = CGRect(
                x: rtl ? bounds.maxX - start - size.width : bounds.minX + start,
                y: bounds.minY + minY, width: size.width,
                height: min(size.height, max(0, min(bottom, y + size.height) - minY)))
        }
        highlight.frame = bounds
        place(
            leadingView, start: layout.start, size: layout.leading,
            y: middle - layout.leading.height / 2)
        place(
            trailingView ?? arrow, start: layout.end - layout.trailing.width, size: layout.trailing,
            y: middle - layout.trailing.height / 2)
        let y = middle - min(layout.contentHeight, bottom - top) / 2
        if let contentView {
            place(
                contentView, start: layout.textStart,
                size: CGSize(width: layout.textWidth, height: layout.contentHeight), y: y)
        } else {
            place(
                heading, start: layout.textStart,
                size: CGSize(width: layout.textWidth, height: layout.titleHeight), y: y)
            place(
                detail, start: layout.textStart,
                size: CGSize(width: layout.textWidth, height: layout.subtitleHeight),
                y: y + layout.contentHeight - layout.subtitleHeight)
        }
        let pixel = min(bounds.height, 1 / max(1, traitCollection.displayScale))
        separator.frame = CGRect(
            x: rtl ? bounds.minX : bounds.minX + layout.textStart, y: bounds.maxY - pixel,
            width: max(0, bounds.width - layout.textStart), height: pixel)
    }
}
