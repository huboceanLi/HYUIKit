import UIKit
import HYUIDesign

enum EditorAssets {
    static let accent = UIColor(red: 0, green: 136 / 255, blue: 1, alpha: 1)
    static let yellow = UIColor(red: 1, green: 211 / 255, blue: 0, alpha: 1)
    static let bundle: Bundle? = {
        for base in [Bundle(for: MediaToolbar.self), .main] {
            if let url = base.url(forResource: "HYUIImageEditorResources", withExtension: "bundle"),
               let bundle = Bundle(url: url) { return bundle }
        }
        return nil
    }()

    static func image(_ name: String) -> UIImage? {
        guard let bundle else { return nil }
        return UIImage(named: name, in: bundle, compatibleWith: nil)
    }

    static func icon(_ name: String, fallback: String) -> UIImage? {
        (image(name) ?? UIImage(systemName: fallback))?.withRenderingMode(.alwaysTemplate)
    }
}

final class EditorCapsule: UIVisualEffectView {
    func apply(_ snapshot: HYDesignSnapshot, accent: Bool = false) {
        overrideUserInterfaceStyle = .dark
        let material = snapshot.design.theme.material
        let solid = material == .solid || UIAccessibility.isReduceTransparencyEnabled
        let color = accent ? EditorAssets.accent : UIColor(white: 0.18, alpha: 1)
        clipsToBounds = true
        backgroundColor = .clear
        layer.borderColor = UIColor.white.withAlphaComponent(0.14).cgColor
        layer.borderWidth = 0
        #if compiler(>=6.2)
        if #available(iOS 26, *), !solid, material != .blur {
            let glass = UIGlassEffect(style: .regular)
            glass.isInteractive = true
            if accent { glass.tintColor = color }
            effect = glass
            cornerConfiguration = .capsule()
            return
        }
        #endif
        layer.borderWidth = 0.5
        effect = solid ? nil : UIBlurEffect(style: .systemMaterialDark)
        backgroundColor = color.withAlphaComponent(solid ? 1 : (accent ? 0.95 : 0.68))
        if accent { effect = nil }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = min(bounds.width, bounds.height) * 0.5
    }
}

/// 选择器与独立编辑器共用工具栏，业务调用方仍使用 HYImageEditor.show。
@_spi(HYMedia) public final class MediaToolbar: UIView {
    private let left = EditorCapsule()
    private let middleCapsule = EditorCapsule()
    private let right = EditorCapsule()
    private let strip = UIScrollView()
    private var items: [UIButton] = []
    private let close = UIButton(type: .system)
    private let done = UIButton(type: .system)
    public var onClose: (() -> Void)?
    public var onDone: (() -> Void)?
    public var onTool: ((HYImageEditor.Entry) -> Void)?
    public var canFinish: Bool {
        get { done.isEnabled }
        set { done.isEnabled = newValue; right.alpha = newValue ? 1 : 0.45 }
    }
    public var vertical = false { didSet { if oldValue != vertical { setNeedsLayout() } } }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        for capsule in [left, middleCapsule, right] { addSubview(capsule) }
        left.contentView.addSubview(close)
        right.contentView.addSubview(done)
        middleCapsule.contentView.addSubview(strip)
        strip.showsVerticalScrollIndicator = false
        strip.showsHorizontalScrollIndicator = false
        strip.delaysContentTouches = false
        strip.contentInsetAdjustmentBehavior = .never
        close.addAction(UIAction { [weak self] _ in self?.onClose?() }, for: .touchUpInside)
        done.addAction(UIAction { [weak self] _ in self?.onDone?() }, for: .touchUpInside)
        close.tintColor = .white
        done.tintColor = .white
        close.accessibilityIdentifier = "hy.editor.cancel"
        done.accessibilityIdentifier = "hy.editor.done"
        done.setImage(EditorAssets.icon("Done", fallback: "checkmark"), for: .normal)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    public func overview(_ snapshot: HYDesignSnapshot, back: Bool, editable: Bool = true) {
        let tools: [(HYImageEditor.Entry, String, String, String)] = [
            (.crop, "hy.editor.crop", "Crop", "crop"),
            (.paint, "hy.editor.draw", "Pencil", "pencil.tip"),
            (.adjust, "hy.editor.adjust", "Adjustments", "slider.horizontal.3")
        ]
        let buttons = tools.map { tool, key, icon, symbol in
            let button = UIButton(type: .system)
            button.accessibilityIdentifier = key
            button.accessibilityLabel = snapshot.text(key)
            button.tintColor = .white
            button.setImage(EditorAssets.icon(icon, fallback: symbol), for: .normal)
            button.addAction(UIAction { [weak self] _ in self?.onTool?(tool) }, for: .touchUpInside)
            return button
        }
        configure(snapshot, buttons: editable ? buttons : [], back: back)
    }

    func configure(_ snapshot: HYDesignSnapshot, buttons: [UIButton], back: Bool = false) {
        left.apply(snapshot)
        middleCapsule.apply(snapshot)
        right.apply(snapshot, accent: true)
        close.setImage(back ? EditorAssets.icon("Back", fallback: "chevron.left")?.imageFlippedForRightToLeftLayoutDirection()
                       : EditorAssets.icon("Close", fallback: "xmark"), for: .normal)
        close.accessibilityLabel = snapshot.text(back ? "hy.action.back" : "hy.action.cancel")
        done.accessibilityLabel = snapshot.text("hy.action.done")
        items.forEach { $0.removeFromSuperview() }
        items = buttons
        middleCapsule.isHidden = items.isEmpty
        items.forEach { strip.addSubview($0) }
        setNeedsLayout()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let length = vertical ? bounds.height : bounds.width
        let rtl = !vertical && effectiveUserInterfaceLayoutDirection == .rightToLeft
        let gap: CGFloat = 10
        let widths = items.map { max(44, $0.intrinsicContentSize.width + 8) }
        let total = widths.reduce(0, +) + CGFloat(max(0, items.count - 1)) * gap + 10
        let inset = min(26, max(0, (length - 104 - total) / 2))
        let middle = max(0, min(total, length - 104 - inset * 2))
        func capsule(_ start: CGFloat, _ size: CGFloat) -> CGRect {
            if vertical { return CGRect(x: bounds.midX - 22, y: start, width: 44, height: size) }
            return CGRect(x: rtl ? length - start - size : start, y: bounds.midY - 22, width: size, height: 44)
        }
        left.frame = capsule(inset, 44)
        right.frame = capsule(length - inset - 44, 44)
        middleCapsule.frame = capsule((length - middle) / 2, middle)
        close.frame = left.bounds
        done.frame = right.bounds
        strip.frame = middleCapsule.bounds
        let previous = strip.contentSize
        strip.contentSize = vertical ? CGSize(width: 44, height: total) : CGSize(width: total, height: 44)
        if strip.contentSize != previous { strip.contentOffset = CGPoint(x: rtl ? max(0, total - middle) : 0, y: 0) }
        var offset: CGFloat = 5
        for (button, width) in zip(items, widths) {
            button.frame = vertical ? CGRect(x: 0, y: offset, width: 44, height: width)
                : CGRect(x: rtl ? total - offset - width : offset, y: 0, width: width, height: 44)
            offset += width + gap
        }
    }
}
