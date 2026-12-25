import UIKit
import HYUIDesign

/// 对应上游 DrawingUI 的笔身、笔尖、阴影三层。选中时笔身抬起，上下拖动改变粗细。
private final class BrushButton: UIButton {
    let brush: EditorBrush
    private let body = UIImageView()
    private let shadow = UIImageView()
    private let tip = UIImageView()
    private let band = UIView()
    private var thickness: CGFloat = 0
    var dragged: ((CGFloat) -> Void)?

    init(brush: EditorBrush) {
        self.brush = brush
        super.init(frame: .zero)
        let name = "Tool" + brush.rawValue.capitalized
        body.image = EditorAssets.image(name) ?? UIImage(systemName: "pencil")
        shadow.image = EditorAssets.image(name + "Shadow")
        let image = EditorAssets.image(name + "Tip")
        tip.image = brush == .blur ? image : image?.withRenderingMode(.alwaysTemplate)
        addSubview(shadow)
        if brush == .pen || brush == .arrow {
            addSubview(body)
            addSubview(tip)
        } else {
            addSubview(tip)
            addSubview(body)
        }
        band.isUserInteractionEnabled = false
        band.isHidden = brush == .eraser || brush == .blur
        addSubview(band)
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(pan(_:))))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    @objc private func pan(_ gesture: UIPanGestureRecognizer) {
        guard gesture.state == .changed else { return }
        dragged?(-gesture.translation(in: self).y / 2000)
        gesture.setTranslation(.zero, in: self)
    }

    func update(color: UIColor, width: CGFloat, active: Bool) {
        tip.tintColor = color
        band.backgroundColor = color
        let animate = isSelected != active && window != nil && !UIAccessibility.isReduceMotionEnabled
        isSelected = active
        thickness = width
        accessibilityValue = "\(Int((width * 1000).rounded()))"
        setNeedsLayout()
        if animate {
            UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.78, initialSpringVelocity: 0,
                           options: [.beginFromCurrentState, .allowUserInteraction]) { self.layoutIfNeeded() }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = min(40, bounds.width)
        let region = CGRect(x: (bounds.width - w) / 2, y: isSelected ? 0 : 20, width: w, height: w * 4.4)
        body.frame = region
        tip.frame = region
        shadow.frame = region.insetBy(dx: -4, dy: 0)
        band.frame = CGRect(x: region.minX + 3, y: region.minY + w * 1.57, width: max(0, w - 6),
                            height: 2 + thickness * 115)
    }
}

final class EditorPaintPanel: UIView {
    private static let colors: [(String, UIColor)] = [
        ("white", .white), ("black", .black), ("red", .systemRed), ("orange", .systemOrange),
        ("yellow", .systemYellow), ("green", .systemGreen), ("blue", .systemBlue), ("purple", .systemPurple)
    ]
    private var displayedColor: UIColor?
    private let swatches = colors.map { _ in UIButton(type: .custom) }
    private let brushes = EditorBrush.allCases.map(BrushButton.init)
    private let rack = UIView()
    private let widthSlider = UISlider()
    private let textControls = UIView()
    private let add = UIButton(type: .system)
    private let edit = UIButton(type: .system)
    private let remove = UIButton(type: .system)
    var onColor: ((UIColor) -> Void)?
    var onBrush: ((EditorBrush, CGFloat) -> Void)?
    var onWidth: ((CGFloat) -> Void)?
    var onText: ((Bool) -> Void)?
    var onRemove: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(rack)
        rack.clipsToBounds = true
        for button in brushes {
            rack.addSubview(button)
            let brush = button.brush
            button.addAction(UIAction { [weak self] _ in self?.onBrush?(brush, 0) }, for: .touchUpInside)
            button.dragged = { [weak self] delta in self?.onBrush?(brush, delta) }
        }
        for (i, button) in swatches.enumerated() {
            let color = Self.colors[i].1
            button.addAction(UIAction { [weak self] _ in self?.onColor?(color) }, for: .touchUpInside)
            addSubview(button)
        }
        widthSlider.minimumValue = 0.003
        widthSlider.maximumValue = 0.1
        widthSlider.minimumTrackTintColor = .white
        widthSlider.maximumTrackTintColor = UIColor.white.withAlphaComponent(0.22)
        widthSlider.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.onWidth?(CGFloat(self.widthSlider.value))
        }, for: .valueChanged)
        addSubview(widthSlider)
        addSubview(textControls)
        for button in [add, edit, remove] {
            button.tintColor = .white
            textControls.addSubview(button)
        }
        add.setImage(EditorAssets.icon("AddText", fallback: "text.badge.plus"), for: .normal)
        edit.setImage(UIImage(systemName: "pencil"), for: .normal)
        remove.setImage(UIImage(systemName: "trash"), for: .normal)
        add.addAction(UIAction { [weak self] _ in self?.onText?(false) }, for: .touchUpInside)
        edit.addAction(UIAction { [weak self] _ in self?.onText?(true) }, for: .touchUpInside)
        remove.addAction(UIAction { [weak self] _ in self?.onRemove?() }, for: .touchUpInside)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func update(_ snapshot: HYDesignSnapshot, canvas: EditorCanvas) {
        let text = canvas.mode == .text
        rack.isHidden = text
        widthSlider.isHidden = text
        textControls.isHidden = !text
        add.accessibilityLabel = snapshot.text("hy.editor.addText")
        edit.accessibilityLabel = snapshot.text("hy.action.edit")
        remove.accessibilityLabel = snapshot.text("hy.action.delete")
        edit.isEnabled = canvas.selectedText != nil
        remove.isEnabled = edit.isEnabled
        widthSlider.accessibilityLabel = snapshot.text("hy.editor.width")
        widthSlider.value = Float(canvas.brushWidth)
        for button in brushes {
            button.accessibilityLabel = snapshot.text("hy.editor." + button.brush.rawValue)
            button.update(color: canvas.color, width: canvas.brushWidth, active: canvas.brush == button.brush)
        }
        let refreshSwatches = displayedColor != canvas.color
        displayedColor = canvas.color
        for (i, button) in swatches.enumerated() {
            let (name, color) = Self.colors[i]
            button.accessibilityLabel = snapshot.text("hy.editor." + name)
            guard refreshSwatches else { continue }
            let active = color.isEqual(canvas.color)
            button.accessibilityTraits = active ? [.button, .selected] : .button
            let image = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32)).image { c in
                c.cgContext.setFillColor(color.cgColor)
                c.cgContext.fillEllipse(in: CGRect(x: 5, y: 5, width: 22, height: 22))
                c.cgContext.setStrokeColor(UIColor.white.withAlphaComponent(active ? 1 : 0.36).cgColor)
                c.cgContext.setLineWidth(active ? 2 : 1)
                c.cgContext.strokeEllipse(in: active ? CGRect(x: 1, y: 1, width: 30, height: 30)
                                                    : CGRect(x: 5, y: 5, width: 22, height: 22))
            }
            button.setImage(image, for: .normal)
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        func row(_ buttons: [UIButton], width: CGFloat, height: CGFloat) {
            let w = width / CGFloat(buttons.count)
            for (i, button) in buttons.enumerated() {
                let slot = rtl ? buttons.count - i - 1 : i
                button.frame = CGRect(x: CGFloat(slot) * w, y: 0, width: w, height: height)
            }
        }
        row(swatches, width: bounds.width, height: 44)
        widthSlider.frame = CGRect(x: 26, y: 42, width: max(0, bounds.width - 52), height: 36)
        rack.frame = CGRect(x: 0, y: 80, width: bounds.width, height: max(0, bounds.height - 80))
        row(brushes, width: rack.bounds.width, height: rack.bounds.height)
        textControls.frame = CGRect(x: 0, y: 44, width: bounds.width, height: 48)
        row([add, edit, remove], width: bounds.width, height: 48)
    }
}
