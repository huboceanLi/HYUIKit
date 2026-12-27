import UIKit
import CoreImage
import HYUIDesign

/// 与 Telegram-iOS 的 MediaEditorCropPerspective 使用相同的焦距比例。四角按屏幕坐标投影，
/// 再求能覆盖输出矩形的最小放大倍数，避免校正后露出黑边。见 Licenses/NOTICE.md。
struct EditorAlignment: Equatable {
    var angle: CGFloat = 0
    var vertical: CGFloat = 0
    var horizontal: CGFloat = 0

    func corners(in size: CGSize) -> [CGPoint] {
        let a = vertical * .pi / 180, b = horizontal * .pi / 180, r = angle * .pi / 180
        let w = size.width / 2, h = size.height / 2
        let focal = 0.57 * max(size.width, size.height)
        let quad = [CGPoint(x: -w, y: -h), CGPoint(x: w, y: -h), CGPoint(x: w, y: h), CGPoint(x: -w, y: h)]
        let projected = quad.map { p -> CGPoint in
            let depth = 1 - (p.x * sin(b) + p.y * sin(a) * cos(b)) / focal
            let x = (p.x * cos(b) - p.y * sin(a) * sin(b)) / depth
            let y = p.y * cos(a) / depth
            return CGPoint(x: x * cos(r) - y * sin(r), y: x * sin(r) + y * cos(r))
        }
        var zoom: CGFloat = 1
        for i in projected.indices {
            let p = projected[i], q = projected[(i + 1) % 4]
            let area = abs(p.x * q.y - p.y * q.x)
            if area > 0 {
                zoom = max(zoom, (abs(q.y - p.y) * w + abs(q.x - p.x) * h) / area)
            }
        }
        return projected.map { CGPoint(x: w + zoom * $0.x, y: h + zoom * $0.y) }
    }

    func apply(to image: CIImage) -> CIImage {
        guard self != Self() else { return image }
        let frame = image.extent
        let quad = corners(in: frame.size).map { CIVector(x: frame.minX + $0.x, y: frame.maxY - $0.y) }
        return image.applyingFilter("CIPerspectiveTransform", parameters: [
            "inputTopLeft": quad[0], "inputTopRight": quad[1],
            "inputBottomRight": quad[2], "inputBottomLeft": quad[3]
        ]).cropped(to: frame)
    }
}

private final class RotationDial: UIControl {
    var value: CGFloat = 0 { didSet { setNeedsDisplay() } }
    var limit: CGFloat = 45
    private var start: CGFloat = 0
    private let haptic = UISelectionFeedbackGenerator()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityTraits = .adjustable
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(panDial(_:))))
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(reset)))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        guard let cg = UIGraphicsGetCurrentContext() else { return }
        for i in -20...20 {
            let degrees = CGFloat(i) * 2.25
            guard abs(degrees) <= limit else { continue }
            let x = bounds.midX + (degrees - value) * 4
            let fade = min(1, max(0, min(x, bounds.width - x) / 36))
            let active = degrees >= min(0, value) && degrees <= max(0, value)
            let color = active ? EditorAssets.yellow : UIColor(white: 1, alpha: 0.48)
            cg.setFillColor(color.withAlphaComponent(fade * (active ? 1 : 0.48)).cgColor)
            let height: CGFloat = i % 4 == 0 ? 19 : 11
            cg.fill(CGRect(x: x - 1, y: bounds.midY + 12 - height, width: 2, height: height))
            if i == 0 { cg.fillEllipse(in: CGRect(x: x - 3, y: bounds.midY - 15, width: 6, height: 6)) }
        }
        cg.setFillColor(EditorAssets.yellow.cgColor)
        cg.fill(CGRect(x: bounds.midX - 1, y: bounds.midY - 16, width: 2, height: 28))
    }

    private func change(_ degrees: CGFloat, finished: Bool) {
        let next = max(-limit, min(limit, degrees))
        if Int((next / 2.25).rounded()) != Int((value / 2.25).rounded()) { haptic.selectionChanged() }
        value = abs(next) < 0.5 ? 0 : next
        sendActions(for: finished ? .editingDidEnd : .valueChanged)
    }

    @objc private func panDial(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began: start = value
        case .changed, .ended:
            change(start - pan.translation(in: self).x / 4, finished: pan.state == .ended)
        case .cancelled, .failed: change(start, finished: true)
        default: break
        }
    }

    @objc private func reset() { change(0, finished: true) }
    override func accessibilityIncrement() { change(value + 1, finished: true) }
    override func accessibilityDecrement() { change(value - 1, finished: true) }
}

final class EditorCropPanel: UIView {
    /// 角度按钮和刻度盘的大小不随重置文案变化。
    func preferredHeight(adjustsLineHeightForContent: Bool) -> CGFloat {
        50 + 44 + HYTextLineMetrics.height(for: reset, minimum: 44, enabled: adjustsLineHeightForContent)
    }

    private let dial = RotationDial()
    private let reset = UIButton(type: .system)
    private let keys: [WritableKeyPath<EditorAlignment, CGFloat>] = [\.angle, \.vertical, \.horizontal]
    private let buttons = (0..<3).map { _ in UIButton(type: .system) }
    private let symbols = ["rotate.3d", "perspective.vertical", "perspective.horizontal"]
    private var index = 0
    private var alignment = EditorAlignment()
    var changed: ((EditorAlignment, Bool) -> Void)?
    var onReset: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        for (i, button) in buttons.enumerated() {
            addSubview(button)
            button.layer.borderWidth = 1.5
            button.titleLabel?.font = .monospacedDigitSystemFont(ofSize: 16, weight: .medium)
            button.addAction(UIAction { [weak self] _ in
                self?.index = i
                self?.refresh()
            }, for: .touchUpInside)
        }
        addSubview(dial)
        addSubview(reset)
        dial.addTarget(self, action: #selector(track), for: .valueChanged)
        dial.addTarget(self, action: #selector(end), for: .editingDidEnd)
        reset.tintColor = .white
        reset.addAction(UIAction { [weak self] _ in self?.onReset?() }, for: .touchUpInside)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func update(_ snapshot: HYDesignSnapshot, alignment: EditorAlignment) {
        self.alignment = alignment
        for (i, key) in ["straighten", "vertical", "horizontal"].enumerated() {
            buttons[i].accessibilityLabel = snapshot.text("hy.editor." + key)
        }
        reset.setTitle(snapshot.text("hy.action.reset"), for: .normal)
        reset.titleLabel?.font = snapshot.design.font(HYFont.f15.medium)
        refresh()
    }

    private func refresh() {
        for (i, button) in buttons.enumerated() {
            let degrees = alignment[keyPath: keys[i]]
            let color = i == index ? EditorAssets.yellow : .white
            button.tintColor = color
            button.layer.borderColor = color.withAlphaComponent(i == index ? 1 : 0.35).cgColor
            button.backgroundColor = UIColor.white.withAlphaComponent(0.08)
            button.setImage(degrees == 0 ? UIImage(systemName: symbols[i]) : nil, for: .normal)
            button.setTitle(degrees == 0 ? nil : "\(Int(degrees.rounded()))°", for: .normal)
            button.accessibilityValue = "\(Int(degrees.rounded()))°"
            button.accessibilityTraits = i == index ? [.selected, .button] : .button
        }
        dial.limit = index == 0 ? 45 : 30
        dial.value = alignment[keyPath: keys[index]]
        dial.accessibilityLabel = buttons[index].accessibilityLabel
        dial.accessibilityValue = buttons[index].accessibilityValue
    }

    @objc private func track() { updateAngle(false) }
    @objc private func end() { updateAngle(true) }
    private func updateAngle(_ finished: Bool) {
        alignment[keyPath: keys[index]] = dial.value
        refresh()
        changed?(alignment, finished)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(50, max(38, bounds.height - 84))
        let step = min(71, bounds.width / 3)
        for (i, button) in buttons.enumerated() {
            let direction: CGFloat = effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1
            button.frame = CGRect(x: bounds.midX + direction * CGFloat(i - 1) * step - side / 2,
                                  y: 0, width: side, height: side)
            button.layer.cornerRadius = side / 2
        }
        dial.frame = CGRect(x: 0, y: side, width: bounds.width, height: 44)
        reset.frame = CGRect(x: 0, y: side + 44, width: bounds.width, height: max(0, bounds.height - side - 44))
    }
}
