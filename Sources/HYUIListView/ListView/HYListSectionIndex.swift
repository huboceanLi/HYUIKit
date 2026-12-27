import UIKit

/// 侧边索引的一项。标题可用字母、数字或短文本，目标可以是组头或普通行。
public struct HYListIndexEntry<ID: Hashable>: Equatable {
    /// 索引栏和滑动提示中显示的标题。
    public let title: String
    /// 目标行的稳定标识。数据中不存在该 ID 时自动跳过此项。
    public let id: ID

    /// 创建一个跳转入口。索引栏保留传入顺序。
    public init(_ title: String, id: ID) {
        self.title = title
        self.id = id
    }
}

/// 列表模块独立于主题模块。单行索引和分段标题直接使用 UIKit 的可见字形边界。
func listTitleHeight(_ titles: [String], font: UIFont, minimum: CGFloat) -> CGFloat {
    let limit = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    return titles.reduce(minimum) { height, title in
        let ink = (title as NSString).boundingRect(with: limit, options: .usesDeviceMetrics,
                                                 attributes: [.font: font], context: nil)
        return max(height, ceil(ink.height) + 2)
    }
}

/// 索引只占用列表尾侧的窄条。矮窗口减少绘制的标题，连续拖动仍按完整索引定位。
final class ListSectionIndex: UIControl {
    var onSelect: ((Int) -> Void)?
    var hapticsEnabled = false
    private let bubble = UILabel()
    private var slotHeight: CGFloat = 0
    var adjustsLineHeightForContent = true {
        didSet {
            guard oldValue != adjustsLineHeightForContent else { return }
            lastArea = nil
            setNeedsDisplay()
        }
    }
    private var feedback: UISelectionFeedbackGenerator?
    private var current: Int?
    private var lastArea: CGRect?
    private var lastDirection: UIUserInterfaceLayoutDirection?
    private(set) var titles: [String] = []
    private var font: UIFont {
        UIFontMetrics(forTextStyle: .caption2).scaledFont(
            for: .systemFont(ofSize: 11, weight: .semibold),
            maximumPointSize: 16, compatibleWith: traitCollection)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isAccessibilityElement = true
        accessibilityTraits = .adjustable
        contentMode = .redraw
        bubble.textAlignment = .center
        bubble.backgroundColor = .secondarySystemBackground
        bubble.textColor = .label
        bubble.font = .preferredFont(forTextStyle: .title2)
        bubble.adjustsFontForContentSizeCategory = true
        bubble.adjustsFontSizeToFitWidth = true
        bubble.layer.cornerRadius = 12
        bubble.clipsToBounds = true
        bubble.isHidden = true
        addSubview(bubble)
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(_ titles: [String]) {
        self.titles = titles
        lastArea = nil
        current = nil
        accessibilityValue = titles.first
        finishTracking()
        setNeedsDisplay()
    }

    func layout(in area: CGRect, direction: UIUserInterfaceLayoutDirection) {
        guard area != lastArea || direction != lastDirection || isHidden else { return }
        // 折叠头部滚动只改变可用区域。标题、字号或开关变化时才重算字形。
        if lastArea == nil {
            let minimum = ceil(font.lineHeight)
            slotHeight = adjustsLineHeightForContent ? listTitleHeight(titles, font: font, minimum: minimum) : minimum
        }
        lastArea = area
        lastDirection = direction
        let width = min(32, area.width / 3)
        let height = min(area.height, max(44, CGFloat(titles.count) * max(18, slotHeight)))
        let rtl = direction == .rightToLeft
        let x = rtl ? area.minX : area.maxX - width
        frame = CGRect(x: x, y: area.midY - height / 2, width: width, height: height)
        isHidden = titles.isEmpty || height < font.lineHeight || width < 12
        if !bubble.isHidden { layoutBubble() }
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        setNeedsDisplay()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        lastArea = nil
        superview?.setNeedsLayout()
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard !titles.isEmpty, bounds.height > 0 else { return }
        let font = self.font
        let capacity = max(1, Int(bounds.height / max(slotHeight, ceil(font.lineHeight))))
        let count = min(titles.count, capacity)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: tintColor ?? .systemBlue,
        ]
        for slot in 0..<count {
            let index = Int((CGFloat(slot) + 0.5) * CGFloat(titles.count) / CGFloat(count))
            let text = titles[index] as NSString
            let size = text.size(withAttributes: attributes)
            let center = (CGFloat(slot) + 0.5) * bounds.height / CGFloat(count)
            text.draw(
                at: CGPoint(x: bounds.midX - size.width / 2, y: center - size.height / 2),
                withAttributes: attributes)
        }
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard !titles.isEmpty else { return false }
        if hapticsEnabled {
            feedback = UISelectionFeedbackGenerator()
            feedback?.prepare()
        }
        current = nil
        track(touch)
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        track(touch)
        return true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) { finishTracking() }
    override func cancelTracking(with event: UIEvent?) { finishTracking() }

    private func finishTracking() {
        feedback = nil
        bubble.isHidden = true
    }

    private func track(_ touch: UITouch) {
        let progress = min(1, max(0, touch.location(in: self).y / max(1, bounds.height)))
        let index = min(titles.count - 1, Int(progress * CGFloat(titles.count)))
        guard index != current else { return }
        if current != nil { feedback?.selectionChanged() }
        choose(index, preview: true)
    }

    private func choose(_ index: Int, preview: Bool) {
        guard titles.indices.contains(index) else { return }
        current = index
        accessibilityValue = titles[index]
        if preview {
            bubble.text = titles[index]
            bubble.isHidden = false
            layoutBubble()
        }
        onSelect?(index)
    }

    private func layoutBubble() {
        guard let current, !titles.isEmpty else { return }
        let desired = adjustsLineHeightForContent
            ? listTitleHeight([bubble.text ?? ""], font: bubble.font, minimum: 52) : 52
        let side = min(desired, bounds.height, max(0, (superview?.bounds.width ?? 0) - bounds.width - 8))
        let rtl = lastDirection == .rightToLeft
        let y = (CGFloat(current) + 0.5) * bounds.height / CGFloat(titles.count)
        bubble.frame = CGRect(
            x: rtl ? bounds.width + 4 : -side - 4,
            y: min(bounds.height - side, max(0, y - side / 2)), width: side, height: side)
    }

    override var canBecomeFocused: Bool { !isHidden && !titles.isEmpty }

    override func didUpdateFocus(
        in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator
    ) {
        super.didUpdateFocus(in: context, with: coordinator)
        backgroundColor = isFocused ? .tertiarySystemFill : .clear
        if !isFocused { finishTracking() }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard isFocused, presses.count == 1, let key = presses.first?.key else {
            super.pressesBegan(presses, with: event)
            return
        }
        switch key.keyCode {
        case .keyboardUpArrow: choose(max(0, (current ?? 0) - 1), preview: true)
        case .keyboardDownArrow: choose(min(titles.count - 1, (current ?? -1) + 1), preview: true)
        case .keyboardReturnOrEnter, .keyboardSpacebar: choose(current ?? 0, preview: true)
        default: super.pressesBegan(presses, with: event)
        }
    }

    override func accessibilityActivate() -> Bool {
        guard !titles.isEmpty else { return false }
        choose(current ?? 0, preview: false)
        return true
    }

    override func accessibilityIncrement() { choose((current ?? 0) + 1, preview: false) }
    override func accessibilityDecrement() { choose((current ?? 0) - 1, preview: false) }
}
