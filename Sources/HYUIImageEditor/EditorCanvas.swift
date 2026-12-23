import UIKit

final class EditorCanvas: UIView {
    var blurred: UIImage?
    var image: UIImage? { didSet { setNeedsDisplay() } }
    var state = EditorState() { didSet { setNeedsDisplay() } }
    var mode = EditorMode.overview { didSet { setNeedsDisplay() } }
    var brush = EditorBrush.pen
    var color = UIColor.white
    var brushWidth: CGFloat = 0.018
    var lockedRatio: CGFloat?
    var adjusting = false { didSet { setNeedsDisplay() } }
    var onTextEdit: (() -> Void)?
    var selectedText: Int?
    var onCommit: ((EditorState) -> Void)?
    var onTextSelection: (() -> Void)?
    private var initial: EditorState?
    private var handle: MediaCropHandle?
    private var drawing: EditorMark?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        clipsToBounds = true
        contentMode = .redraw
        let pan = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))
        pan.maximumNumberOfTouches = 1
        addGestureRecognizer(pan)
        addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinch(_:))))
        addGestureRecognizer(UIRotationGestureRecognizer(target: self, action: #selector(turn(_:))))
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap(_:))))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private var imageFrame: CGRect {
        guard let image, bounds.width > 20, bounds.height > 20 else { return .zero }
        let crop = mode == .crop ? EditorState.full : state.crop
        let size = image.size
        let inset: CGFloat = mode == .crop ? 20 : 0
        let factor = min((bounds.width - inset) / (size.width * crop.width),
                         (bounds.height - inset) / (size.height * crop.height))
        let width = size.width * factor, height = size.height * factor
        return CGRect(x: bounds.midX - crop.midX * width, y: bounds.midY - crop.midY * height,
                      width: width, height: height)
    }

    override func draw(_ rect: CGRect) {
        let frame = imageFrame
        guard !frame.isEmpty, let context = UIGraphicsGetCurrentContext() else { return }
        let crop = state.crop.mapped(into: frame)
        context.saveGState()
        context.clip(to: mode == .crop ? frame : crop)
        image?.draw(in: frame)
        EditorRenderer.draw(state.marks + (drawing.map { [$0] } ?? []), in: frame, context: context,
                            blurred: blurred, blurFrame: frame)
        context.restoreGState()
        if mode == .crop {
            context.addRect(frame)
            context.addRect(crop)
            context.setFillColor(UIColor.black.withAlphaComponent(0.58).cgColor)
            context.fillPath(using: .evenOdd)
            context.setStrokeColor(UIColor.white.cgColor)
            context.stroke(crop, width: 1)
            let divisions = adjusting ? 9 : 3
            for step in 1..<divisions {
                let i = CGFloat(step) / CGFloat(divisions)
                context.move(to: crop.point(CGPoint(x: i, y: 0)))
                context.addLine(to: crop.point(CGPoint(x: i, y: 1)))
                context.move(to: crop.point(CGPoint(x: 0, y: i)))
                context.addLine(to: crop.point(CGPoint(x: 1, y: i)))
            }
            context.setLineWidth(adjusting ? 0.35 : 0.5)
            context.strokePath()
            for x in [CGFloat(0), 1] {
                for y in [CGFloat(0), 1] {
                    let corner = crop.point(CGPoint(x: x, y: y))
                    let length = min(18, min(crop.width, crop.height) / 3)
                    context.move(to: CGPoint(x: corner.x + (1 - 2 * x) * length, y: corner.y))
                    context.addLine(to: corner)
                    context.addLine(to: CGPoint(x: corner.x, y: corner.y + (1 - 2 * y) * length))
                }
            }
            context.setLineWidth(3)
            context.strokePath()
        } else if mode == .text, let i = selectedText, state.marks.indices.contains(i),
                  let point = state.marks[i].points.first {
            let center = frame.point(point)
            let mark = state.marks[i]
            let font = UIFont.systemFont(ofSize: mark.width * min(frame.width, frame.height), weight: .bold)
            let size = ((mark.text ?? "") as NSString).size(withAttributes: [.font: font])
            context.saveGState()
            context.translateBy(x: center.x, y: center.y)
            context.rotate(by: mark.angle)
            let box = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height).insetBy(dx: -9, dy: -6)
            context.setStrokeColor(UIColor.white.cgColor)
            context.setLineWidth(1.5)
            context.setLineDash(phase: 0, lengths: [5, 5])
            context.addPath(UIBezierPath(roundedRect: box, cornerRadius: 9).cgPath)
            context.strokePath()
            context.setFillColor(EditorAssets.accent.cgColor)
            for x in [box.minX, box.maxX] {
                context.fillEllipse(in: CGRect(x: x - 6, y: -6, width: 12, height: 12))
            }
            context.restoreGState()
        }
    }

    private func fraction(_ point: CGPoint) -> CGPoint {
        let frame = imageFrame
        let crop = state.crop
        return CGPoint(x: max(crop.minX, min(crop.maxX, (point.x - frame.minX) / frame.width)),
                       y: max(crop.minY, min(crop.maxY, (point.y - frame.minY) / frame.height)))
    }

    private func hit(_ point: CGPoint, rect: CGRect) -> MediaCropHandle? {
        let x = min(24, rect.width / 3), y = min(24, rect.height / 3)
        let left = abs(point.x - rect.minX) <= x, right = abs(point.x - rect.maxX) <= x
        let top = abs(point.y - rect.minY) <= y, bottom = abs(point.y - rect.maxY) <= y
        if top && left { return .topLeft }
        if top && right { return .topRight }
        if bottom && left { return .bottomLeft }
        if bottom && right { return .bottomRight }
        if lockedRatio != nil { return nil }
        if left { return .left }
        if right { return .right }
        if top { return .top }
        if bottom { return .bottom }
        return nil
    }

    private func selectText(at point: CGPoint) {
        let frame = imageFrame
        func distance(_ index: Int) -> CGFloat {
            let p = frame.point(state.marks[index].points[0])
            return hypot(point.x - p.x, point.y - p.y)
        }
        selectedText = state.marks.indices.reversed().filter { state.marks[$0].text != nil }
            .min { distance($0) < distance($1) }
        setNeedsDisplay()
        onTextSelection?()
    }

    private var relativeWidth: CGFloat {
        let frame = imageFrame
        let crop = state.crop.mapped(into: frame)
        return brushWidth * min(crop.width, crop.height) / max(1, min(frame.width, frame.height))
    }

    @objc private func tap(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: self)
        guard !imageFrame.isEmpty, state.crop.mapped(into: imageFrame).contains(point) else { return }
        if mode == .text { selectText(at: point); onTextEdit?() }
        if mode == .draw {
            state.marks.append(EditorMark(points: [fraction(point)], color: color, width: relativeWidth, brush: brush))
            onCommit?(state)
        }
    }

    @objc private func drag(_ gesture: UIPanGestureRecognizer) {
        let frame = imageFrame
        guard !frame.isEmpty else { return }
        let point = gesture.location(in: self)
        let delta = gesture.translation(in: self)
        if gesture.state == .began {
            let start = CGPoint(x: point.x - delta.x, y: point.y - delta.y)
            let crop = state.crop.mapped(into: frame)
            guard crop.insetBy(dx: -18, dy: -18).contains(start) else { return }
            switch mode {
            case .crop: handle = hit(start, rect: crop)
            case .draw:
                drawing = EditorMark(points: [fraction(start)], color: color, width: relativeWidth, brush: brush)
            case .text: selectText(at: start)
            case .overview, .adjust: return
            }
            initial = state
        }
        guard let initial else { return }
        switch mode {
        case .crop:
            let rect = initial.crop.mapped(into: frame)
            var proposed: CGRect
            if let handle {
                proposed = mediaCropResizedFrame(rect, handle: handle, translation: delta, aspectRatio: lockedRatio)
                if proposed.width > frame.width || proposed.height > frame.height {
                    let scale = min(frame.width / proposed.width, frame.height / proposed.height)
                    proposed.size = CGSize(width: proposed.width * scale, height: proposed.height * scale)
                }
            } else {
                proposed = rect.offsetBy(dx: delta.x, dy: delta.y)
            }
            proposed.origin.x = min(frame.maxX - proposed.width, max(frame.minX, proposed.minX))
            proposed.origin.y = min(frame.maxY - proposed.height, max(frame.minY, proposed.minY))
            state.crop = proposed.relative(to: frame).intersection(EditorState.full)
        case .draw:
            drawing?.points.append(fraction(point))
            setNeedsDisplay()
        case .text:
            if let i = selectedText, initial.marks.indices.contains(i) {
                let start = frame.point(initial.marks[i].points[0])
                state.marks[i].points = [fraction(CGPoint(x: start.x + delta.x, y: start.y + delta.y))]
            }
        case .overview, .adjust: break
        }
        finishGesture(gesture)
    }

    @objc private func pinch(_ gesture: UIPinchGestureRecognizer) {
        guard mode == .text || mode == .crop, !imageFrame.isEmpty else { return }
        if gesture.state == .began { initial = state }
        guard let initial else { return }
        if mode == .text, let i = selectedText, initial.marks.indices.contains(i) {
            state.marks[i].width = min(1, max(0.005, initial.marks[i].width * gesture.scale))
        } else if mode == .crop {
            let rect = initial.crop
            let scale = max(max(rect.width, rect.height), min(gesture.scale, min(rect.width, rect.height) / 0.05))
            let width = rect.width / scale, height = rect.height / scale
            state.crop = CGRect(x: min(1 - width, max(0, rect.midX - width / 2)),
                                y: min(1 - height, max(0, rect.midY - height / 2)), width: width, height: height)
        }
        finishGesture(gesture)
    }

    @objc private func turn(_ gesture: UIRotationGestureRecognizer) {
        guard mode == .text, let i = selectedText, state.marks.indices.contains(i) else { return }
        if gesture.state == .began { initial = state }
        guard let initial else { return }
        state.marks[i].angle = initial.marks[i].angle + gesture.rotation
        finishGesture(gesture)
    }

    private func finishGesture(_ gesture: UIGestureRecognizer) {
        switch gesture.state {
        case .ended:
            if let drawing { state.marks.append(drawing) }
            drawing = nil
            initial = nil
            onCommit?(state)
        case .cancelled, .failed:
            drawing = nil
            if let initial { state = initial }
            initial = nil
        default: break
        }
    }
}
