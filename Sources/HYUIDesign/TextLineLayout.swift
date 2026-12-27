import CoreText
import UIKit

/// 将字形越界量应用到 TextKit 的实际行片段，不写回原文或打断输入法组词。
public final class HYTextLineLayoutDelegate: NSObject, NSLayoutManagerDelegate {
    /// 各文本视图持有各自的排版器，共用无状态的逐行计算。
    public static let shared = HYTextLineLayoutDelegate()

    /// 仅用于组件自己创建的排版器。测量与显示应同时切换。
    public static func configure(_ manager: NSLayoutManager, enabled: Bool) {
        if enabled {
            guard manager.delegate == nil else { return }
            manager.delegate = shared
        } else {
            guard manager.delegate === shared else { return }
            manager.delegate = nil
        }
        let range = NSRange(location: 0, length: manager.textStorage?.length ?? 0)
        manager.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
    }

    /// 标签单独记录是否有行超高，没有超高时仍由 UILabel 完成绘制。
    private(set) var needsExpansion = false
    /// 多行标签的原始字体。编辑器直接使用 TextKit 给出的行框。
    private let labelFont: UIFont?

    /// 只有标签需要对比解除限制之前的段落行高。
    private let original: NSAttributedString?

    fileprivate init(labelFont: UIFont? = nil, original: NSAttributedString? = nil) {
        self.labelFont = labelFont
        self.original = original
    }

    /// 仅在当前行的实际字形越过上下边缘时修改行片段和基线。
    public func layoutManager(_ layoutManager: NSLayoutManager, shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<CGRect>,
                       lineFragmentUsedRect: UnsafeMutablePointer<CGRect>, baselineOffset: UnsafeMutablePointer<CGFloat>,
                       in textContainer: NSTextContainer, forGlyphRange glyphRange: NSRange) -> Bool {
        guard glyphRange.length > 0, let storage = layoutManager.textStorage else { return false }
        // 使用字符范围保留组合字形和 UTF-16 代理对。
        let range = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        guard range.length > 0, NSMaxRange(range) <= storage.length else { return false }
        let line = CTLineCreateWithAttributedString(storage.attributedSubstring(from: range))
        let ink = HYTextLineMetrics.ink(line)
        if !needsExpansion, let font = labelFont {
            // TextKit 已经为回退字体加高时，仍需检查 UILabel 原本的行框能否容纳这些笔画。
            let style = original?.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle
            let cap = style?.maximumLineHeight ?? 0
            let height = cap > 0 ? min(cap, font.lineHeight) : font.lineHeight
            let baseline = (height + font.ascender + font.descender) / 2
            let previous = HYTextLineMetrics.overflow(ink, baseline: baseline, height: height)
            if previous.top > 0 || previous.bottom > 0 { needsExpansion = true }
        }
        let extra = HYTextLineMetrics.overflow(ink, baseline: baselineOffset.pointee, height: lineFragmentRect.pointee.height)
        let growth = extra.top + extra.bottom
        guard growth > 0 else { return false }
        if labelFont != nil { needsExpansion = true }
        baselineOffset.pointee += extra.top
        lineFragmentRect.pointee.size.height += growth
        lineFragmentUsedRect.pointee.size.height += growth
        return true
    }
}

public extension NSAttributedString {
    /// 仅解除固定行高的上限，保留原来的最小值、段落间距、链接和高亮，不修改调用方共享的段落。
    func hyAllowNaturalLineHeight() -> NSAttributedString {
        var result: NSMutableAttributedString?
        enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: length)) { value, range, _ in
            guard let style = value as? NSParagraphStyle, style.maximumLineHeight > 0,
                  let paragraph = style.mutableCopy() as? NSMutableParagraphStyle else { return }
            paragraph.maximumLineHeight = 0
            if result == nil { result = NSMutableAttributedString(attributedString: self) }
            result?.addAttribute(.paragraphStyle, value: paragraph.copy(), range: range)
        }
        return result ?? self
    }
}

/// 单行文字只度量最终可见的字形。例：摘要截尾后，隐藏的组合音标不占用下一行的空间。
public enum HYTextLineMetrics {
    /// 为原生控件预留上下两边的伸展量，不移动输入框的光标基线。
    public static func height(for text: String, font: UIFont, minimum: CGFloat,
                              width: CGFloat = .greatestFiniteMagnitude) -> CGFloat {
        guard !text.isEmpty, width > 0 else { return minimum }
        let value = NSAttributedString(string: text, attributes: [.font: font])
        guard let line = visibleLine(value, width: width) else { return minimum }
        let baseline = (minimum + font.ascender + font.descender) / 2
        let extra = overflow(ink(line), baseline: baseline, height: minimum)
        let edge = max(extra.top, extra.bottom)
        return edge > 0 ? minimum + 2 * (edge + 1) : minimum
    }

    /// 原生按钮优先使用已有的垂直留白，保留图片、加载和多行标题的系统尺寸。
    @MainActor public static func height(for button: UIButton, minimum: CGFloat, enabled: Bool) -> CGFloat {
        guard enabled, let label = button.titleLabel, let font = label.font else { return minimum }
        guard let title = label.attributedText, title.length > 0 else {
            return height(for: button.configuration?.title ?? button.currentTitle ?? "", font: font, minimum: minimum)
        }
        let line = CTLineCreateWithAttributedString(title)
        let baseline = (minimum + font.ascender + font.descender) / 2
        let extra = overflow(ink(line), baseline: baseline, height: minimum)
        return minimum + 2 * max(extra.top, extra.bottom)
    }

    /// 行首的上伸和行尾的下伸可能来自两种不同字体，分别测量。
    static func overflow(_ bounds: CGRect, baseline: CGFloat, height: CGFloat) -> (top: CGFloat, bottom: CGFloat) {
        guard !bounds.isEmpty, baseline.isFinite, height.isFinite else { return (0, 0) }
        return (max(0, ceil(bounds.maxY - baseline)), max(0, ceil(baseline - bounds.minY - height)))
    }

    /// 沿用标签的截断方式和富文本字体，不修改原文或段落。
    static func visibleLine(_ text: NSAttributedString, width: CGFloat, mode: NSLineBreakMode = .byTruncatingTail) -> CTLine? {
        guard text.length > 0, width > 0 else { return nil }
        let line = CTLineCreateWithAttributedString(text)
        if CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) <= width {
            return line
        }
        // 单行标签截头、截中、截尾时保留的部分不同。
        let type: CTLineTruncationType
        switch mode {
        case .byTruncatingHead: type = .start
        case .byTruncatingMiddle: type = .middle
        default: type = .end
        }
        let token = CTLineCreateWithAttributedString(NSAttributedString(string: "…",
            attributes: text.attributes(at: 0, effectiveRange: nil)))
        return CTLineCreateTruncatedLine(line, Double(width), type, mode == .byClipping ? nil : token)
    }

    /// 空格、空白附件和空行没有可见轮廓，保持原来的布局。
    static func ink(_ line: CTLine) -> CGRect {
        let rect = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        guard !rect.isEmpty, !rect.isInfinite, rect.minY.isFinite, rect.maxY.isFinite else { return .zero }
        return rect
    }
}

/// 用于昵称、摘要和多行说明。例：以 HYAdaptiveLabel 替换受固定行高约束的 UILabel。
/// 原行框能容纳字形时保持系统绘制；否则先利用行内留白，再按实际笔画增加所需高度。
public final class HYAdaptiveLabel: UILabel {
    /// 单独关闭时保留调用方提供的字体、富文本和段落限制。
    public var adjustsLineHeightForContent = true {
        didSet {
            guard oldValue != adjustsLineHeightForContent else { return }
            invalidateTextLayout()
        }
    }

    /// 附件尺寸或显示内容变化时，测量和绘制缓存一起失效。
    public func invalidateTextLayout() {
        measurement = nil
        wrapped = nil
        invalidateIntrinsicContentSize()
        setNeedsLayout()
        setNeedsDisplay()
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.preferredContentSizeCategory != previousTraitCollection?.preferredContentSizeCategory
            || traitCollection.layoutDirection != previousTraitCollection?.layoutDirection
            || traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            invalidateTextLayout()
        }
    }

    /// 仅缓存当前绑定文字在最后一次可用宽度下的字形范围。
    private var measurement: (width: CGFloat, bounds: CGRect)?
    public override var text: String? { willSet { measurement = nil; wrapped = nil } }
    public override var attributedText: NSAttributedString? { willSet { measurement = nil; wrapped = nil } }
    public override var font: UIFont! { willSet { measurement = nil; wrapped = nil } }
    public override var lineBreakMode: NSLineBreakMode { willSet { measurement = nil; wrapped = nil } }

    public override var numberOfLines: Int { willSet { wrapped = nil } }
    public override var textColor: UIColor! { willSet { wrapped = nil } }
    public override var textAlignment: NSTextAlignment { willSet { wrapped = nil } }

    /// 普通字符串沿用标签的字号、颜色和对齐。已有富文本保持调用方指定的属性。
    private var layoutText: NSAttributedString? {
        if let attributedText, attributedText.length > 0 { return attributedText }
        guard let text, !text.isEmpty, let font, let textColor else { return nil }
        let style = NSMutableParagraphStyle()
        style.alignment = textAlignment
        style.lineBreakMode = lineBreakMode
        return NSAttributedString(string: text, attributes: [
            .font: font, .foregroundColor: textColor, .paragraphStyle: style
        ])
    }

    /// 多行文字只在系统行框确实不足时使用同一份 TextKit 排版测量与绘制。
    private var wrapped: (width: CGFloat, storage: NSTextStorage?, delegate: HYTextLineLayoutDelegate)?

    /// 段落对齐、字号、颜色和行数均来自当前标签，任何一项变化都不沿用旧的绘制结果。
    private func expandedStorage(width: CGFloat) -> NSTextStorage? {
        guard adjustsLineHeightForContent, numberOfLines != 1, width.isFinite, width > 0 else { return nil }
        if let wrapped, wrapped.width == width { return wrapped.storage }
        guard let text = layoutText else { return nil }
        let storage = NSTextStorage(attributedString: text.hyAllowNaturalLineHeight())
        // UILabel 的截尾模式只用于最后一行。TextKit 的段落若设置截尾，会吞掉前面各行之后的文字。
        text.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard let style = value as? NSParagraphStyle, style.lineBreakMode != .byWordWrapping,
                  style.lineBreakMode != .byCharWrapping, let paragraph = style.mutableCopy() as? NSMutableParagraphStyle else { return }
            paragraph.lineBreakMode = .byWordWrapping
            paragraph.maximumLineHeight = 0
            storage.addAttribute(.paragraphStyle, value: paragraph.copy(), range: range)
        }
        let container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.maximumNumberOfLines = numberOfLines
        container.lineBreakMode = lineBreakMode
        let manager = NSLayoutManager()
        let delegate = HYTextLineLayoutDelegate(labelFont: font, original: text)
        manager.delegate = delegate
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        // 未越界的普通文案不改变 UIKit 的换行和抗锯齿效果。
        wrapped = (width, delegate.needsExpansion ? storage : nil, delegate)
        return wrapped?.storage
    }

    /// 显式测量和系统文本框使用同一个结果。无宽度上限时用原始自然宽度排版。
    private func fittedHeight(_ native: CGSize, limit: CGFloat) -> CGFloat {
        guard adjustsLineHeightForContent, native.width > 0, limit > 0 else { return native.height }
        let width = limit.isFinite && limit < .greatestFiniteMagnitude ? limit : ceil(native.width)
        if numberOfLines == 1 { return lineHeight(minimum: native.height, width: width) }
        guard let manager = expandedStorage(width: width)?.layoutManagers.first,
              let container = manager.textContainers.first else { return native.height }
        return max(native.height, ceil(manager.usedRect(for: container).maxY) + 2)
    }

    /// 保持原宽度和最小高度，避免文字增高引起水平方向重新断行。
    public override func textRect(forBounds bounds: CGRect, limitedToNumberOfLines lines: Int) -> CGRect {
        var rect = super.textRect(forBounds: bounds, limitedToNumberOfLines: lines)
        guard numberOfLines != 1, lines == numberOfLines else { return rect }
        let height = fittedHeight(rect.size, limit: bounds.width)
        if height > rect.height {
            rect.origin.y -= (height - rect.height) / 2
            rect.size.height = height
        }
        return rect
    }

    /// 复用 UILabel 当前富文本，不覆盖搜索高亮、字号或附件。
    private func glyphBounds(width: CGFloat) -> CGRect {
        guard adjustsLineHeightForContent, numberOfLines == 1, width > 0 else { return .zero }
        if let measurement, measurement.width == width { return measurement.bounds }
        guard let value = layoutText else { return .zero }
        let ink = HYTextLineMetrics.visibleLine(value, width: width, mode: lineBreakMode).map(HYTextLineMetrics.ink) ?? .zero
        measurement = (width, ink)
        return ink
    }

    /// 高度只按当前可见行计算，空标签和折叠行不产生额外占位。
    public func lineHeight(minimum: CGFloat, width: CGFloat) -> CGFloat {
        let ink = glyphBounds(width: width)
        guard !ink.isEmpty, let font else { return minimum }
        let baseline = (minimum + font.ascender + font.descender) / 2
        guard ink.maxY > baseline - 1 || baseline - ink.minY > minimum - 1 else { return minimum }
        // 越界才为实际笔画两端各留两点空间，普通文字保留原行高。
        return max(minimum, ceil(ink.height) + 4)
    }

    /// Frame 宿主测量单行时使用截断后的字形宽度。
    public override func sizeThatFits(_ size: CGSize) -> CGSize {
        var result = super.sizeThatFits(size)
        result.height = fittedHeight(result, limit: size.width)
        return result
    }

    /// 自动布局行保留原有固有尺寸和压缩优先级。
    public override var intrinsicContentSize: CGSize {
        var size = super.intrinsicContentSize
        // 初次测量时 bounds 可能仍是复用前的宽度。只有调用方明确给出的限宽才参与固有尺寸。
        let width = preferredMaxLayoutWidth > 0 ? preferredMaxLayoutWidth : ceil(size.width)
        size.height = fittedHeight(size, limit: width)
        return size
    }

    /// 锁定栏高时利用上下留白容纳升部或降部，保留原字号和省略号。
    public override func drawText(in rect: CGRect) {
        guard adjustsLineHeightForContent else { super.drawText(in: rect); return }
        if numberOfLines != 1, let storage = expandedStorage(width: rect.width),
           let manager = storage.layoutManagers.first, let container = manager.textContainers.first {
            let glyphs = manager.glyphRange(for: container)
            let origin = CGPoint(x: rect.minX, y: rect.midY - ceil(manager.usedRect(for: container).maxY) / 2)
            manager.drawBackground(forGlyphRange: glyphs, at: origin)
            manager.drawGlyphs(forGlyphRange: glyphs, at: origin)
            return
        }
        guard numberOfLines == 1, !rect.isEmpty, !rect.isInfinite, let font else {
            super.drawText(in: rect)
            return
        }
        let ink = glyphBounds(width: rect.width)
        let baseline = (rect.height + font.ascender + font.descender) / 2
        let top = baseline - ink.maxY
        let bottom = baseline - ink.minY
        guard !ink.isEmpty, top < 1 || bottom > rect.height - 1 else {
            super.drawText(in: rect)
            return
        }
        // 只对越界的文字以实际轮廓居中，预留的空间吸收基线和像素取整误差。
        let shift = (rect.height - top - bottom) / 2
        super.drawText(in: rect.offsetBy(dx: 0, dy: shift))
    }
}
