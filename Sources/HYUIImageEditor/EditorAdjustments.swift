import UIKit
import HYUIDesign

enum AdjustmentTab: Int, CaseIterable {
    case adjustments, tint, blur, curves

    var tools: [EditorToolKey] {
        switch self {
        case .adjustments: return EditorToolKey.adjustmentToolsKeys.filter { $0 != .blur && $0 != .curves && $0 != .tint }
        case .tint: return [.warmth, .tint]
        case .blur: return [.blur]
        case .curves: return [.curves]
        }
    }
}

/// 数值从零点向两侧延伸，细轨道保留整行可拖动区域。
private final class AdjustmentRow: UIView {
    let slider = UISlider()
    let title = HYAdaptiveLabel()
    let number = UILabel()
    let key: EditorToolKey
    private let track = UIView()
    private let fill = UIView()
    private let zero = UIView()
    var changed: ((EditorToolKey, Float, Bool) -> Void)?

    init(_ key: EditorToolKey) {
        self.key = key
        super.init(frame: .zero)
        for child in [track, fill, zero, slider, title, number] { addSubview(child) }
        let range = mediaEditorAdjustmentToolRange(key)
        slider.minimumValue = range.minValue
        slider.maximumValue = range.maxValue
        slider.minimumTrackTintColor = .clear
        slider.maximumTrackTintColor = .clear
        track.backgroundColor = UIColor.white.withAlphaComponent(0.16)
        fill.backgroundColor = EditorAssets.yellow
        zero.backgroundColor = .white
        slider.semanticContentAttribute = .forceLeftToRight
        let thumb = UIGraphicsImageRenderer(size: CGSize(width: 22, height: 22)).image { renderer in
            UIColor.white.setFill()
            renderer.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: 22, height: 22))
        }
        slider.setThumbImage(thumb, for: .normal)
        slider.addTarget(self, action: #selector(update), for: .valueChanged)
        slider.addTarget(self, action: #selector(end), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        number.textColor = EditorAssets.yellow
        title.textAlignment = .center
        number.textAlignment = .right
        title.adjustsFontSizeToFitWidth = true
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(reset))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func configure(_ snapshot: HYDesignSnapshot, value: Float) {
        title.text = snapshot.text("hy.editor.\(key)")
        title.font = snapshot.design.font(HYFont.f13.bold)
        number.font = .monospacedDigitSystemFont(ofSize: min(18, title.font.pointSize), weight: .medium)
        slider.accessibilityLabel = title.text
        if !slider.isTracking { slider.value = value }
        refresh()
    }

    @objc private func reset() { slider.value = 0; end() }
    @objc private func update() { report(!slider.isTracking) }
    @objc private func end() { report(true) }

    private func report(_ finished: Bool) {
        refresh()
        changed?(key, (slider.value * 100).rounded() / 100, finished)
    }

    private func refresh() {
        let n = Int((slider.value * 100).rounded())
        title.textColor = n == 0 ? .gray : .white
        number.text = n == 0 ? "" : (n > 0 ? "+\(n)" : "\(n)")
        slider.accessibilityValue = "\(n)"
        setNeedsLayout()
    }

    func titleHeight(width: CGFloat) -> CGFloat {
        title.lineHeight(minimum: 22, width: max(0, width - 116))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = max(0, bounds.width - 56)
        let height = titleHeight(width: bounds.width)
        let offset = height - 22
        title.frame = CGRect(x: 58, y: 0, width: max(0, bounds.width - 116), height: height)
        number.frame = CGRect(x: bounds.width - 85, y: 0, width: 57, height: height)
        slider.frame = CGRect(x: 28, y: 10 + offset, width: width, height: 44)
        let line = slider.trackRect(forBounds: slider.bounds)
        func x(_ value: Float) -> CGFloat {
            slider.frame.minX + slider.thumbRect(forBounds: slider.bounds, trackRect: line, value: value).midX
        }
        let start = x(0), end = x(slider.value)
        track.frame = CGRect(x: x(slider.minimumValue), y: 31 + offset, width: max(0, x(slider.maximumValue) - x(slider.minimumValue)), height: 2)
        fill.frame = CGRect(x: min(start, end), y: 31 + offset, width: abs(start - end), height: 2)
        zero.frame = CGRect(x: start - 1, y: 28 + offset, width: 2, height: 8)
    }
}

final class EditorAdjustments: UIScrollView {
    var adjustsLineHeightForContent = true
    private var rows: [AdjustmentRow] = []
    var changed: ((EditorToolKey, Float, Bool) -> Void)?

    func update(snapshot: HYDesignSnapshot, state: EditorState, tab: AdjustmentTab) {
        if rows.map(\.key) != tab.tools {
            rows.forEach { $0.removeFromSuperview() }
            rows = tab.tools.map { key in
                let row = AdjustmentRow(key)
                row.title.adjustsLineHeightForContent = adjustsLineHeightForContent
                row.changed = { [weak self] key, value, end in self?.changed?(key, value, end) }
                addSubview(row)
                return row
            }
            contentOffset = .zero
            contentInsetAdjustmentBehavior = .never
            delaysContentTouches = false
            indicatorStyle = .white
        }
        rows.forEach { $0.configure(snapshot, value: state.values[$0.key] ?? 0) }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // 只移动超高标题下方的滑轨，保留原有的触摸范围和行间距。
        let heights = rows.map { $0.titleHeight(width: bounds.width) + 34 }
        let height = heights.reduce(0, +)
        let top = max(6, (bounds.height - height) / 2)
        var y = top
        for (row, step) in zip(rows, heights) {
            row.frame = CGRect(x: 0, y: y, width: bounds.width, height: step - 2)
            y += step
        }
        contentSize = CGSize(width: bounds.width, height: height + top * 2)
    }
}
