import HYUIDesign
import UIKit

/// 可选择、可折叠的富文本。文字附件使用 NSTextAttachment，原生链接保留 UITextView 的系统交互。
public final class HYRichLabel: UIView, UITextViewDelegate {
    /// 普通文本会跟随最近的主题。赋值时替换原来的样式和附件。
    public var text: String {
        get { original.string }
        set { attributedText = NSAttributedString(string: newValue) }
    }
    /// 仅补齐原文没有指定的字体和颜色。修改可变富文本后请重新赋值。
    public var attributedText: NSAttributedString {
        get { original }
        set {
            original = NSAttributedString(attributedString: newValue)
            isExpanded = false
            render()
        }
    }
    /// 覆盖默认字体，nil 恢复主题。
    public var font: UIFont? { didSet { render() } }
    /// 覆盖默认文字颜色，nil 恢复主题。
    public var textColor: UIColor? { didSet { render() } }
    /// 默认不限制行数。设为正数时在末尾截断。
    public var maximumNumberOfLines = 0 { didSet { invalidateTextLayout() } }
    /// 仅在内容超出行数时展示展开操作。
    public var isExpandable = false { didSet { invalidateTextLayout() } }
    /// 外部可恢复行的展开状态，便于列表复用。
    public var isExpanded = false {
        didSet {
            if oldValue != isExpanded { invalidateTextLayout() }
        }
    }
    /// 用户改变展开状态后调用。列表可据此更新模型和重新测量行高。
    public var onExpansionChange: ((Bool) -> Void)?
    /// 普通链接和自定义范围的点击回调。范围使用 UTF-16 坐标。
    public var onTapRange: ((NSRange, URL) -> Void)?
    /// 控制系统选区、复制和链接交互。
    public var isSelectable: Bool {
        get { body.isSelectable }
        set { body.isSelectable = newValue }
    }
    /// 可用于设置展开按钮图标、对齐方式等。标题可通过 expansionTitle 覆盖。
    public let expansionButton = UIButton(type: .system)
    public var expansionTitle: ((Bool) -> String)? { didSet { invalidateTextLayout() } }
    /// 外部约束缺少宽度时可提供首选换行宽度。设为零后跟随当前宽度。
    public var preferredMaxLayoutWidth: CGFloat = 0 { didSet { invalidateIntrinsicContentSize() } }

    /// 默认按当前文字的实际笔画增高。关闭后恢复原生行高。
    public var adjustsLineHeightForContent = true {
        didSet {
            guard oldValue != adjustsLineHeightForContent else { return }
            let selection = body.selectedRange
            render()
            if selection.location != NSNotFound, NSMaxRange(selection) <= body.textStorage.length {
                body.selectedRange = selection
            }
        }
    }

    private let body = UITextView()
    private var original = NSAttributedString(string: "")
    private lazy var source = hyDesignSource()
    private var measured: (width: CGFloat, textHeight: CGFloat, buttonHeight: CGFloat)?
    private var lastWidth: CGFloat = 0

    public init(text: String = "") {
        super.init(frame: .zero)
        original = NSAttributedString(string: text)
        body.backgroundColor = .clear
        body.isEditable = false
        body.isSelectable = true
        body.isScrollEnabled = false
        body.contentInsetAdjustmentBehavior = .never
        body.textContainerInset = .zero
        body.textContainer.lineFragmentPadding = 0
        body.delegate = self
        expansionButton.contentHorizontalAlignment = .leading
        expansionButton.addTarget(
            self, action: #selector(toggleExpansion), for: .primaryActionTriggered)
        addSubview(body)
        addSubview(expansionButton)
        source.bind(self, key: "HYRichLabel") { view, _, _ in view.render() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// 添加自定义点击区域。只接受有效的非空字符范围，不截断组合字符。
    @discardableResult public func setLink(_ url: URL, range: NSRange) -> Bool {
        guard range.location >= 0, range.length > 0, range.location <= original.length,
            range.length <= original.length - range.location,
            let characters = Range(range, in: text),
            text.indices.contains(characters.lowerBound),
            characters.upperBound == text.endIndex || text.indices.contains(characters.upperBound)
        else { return false }
        let content = NSMutableAttributedString(attributedString: original)
        content.addAttribute(.link, value: url, range: range)
        original = content
        render()
        return true
    }

    public func textView(
        _ textView: UITextView, shouldInteractWith url: URL,
        in characterRange: NSRange, interaction: UITextItemInteraction
    ) -> Bool {
        guard let onTapRange else { return true }
        if interaction == .invokeDefaultAction { onTapRange(characterRange, url) }
        return false
    }

    private func render() {
        let design = source.snapshot.design
        let content = NSMutableAttributedString(attributedString: original)
        let range = NSRange(location: 0, length: original.length)
        let defaultFont = font ?? design.font(HYFont.f17.regular)
        let foreground = textColor ?? design.color(.textPrimary)
        original.enumerateAttributes(in: range) { attributes, run, _ in
            if attributes[.font] == nil {
                content.addAttribute(.font, value: defaultFont, range: run)
            }
            if attributes[.foregroundColor] == nil {
                content.addAttribute(.foregroundColor, value: foreground, range: run)
            }
        }
        HYTextLineLayoutDelegate.configure(body.layoutManager, enabled: adjustsLineHeightForContent)
        body.attributedText = adjustsLineHeightForContent ? content.hyAllowNaturalLineHeight() : content
        body.linkTextAttributes = [.foregroundColor: design.color(.primary)]
        body.tintColor = design.color(.primary)
        expansionButton.tintColor = design.color(.primary)
        expansionButton.titleLabel?.font = design.font(HYFont.size(15).medium)
        invalidateTextLayout()
    }

    @objc private func toggleExpansion() {
        isExpanded.toggle()
        onExpansionChange?(isExpanded)
    }

    /// 附件尺寸变化后使缓存失效。
    public func invalidateTextLayout() {
        measured = nil
        let key = isExpanded ? "hy.rich.collapse" : "hy.rich.expand"
        expansionButton.setTitle(
            expansionTitle?(isExpanded) ?? source.snapshot.text(key), for: .normal)
        let lines = isExpanded && isExpandable ? 0 : max(0, maximumNumberOfLines)
        body.textContainer.maximumNumberOfLines = lines
        body.textContainer.lineBreakMode = lines > 0 ? .byTruncatingTail : .byWordWrapping
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    // 独立测量容器不会改变屏上选区。相同内容与宽度只排版一次，折叠时只测需要的行。
    private func measure(width: CGFloat) -> (
        width: CGFloat, textHeight: CGFloat, buttonHeight: CGFloat
    ) {
        guard width.isFinite, width > 0, original.length > 0 else { return (0, 0, 0) }
        if let measured, measured.width == width { return measured }
        let storage = NSTextStorage(attributedString: body.attributedText)
        let manager = NSLayoutManager()
        let container = NSTextContainer(
            size: CGSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.maximumNumberOfLines = body.textContainer.maximumNumberOfLines
        container.lineBreakMode = body.textContainer.lineBreakMode
        storage.addLayoutManager(manager)
        manager.addTextContainer(container)
        // 屏上选择与独立测量使用相同的逐行规则，避免折叠时末行被按钮遮住。
        HYTextLineLayoutDelegate.configure(manager, enabled: adjustsLineHeightForContent)
        let range = manager.glyphRange(for: container)
        let textHeight = ceil(manager.usedRect(for: container).height)
        var overflow = NSMaxRange(range) < manager.numberOfGlyphs
        if !overflow && range.length > 0 && container.maximumNumberOfLines > 0 {
            let truncated = manager.truncatedGlyphRange(
                inLineFragmentForGlyphAt: NSMaxRange(range) - 1)
            overflow = truncated.location != NSNotFound
        }
        if isExpanded, isExpandable, maximumNumberOfLines > 0 {
            // 分屏变宽后，原来需要展开的内容可能已经放得下。保留展开状态，窄屏时仍能收起。
            let limit = maximumNumberOfLines
            var lines = 0
            manager.enumerateLineFragments(forGlyphRange: range) { _, _, _, _, stop in
                lines += 1
                if lines > limit { stop.pointee = true }
            }
            overflow = lines > limit
        }
        let show = isExpandable && maximumNumberOfLines > 0 && overflow
        let buttonHeight = show ? HYTextLineMetrics.height(
            for: expansionButton, minimum: max(44, ceil(expansionButton.sizeThatFits(container.size).height)),
            enabled: adjustsLineHeightForContent) : 0
        let result = (width, textHeight, buttonHeight)
        measured = result
        return result
    }

    public override func sizeThatFits(_ size: CGSize) -> CGSize {
        let metrics = measure(width: size.width)
        return CGSize(width: metrics.width, height: metrics.textHeight + metrics.buttonHeight)
    }

    public override var intrinsicContentSize: CGSize {
        let width = preferredMaxLayoutWidth > 0 ? preferredMaxLayoutWidth : bounds.width
        guard width > 0 else {
            return CGSize(width: UIView.noIntrinsicMetric, height: body.font?.lineHeight ?? 0)
        }
        return CGSize(
            width: UIView.noIntrinsicMetric,
            height: sizeThatFits(CGSize(width: width, height: 0)).height)
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        if lastWidth != bounds.width {
            lastWidth = bounds.width
            if preferredMaxLayoutWidth <= 0 { invalidateIntrinsicContentSize() }
        }
        let metrics = measure(width: bounds.width)
        let button = min(metrics.buttonHeight, bounds.height)
        body.frame = CGRect(
            x: bounds.minX, y: bounds.minY, width: bounds.width,
            height: min(metrics.textHeight, bounds.height - button))
        expansionButton.isHidden = button == 0
        expansionButton.frame = CGRect(
            x: bounds.minX, y: body.frame.maxY, width: bounds.width, height: button)
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.preferredContentSizeCategory
            != traitCollection.preferredContentSizeCategory
        {
            render()
        }
    }
}
