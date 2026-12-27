import UIKit
import HYUIDesign

final class EditorController: UIViewController, UITextFieldDelegate, UIGestureRecognizerDelegate {
    private let renderer: EditorRenderer
    private let source: HYDesignContext
    private let entry: HYImageEditor.Entry
    private var snapshot: HYDesignSnapshot { source.snapshot }
    private var history: EditorHistory
    private var baseline: EditorHistory?
    private let canvas = EditorCanvas()
    private let toolbar = MediaToolbar()
    private let crop = EditorCropPanel()
    private let adjust = EditorAdjustments()
    private let paint = EditorPaintPanel()
    private let actions = EditorCapsule()
    private let undo = UIButton(type: .system)
    private let redo = UIButton(type: .system)
    private let reset = UIButton(type: .system)
    private let original = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .large)
    private let shade = UIView()
    private let field = UITextField()
    private var editingIndex: Int?
    private var adjustmentTab = AdjustmentTab.adjustments
    private var ratio: MediaCropAspectPreset?
    private var exporting = false
    private var serial = 0
    private let queue = DispatchQueue(label: "HYUIImageEditor.render", qos: .userInitiated)
    private var pending: DispatchWorkItem?
    private var typing: Bool { !field.isHidden }

    init(renderer: EditorRenderer, draft: HYImageEditor.Draft, source: HYDesignContext,
         entry: HYImageEditor.Entry = .overview, adjustsLineHeightForContent: Bool = true) {
        self.renderer = renderer
        self.source = source
        self.entry = entry
        history = EditorHistory(draft.state)
        super.init(nibName: nil, bundle: nil)
        adjust.adjustsLineHeightForContent = adjustsLineHeightForContent
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        view.tintColor = .white
        original.backgroundColor = .black
        original.contentMode = .scaleAspectFit
        original.image = renderer.original
        original.isHidden = true
        canvas.accessibilityIdentifier = "hy.editor.canvas"
        canvas.state = history.current
        canvas.onCommit = { [weak self] in self?.commitPreview($0) }
        canvas.onTextSelection = { [weak self] in self?.updatePaint() }
        canvas.onTextEdit = { [weak self] in self?.beginText(edit: true) }
        let compare = UILongPressGestureRecognizer(target: self, action: #selector(compare(_:)))
        compare.delegate = self
        compare.minimumPressDuration = 0.25
        canvas.addGestureRecognizer(compare)
        toolbar.onTool = { [weak self] in self?.enter($0) }
        toolbar.onClose = { [weak self] in self?.closeTool() }
        toolbar.onDone = { [weak self] in self?.confirmTool() }
        for button in [undo, redo, reset] {
            actions.contentView.addSubview(button)
            button.tintColor = .white
        }
        undo.setImage(EditorAssets.icon("Undo", fallback: "arrow.uturn.backward"), for: .normal)
        redo.setImage(EditorAssets.icon("Redo", fallback: "arrow.uturn.forward"), for: .normal)
        reset.setImage(UIImage(systemName: "arrow.counterclockwise"), for: .normal)
        undo.addAction(UIAction { [weak self] _ in self?.history.undo(); self?.restore() }, for: .touchUpInside)
        redo.addAction(UIAction { [weak self] _ in self?.history.redo(); self?.restore() }, for: .touchUpInside)
        reset.addAction(UIAction { [weak self] _ in self?.commit(EditorState()); self?.restore() }, for: .touchUpInside)
        crop.changed = { [weak self] alignment, finished in
            guard let self else { return }
            self.canvas.adjusting = !finished
            self.canvas.state.alignment = alignment
            self.renderPreview()
            if finished { self.commitPreview(self.canvas.state) }
        }
        crop.onReset = { [weak self] in self?.resetCrop() }
        adjust.changed = { [weak self] key, value, finished in
            guard let self else { return }
            self.canvas.state.adjust(key, to: value)
            self.renderPreview()
            if finished { self.commitPreview(self.canvas.state) }
        }
        setupPaint()
        for item in [canvas, original, actions, crop, adjust, paint, shade, field, toolbar, spinner] {
            view.addSubview(item)
        }
        enter(entry, animated: false)
        source.bind(self, key: "editor") { page, snapshot, _ in
            // 媒体工作区始终使用黑底。文案、字号、方向及玻璃偏好继续跟随当前作用域。
            page.view.semanticContentAttribute = snapshot.localization.semantic
            page.view.overrideUserInterfaceStyle = .dark
            page.refresh()
        }
        NotificationCenter.default.addObserver(self, selector: #selector(refresh),
            name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)
        renderPreview()
    }

    private func setupPaint() {
        shade.backgroundColor = UIColor.black.withAlphaComponent(0.56)
        field.delegate = self
        if adjust.adjustsLineHeightForContent {
            field.addAction(UIAction { [weak self] _ in self?.view.setNeedsLayout() }, for: .editingChanged)
        }
        field.keyboardAppearance = .dark
        field.returnKeyType = .done
        field.textAlignment = .center
        field.tintColor = EditorAssets.yellow
        field.adjustsFontSizeToFitWidth = true
        field.minimumFontSize = 14
        field.isHidden = true
        shade.isHidden = true
        field.accessibilityIdentifier = "hy.editor.textInput"
        paint.onColor = { [weak self] color in
            guard let self else { return }
            self.canvas.color = color
            if self.canvas.mode == .text, let i = self.canvas.selectedText {
                var state = self.history.current
                state.marks[i].color = color
                self.commit(state)
            } else { self.updatePaint() }
        }
        paint.onBrush = { [weak self] brush, delta in
            guard let self else { return }
            self.canvas.brush = brush
            self.canvas.brushWidth = max(0.003, min(0.1, self.canvas.brushWidth + delta))
            if brush == .blur && self.canvas.blurred == nil && delta == 0 { self.renderPreview() }
            self.updatePaint()
        }
        paint.onWidth = { [weak self] value in
            self?.canvas.brushWidth = value
            self?.updatePaint()
        }
        paint.onText = { [weak self] edit in self?.beginText(edit: edit) }
        paint.onRemove = { [weak self] in
            guard let self, let i = self.canvas.selectedText else { return }
            var state = self.history.current
            state.marks.remove(at: i)
            self.canvas.selectedText = nil
            self.commit(state)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let area = HYViewport.resolve(in: view).frame
        let rtl = view.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let landscape = area.width > area.height * 1.25 && area.width > 540 && !typing
        let panel: UIView?
        let height: CGFloat
        switch canvas.mode {
        case .overview: panel = nil; height = 0
        case .crop:
            panel = crop
            height = crop.preferredHeight(adjustsLineHeightForContent: adjust.adjustsLineHeightForContent)
        case .adjust: panel = adjust; height = min(180, max(64, area.height * 0.33))
        case .draw: panel = paint; height = 164
        case .text: panel = paint; height = typing ? 0 : 94
        }
        toolbar.vertical = landscape
        var frame = area
        if landscape {
            let w = panel == nil ? 0 : min(340, area.width * 0.39)
            toolbar.frame = CGRect(x: rtl ? area.minX : area.maxX - 54, y: area.minY, width: 54, height: area.height)
            let h = canvas.mode == .adjust ? area.height : min(height, area.height)
            panel?.frame = CGRect(x: rtl ? toolbar.frame.maxX + 6 : toolbar.frame.minX - w - 6,
                                  y: area.midY - h / 2, width: w, height: h)
            frame.size.width = max(0, area.width - 60 - w)
            if rtl { frame.origin.x = area.maxX - frame.width }
        } else {
            let w = min(540, area.width)
            toolbar.frame = CGRect(x: area.midX - w / 2, y: area.maxY - 49, width: w, height: 49)
            panel?.frame = CGRect(x: area.midX - w / 2, y: toolbar.frame.minY - height - 6, width: w, height: height)
            frame.size.height = max(0, area.height - 55 - height)
        }
        actions.frame = CGRect(x: rtl ? frame.maxX - 146 : frame.minX + 10, y: frame.minY + 5, width: 136, height: 44)
        // 在手势开始前就留好空间，首笔或首次裁剪后出现的工具不会遮住手柄，也不会移动图片。
        if [.crop, .draw, .text].contains(canvas.mode), frame.height > 145, !typing {
            frame.origin.y += 50
            frame.size.height -= 50
        }
        canvas.frame = frame
        original.frame = frame
        for (i, button) in [undo, redo, reset].enumerated() {
            button.frame = CGRect(x: 2 + CGFloat(rtl ? 2 - i : i) * 44, y: 0, width: 44, height: 44)
        }
        shade.frame = view.bounds
        var fieldHeight: CGFloat = 64
        if typing, adjust.adjustsLineHeightForContent, let font = field.font {
            fieldHeight = HYTextLineMetrics.height(for: field.text ?? "", font: font, minimum: fieldHeight)
        }
        field.frame = CGRect(x: frame.minX + 16, y: frame.midY - fieldHeight / 2,
                             width: max(0, frame.width - 32), height: fieldHeight)
        spinner.center = CGPoint(x: frame.midX, y: frame.midY)
    }

    private func enter(_ tool: HYImageEditor.Entry, animated: Bool = true) {
        switch tool {
        case .overview: canvas.mode = .overview
        case .crop: canvas.mode = .crop
        case .paint: canvas.mode = .draw
        case .adjust: canvas.mode = .adjust
        }
        baseline = tool == .overview ? nil : history
        adjustmentTab = .adjustments
        switchPanel(animated: animated)
    }

    private func switchPanel(animated: Bool = true) {
        refresh()
        let duration = animated && !UIAccessibility.isReduceMotionEnabled ? 0.26 : 0
        UIView.animate(withDuration: duration, delay: 0, options: [.beginFromCurrentState, .curveEaseInOut]) {
            self.view.layoutIfNeeded()
        }
        if duration > 0 {
            let transition = CATransition()
            transition.type = .fade
            transition.duration = 0.18
            toolbar.layer.add(transition, forKey: "tools")
        }
    }

    private func closeTool() {
        if typing { finishText(save: false); return }
        guard entry == .overview, let baseline else { cancel(); return }
        history = baseline
        restore()
        enter(.overview)
    }

    private func confirmTool() {
        if typing { finishText(save: true); return }
        if entry == .overview && canvas.mode != .overview { enter(.overview) }
        else { done() }
    }

    @objc private func refresh() {
        let value = snapshot
        crop.isHidden = canvas.mode != .crop
        adjust.isHidden = canvas.mode != .adjust
        paint.isHidden = typing || (canvas.mode != .draw && canvas.mode != .text)
        actions.apply(value)
        undo.accessibilityLabel = value.text("hy.editor.undo")
        redo.accessibilityLabel = value.text("hy.editor.redo")
        reset.accessibilityLabel = value.text("hy.action.reset")
        field.font = value.design.font(HYFont.size(32).bold)
        field.accessibilityLabel = value.text("hy.editor.addText")
        updateActions()
        if typing {
            toolbar.configure(value, buttons: [])
        } else {
            switch canvas.mode {
            case .overview: toolbar.overview(value, back: false)
            case .crop:
                crop.update(value, alignment: canvas.state.alignment)
                toolbar.configure(value, buttons: cropButtons())
            case .adjust:
                adjust.update(snapshot: value, state: canvas.state, tab: adjustmentTab)
                let names = ["Adjustments", "Tint", "Blur", "Curves"]
                let keys = ["adjust", "tint", "blur", "curves"]
                let icons = ["slider.horizontal.3", "paintpalette", "drop", "chart.xyaxis.line"]
                let buttons = AdjustmentTab.allCases.map { item in
                    let i = item.rawValue
                    return button("hy.editor." + keys[i], names[i], icons[i], active: item == adjustmentTab) { page in
                        page.adjustmentTab = item
                        page.refresh()
                    }
                }
                toolbar.configure(value, buttons: buttons)
            case .draw, .text:
                updatePaint()
                toolbar.configure(value, buttons: paintButtons())
            }
        }
        view.setNeedsLayout()
    }

    private func updateActions() {
        undo.isEnabled = history.canUndo
        redo.isEnabled = history.canRedo
        reset.isEnabled = history.current != EditorState()
        actions.isHidden = typing || (!undo.isEnabled && !redo.isEnabled && !reset.isEnabled)
    }

    private func button(_ key: String, _ name: String, _ fallback: String, active: Bool = false,
                        action: @escaping (EditorController) -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.accessibilityIdentifier = key
        button.accessibilityLabel = snapshot.text(key)
        button.tintColor = active ? EditorAssets.yellow : .white
        if active { button.accessibilityTraits.insert(.selected) }
        button.setImage(EditorAssets.icon(name, fallback: fallback), for: .normal)
        button.addAction(UIAction { [weak self] _ in if let self { action(self) } }, for: .touchUpInside)
        return button
    }

    private func cropButtons() -> [UIButton] {
        let rotate = button("hy.editor.rotate", "Rotate", "rotate.left") { page in
            var state = page.history.current
            state.rotate()
            if let value = page.canvas.lockedRatio { page.canvas.lockedRatio = 1 / value }
            page.commit(state)
        }
        let mirror = button("hy.editor.mirror", "Mirror", "arrow.left.and.right", active: canvas.state.mirrored) { page in
            var state = page.history.current
            state.mirror()
            page.commit(state)
        }
        let aspect = button("hy.editor.ratio", "AspectRatio", "aspectratio", active: ratio != nil) { _ in }
        let size = history.current.size(for: renderer.size)
        let free = UIAction(title: snapshot.text("hy.editor.free"), state: ratio == nil ? .on : .off) { [weak self] _ in
            self?.ratio = nil
            self?.canvas.lockedRatio = nil
            self?.refresh()
        }
        let presets = mediaCropAspectPresets.map { preset in
            let title = mediaCropPresetTitle(preset, displayedSize: size,
                strings: (snapshot.text("hy.editor.originalRatio"), snapshot.text("hy.editor.square")))
            return UIAction(title: title, state: ratio == preset ? .on : .off) { [weak self] _ in
                guard let self else { return }
                var state = self.history.current
                let value: CGFloat
                switch preset {
                case .original: value = size.height / size.width
                case .square: value = 1
                case let .ratio(a, b): value = size.width >= size.height ? CGFloat(b) / CGFloat(a) : CGFloat(a) / CGFloat(b)
                }
                self.ratio = preset
                self.canvas.lockedRatio = value
                state.setRatio(value, in: size)
                self.commit(state)
            }
        }
        aspect.showsMenuAsPrimaryAction = true
        aspect.menu = UIMenu(children: [free] + presets)
        return [rotate, mirror, aspect]
    }

    private func resetCrop() {
        var state = history.current
        if state.mirrored { state.mirror() }
        while state.orientation != .up { state.rotate() }
        state.crop = EditorState.full
        state.alignment = EditorAlignment()
        ratio = nil
        canvas.lockedRatio = nil
        commit(state)
    }

    private func paintButtons() -> [UIButton] {
        let draw = button("hy.editor.draw", "Pencil", "pencil.tip", active: canvas.mode == .draw) { page in
            page.canvas.mode = .draw
            page.switchPanel()
        }
        let sticker = button("hy.editor.sticker", "AddSticker", "face.smiling") { _ in }
        sticker.showsMenuAsPrimaryAction = true
        sticker.menu = UIMenu(children: ["❤️", "🔥", "✨", "⭐️", "😎", "👍", "🎉", "💬"].map { emoji in
            UIAction(title: emoji) { [weak self] _ in self?.insertText(emoji, sticker: true) }
        })
        let text = button("hy.editor.text", "AddText", "textformat", active: canvas.mode == .text) { page in
            page.canvas.mode = .text
            page.canvas.selectedText = page.history.current.marks.lastIndex { $0.text != nil }
            page.switchPanel()
            if page.canvas.selectedText == nil { page.beginText(edit: false) }
        }
        return [draw, sticker, text]
    }

    private func updatePaint() {
        if canvas.mode == .text, let i = canvas.selectedText, canvas.state.marks.indices.contains(i) {
            canvas.color = canvas.state.marks[i].color
        }
        paint.update(snapshot, canvas: canvas)
    }

    private func beginText(edit: Bool) {
        guard canvas.mode == .text, !typing else { return }
        editingIndex = edit ? canvas.selectedText : nil
        field.text = editingIndex.flatMap { history.current.marks[$0].text }
        field.textColor = canvas.color
        field.layer.shadowOpacity = 0.8
        field.layer.shadowRadius = 3
        field.layer.shadowOffset = .zero
        field.isHidden = false
        shade.isHidden = false
        field.becomeFirstResponder()
        switchPanel()
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        finishText(save: true)
        return false
    }

    private func finishText(save: Bool) {
        let text = field.text ?? ""
        field.resignFirstResponder()
        field.isHidden = true
        shade.isHidden = true
        if save, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let i = editingIndex {
                var state = history.current
                state.marks[i].text = text
                commit(state)
            } else { insertText(text, sticker: false) }
        }
        editingIndex = nil
        switchPanel()
    }

    private func insertText(_ text: String, sticker: Bool) {
        var state = history.current
        let crop = state.crop
        let size = state.size(for: renderer.size)
        let font = min(crop.width * size.width / CGFloat(max(sticker ? 3 : 5, text.count)),
                       crop.height * size.height * (sticker ? 0.26 : 0.14))
        state.marks.append(EditorMark(points: [CGPoint(x: crop.midX, y: crop.midY)], color: canvas.color,
                                      width: font / min(size.width, size.height), text: text))
        canvas.mode = .text
        canvas.selectedText = state.marks.count - 1
        commit(state)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        canvas.mode == .overview || canvas.mode == .adjust
    }

    @objc private func compare(_ gesture: UILongPressGestureRecognizer) {
        let comparing = gesture.state == .began || gesture.state == .changed
        original.isHidden = !comparing
    }

    private func restore() {
        ratio = nil
        canvas.lockedRatio = nil
        canvas.selectedText = nil
        apply(history.current)
    }

    // 画布手势和连续调色已经更新了预览，松手时只更新历史按钮。
    private func commitPreview(_ state: EditorState) {
        guard state == canvas.state else { commit(state); return }
        history.commit(state)
        if canvas.blurred == nil && state.marks.last?.brush == .blur { renderPreview() }
        updateActions()
    }

    private func commit(_ state: EditorState) {
        history.commit(state)
        apply(state)
    }

    private func apply(_ state: EditorState) {
        let old = canvas.state
        canvas.state = state
        if old.orientation != state.orientation || old.mirrored != state.mirrored ||
           old.values != state.values || old.alignment != state.alignment ||
           (canvas.blurred == nil && state.marks.contains { $0.brush == .blur }) {
            renderPreview()
        }
        refresh()
    }

    private func renderPreview() {
        serial += 1
        let token = serial
        let state = canvas.state
        let needsBlur = canvas.brush == .blur || state.marks.contains { $0.brush == .blur }
        pending?.cancel()
        if canvas.image == nil { spinner.startAnimating() }
        let task = DispatchWorkItem { [weak self, renderer] in
            let result = renderer.render(state, preview: true)
            let blurred = needsBlur ? result.flatMap(EditorRenderer.blurred) : nil
            DispatchQueue.main.async {
                guard let self, self.serial == token, !self.exporting else { return }
                self.spinner.stopAnimating()
                if let result, !needsBlur || blurred != nil {
                    self.canvas.blurred = blurred
                    self.canvas.image = result
                } else { self.showError() }
            }
        }
        pending = task
        queue.async(execute: task)
    }

    @objc private func cancel() {
        exporting = false
        serial += 1
        pending?.cancel()
        (navigationController as? EditorNavigation)?.finish(.cancelled)
    }

    @objc private func done() {
        guard !exporting else { return }
        exporting = true
        pending?.cancel()
        view.isUserInteractionEnabled = false
        spinner.startAnimating()
        let draft = HYImageEditor.Draft(state: history.current)
        queue.async { [weak self, renderer] in
            let result = renderer.render(draft.state, preview: false)
            DispatchQueue.main.async {
                guard let self, self.exporting else { return }
                self.spinner.stopAnimating()
                if let result {
                    (self.navigationController as? EditorNavigation)?.finish(.finished(.init(image: result, draft: draft)))
                } else {
                    self.exporting = false
                    self.view.isUserInteractionEnabled = true
                    self.showError()
                }
            }
        }
    }

    private func showError() {
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(title: snapshot.text("hy.editor.error"), message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: snapshot.text("hy.action.retry"), style: .default) { [weak self] _ in
            self?.renderPreview()
        })
        present(alert, animated: true)
    }
}
