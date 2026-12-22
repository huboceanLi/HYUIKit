#if canImport(TransitionKit)
    import HYUIDesign
    import TransitionKit
    import UIKit

    /// 界面只负责选择场景和提交目标，动画行为由移植的原实现执行。
    final class TransitionGallery: UIViewController {
        private enum Scene: Int, CaseIterable {
            case retarget, nested, axes, interactive, node, lifecycle, runtime
            var title: String {
                ["连续改目标", "父子叠加", "分轴动画", "手动进度", "节点动画", "组件生命周期", "原生动画拦截"][rawValue]
            }
            var detail: String {
                [
                    "连续点击或快速往返，在动画途中提交新 frame。ComponentTransition 从 presentation layer 接续。",
                    "容器 frame 与子视图位置、缩放同步变化；再叠加 additive 位移。",
                    "CombinedTransition：水平方向 easeInOut，垂直方向 spring，独立时序共同落点。",
                    "ControlledTransition 的 NativeAnimator：拖动滑块控制位置、透明度和圆角；点完成清理暂停动画。",
                    "使用同一转场调整 ASDisplayNode 的位置、透明度与缩放。",
                    "真实 ComponentHostView + CombinedComponent，稳定 ID 重排，ChildComponentTransitions 控制进入和退出。",
                    "在 UIView 动画闭包中改变位置和圆角，切换回弹和自定曲线对比效果。",
                ][rawValue]
            }
        }

        private let scroll = UIScrollView()
        private let stack = UIStackView()
        private lazy var context = view.hyDesignSource()
        private static let scenes = ["接续", "父子", "分轴", "进度", "节点", "组件", "原生"]
        private static let curves = ["弹簧", "缓动", "回弹", "线性", "自定"]
        private let scenePicker = UISegmentedControl(items: TransitionGallery.scenes)
        private let curvePicker = UISegmentedControl(items: TransitionGallery.curves)
        private enum Phase { case ready, running, completed(Bool), scrubbing, finished }
        private var phase = Phase.ready { didSet { updateStatus() } }
        private var allowsMotion: Bool {
            context.snapshot.design.animation.enabled && !UIAccessibility.isReduceMotionEnabled
        }
        private let buttons = UIStackView()
        private let canvas = UIView()
        private let card = UIView()
        private let child = UIView()
        private let node = ASDisplayNode()
        private let host = ComponentHostView<Empty>()
        private let detail = UILabel()
        private let status = UILabel()
        private let progress = UISlider()
        private let runButton = UIButton(type: .system)
        private let repeatButton = UIButton(type: .system)
        private let resetButton = UIButton(type: .system)
        private let finishButton = UIButton(type: .system)
        private var scene: Scene = .retarget
        private var expanded = false
        private var repeatTimer: Timer?
        private var controlled: ControlledTransition?
        private var previousCanvasSize: CGSize = .zero
        private var generation = 0

        override func viewDidLoad() {
            super.viewDidLoad()
            title = "TransitionKit"
            scenePicker.accessibilityIdentifier = "scenePicker"
            curvePicker.accessibilityIdentifier = "curvePicker"
            runButton.accessibilityIdentifier = "runTarget"
            repeatButton.accessibilityIdentifier = "repeatTargets"
            resetButton.accessibilityIdentifier = "resetScene"
            finishButton.accessibilityIdentifier = "finishProgress"
            progress.accessibilityIdentifier = "transitionProgress"
            status.accessibilityIdentifier = "transitionStatus"
            card.accessibilityIdentifier = "animatedCard"
            child.accessibilityIdentifier = "animatedChild"
            scroll.translatesAutoresizingMaskIntoConstraints = false
            stack.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(scroll)
            scroll.addSubview(stack)
            stack.axis = .vertical
            stack.spacing = 18
            NSLayoutConstraint.activate([
                scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
                scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                stack.topAnchor.constraint(
                    equalTo: scroll.contentLayoutGuide.topAnchor, constant: 20),
                stack.leadingAnchor.constraint(
                    equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 20),
                stack.trailingAnchor.constraint(
                    equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -20),
                stack.bottomAnchor.constraint(
                    equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -28),
                stack.widthAnchor.constraint(
                    equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -40),
            ])
            stack.addArrangedSubview(context.label("独立使用 · 选择场景和曲线后切换目标",
                                                 HYFont.f15.regular, color: .textSecondary))
            for picker in [scenePicker, curvePicker] {
                let strip = UIScrollView()
                strip.showsHorizontalScrollIndicator = false
                picker.translatesAutoresizingMaskIntoConstraints = false
                strip.addSubview(picker)
                stack.addArrangedSubview(strip)
                NSLayoutConstraint.activate([
                    strip.heightAnchor.constraint(equalToConstant: 44),
                    picker.leadingAnchor.constraint(equalTo: strip.contentLayoutGuide.leadingAnchor),
                    picker.trailingAnchor.constraint(equalTo: strip.contentLayoutGuide.trailingAnchor),
                    strip.contentLayoutGuide.heightAnchor.constraint(equalTo: strip.frameLayoutGuide.heightAnchor),
                    picker.centerYAnchor.constraint(equalTo: strip.frameLayoutGuide.centerYAnchor),
                    picker.widthAnchor.constraint(greaterThanOrEqualTo: strip.frameLayoutGuide.widthAnchor),
                ])
            }
            scenePicker.selectedSegmentIndex = 0
            curvePicker.selectedSegmentIndex = 0
            scenePicker.addTarget(self, action: #selector(sceneChanged), for: .valueChanged)
            curvePicker.addTarget(self, action: #selector(curveChanged), for: .valueChanged)
            canvas.layer.cornerRadius = 24
            canvas.clipsToBounds = false
            canvas.heightAnchor.constraint(equalToConstant: 300).isActive = true
            canvas.accessibilityIdentifier = "animationCanvas"
            stack.addArrangedSubview(canvas)
            card.layer.cornerRadius = 18
            child.backgroundColor = .systemYellow
            child.layer.cornerRadius = 10
            canvas.addSubview(card)
            card.addSubview(child)
            node.backgroundColor = .systemTeal
            node.cornerRadius = 18
            canvas.addSubview(node.view)
            canvas.addSubview(host)
            detail.numberOfLines = 0
            stack.addArrangedSubview(detail)
            buttons.addArrangedSubview(runButton)
            buttons.addArrangedSubview(repeatButton)
            buttons.addArrangedSubview(resetButton)
            buttons.distribution = .fillEqually
            buttons.spacing = 12
            stack.addArrangedSubview(buttons)
            for button in [runButton, repeatButton, resetButton, finishButton] {
                button.titleLabel?.numberOfLines = 0
                button.titleLabel?.textAlignment = .center
                button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
                button.layer.cornerRadius = 12
            }
            runButton.addTarget(self, action: #selector(run), for: .primaryActionTriggered)
            repeatButton.addTarget(
                self, action: #selector(toggleRepeat), for: .primaryActionTriggered)
            resetButton.addTarget(self, action: #selector(reset), for: .primaryActionTriggered)
            finishButton.addTarget(self, action: #selector(finish), for: .primaryActionTriggered)
            progress.addTarget(self, action: #selector(progressChanged), for: .valueChanged)
            stack.addArrangedSubview(progress)
            stack.addArrangedSubview(finishButton)
            status.numberOfLines = 0
            stack.addArrangedSubview(status)
            stack.addArrangedSubview(context.label("点「快速往返」可在前一次动画结束前连续切换目标。",
                                                 HYFont.f13.regular, color: .textSecondary))
            context.bind(self) { page, snapshot, _ in page.apply(snapshot) }
        }

        // 只刷新当前场景的展示，不重新创建动画或修改滑块进度。
        private func apply(_ snapshot: HYDesignSnapshot) {
            let design = snapshot.design
            snapshot.apply(to: view)
            view.backgroundColor = design.color(.canvas)
            view.tintColor = design.color(.primary)
            canvas.backgroundColor = design.color(.background)
            card.backgroundColor = design.color(.primary)
            scenePicker.applyGalleryStyle(snapshot, titles: Self.scenes)
            curvePicker.applyGalleryStyle(snapshot, titles: Self.curves)
            detail.font = design.font(HYFont.f17.regular)
            detail.textColor = design.color(.textPrimary)
            status.font = design.font(HYFont.f13.regular, style: .footnote)
            status.textColor = design.color(.textSecondary)
            for label in [detail, status] {
                label.adjustsFontForContentSizeCategory = design.fonts.dynamicType
            }
            for button in [runButton, repeatButton, resetButton, finishButton] {
                button.titleLabel?.font = design.font(HYFont.f17.semibold, style: .headline)
                button.titleLabel?.adjustsFontForContentSizeCategory = design.fonts.dynamicType
                button.backgroundColor = design.color(.background)
            }
            progress.accessibilityLabel = snapshot.text("动画进度")
            runButton.setTitle(snapshot.text("切换目标"), for: .normal)
            resetButton.setTitle(snapshot.text("hy.action.reset"), for: .normal)
            finishButton.setTitle(snapshot.text("完成进度动画"), for: .normal)
            if !allowsMotion { stopRepeat() }
            updateRepeatTitle()
            updateDescription()
            updateStatus()
            view.setNeedsLayout()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            let widest = buttons.arrangedSubviews.map { $0.intrinsicContentSize.width }.max() ?? 0
            let useColumn =
                canvas.bounds.width < max(320, (widest + 16) * 3 + buttons.spacing * 2)
                || traitCollection.preferredContentSizeCategory.isAccessibilityCategory
            let axis: NSLayoutConstraint.Axis = useColumn ? .vertical : .horizontal
            if buttons.axis != axis { buttons.axis = axis }
            if canvas.bounds.size != previousCanvasSize {
                previousCanvasSize = canvas.bounds.size
                reset()
            }
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            stopRepeat()
            generation += 1
            controlled?.animator.finishAnimation()
            controlled = nil
        }

        deinit { repeatTimer?.invalidate() }

        private var transition: ComponentTransition {
            guard allowsMotion else { return .immediate }
            switch curvePicker.selectedSegmentIndex {
            case 1: return .easeInOut(duration: 1)
            case 2:
                return ComponentTransition(
                    animation: .curve(duration: 1, curve: .bounce(stiffness: 220, damping: 18)))
            case 3: return ComponentTransition(animation: .curve(duration: 1, curve: .linear))
            case 4:
                return ComponentTransition(
                    animation: .curve(duration: 1, curve: .custom(0.2, 0.9, 0.3, 1)))
            default: return .spring(duration: 1)
            }
        }

        private var contained: ContainedViewLayoutTransition {
            guard allowsMotion else { return .immediate }
            switch curvePicker.selectedSegmentIndex {
            case 1: return .animated(duration: 1, curve: .easeInOut)
            case 2:
                return .animated(
                    duration: 1,
                    curve: .customSpring(mass: 1, stiffness: 220, damping: 18, initialVelocity: 0))
            case 3: return .animated(duration: 1, curve: .linear)
            case 4: return .animated(duration: 1, curve: .custom(0.2, 0.9, 0.3, 1))
            default: return .animated(duration: 1, curve: .spring)
            }
        }

        /// 为欠阻尼弹簧的原始过冲保留画布空间，避免演示图形越过屏幕边缘。
        private func frame(atEnd: Bool) -> CGRect {
            let start =
                curvePicker.selectedSegmentIndex == 2
                ? CGPoint(x: 60, y: 50) : CGPoint(x: 24, y: 28)
            return CGRect(
                x: atEnd ? max(24, canvas.bounds.width - 190) : start.x,
                y: atEnd ? 140 : start.y, width: atEnd ? 122 : 96, height: atEnd ? 104 : 82)
        }

        private func updateDescription() {
            let snapshot = context.snapshot
            detail.text = snapshot.text(scene.title) + "\n" + snapshot.text(scene.detail)
            let interactive = scene == .interactive
            progress.isHidden = !interactive
            finishButton.isHidden = !interactive
            curvePicker.isEnabled = scene != .axes && scene != .interactive
            repeatButton.isEnabled = !interactive && allowsMotion
        }

        private func updateStatus() {
            let snapshot = context.snapshot
            let target = expanded ? "B" : "A"
            switch phase {
            case .ready:
                status.text = snapshot.text("已重置 · 可重复点击切换目标")
            case .running:
                status.text = snapshot.formatted("gallery.transition.target", defaultValue: "目标 \(target) · 可在运动中再次切换")
            case .completed(let finished):
                let result = snapshot.text(finished ? "已完成" : "已中断")
                status.text = snapshot.formatted("gallery.transition.result", defaultValue: "\(result) · 目标 \(target)")
            case .scrubbing:
                let percent = progress.value.formatted(.percent.precision(.fractionLength(0))
                    .locale(Locale(identifier: snapshot.localization.resolvedLanguage)))
                status.text = snapshot.formatted("gallery.transition.progress", defaultValue: "手动进度 \(percent)")
            case .finished:
                status.text = snapshot.text("已完成并清理暂停动画 · 重置可重新拖动")
            }
        }

        @objc private func sceneChanged() {
            scene = Scene(rawValue: scenePicker.selectedSegmentIndex) ?? .retarget
            updateDescription()
            reset()
        }

        @objc private func curveChanged() { reset() }

        @objc private func reset() {
            stopRepeat()
            generation += 1
            controlled?.animator.finishAnimation()
            controlled = nil
            expanded = false
            progress.value = 0
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for layer in [card.layer, child.layer, node.layer] { layer.removeAllAnimations() }
            card.transform = .identity
            child.transform = .identity
            card.frame = frame(atEnd: false)
            card.alpha = 1
            card.layer.cornerRadius = 18
            child.frame = CGRect(x: 14, y: 18, width: 30, height: 30)
            node.transform = CATransform3DIdentity
            node.frame = frame(atEnd: false)
            node.alpha = 1
            host.frame = canvas.bounds.insetBy(dx: 24, dy: 40)
            CATransaction.commit()
            card.isHidden = scene == .node || scene == .lifecycle
            child.isHidden = scene != .nested
            node.isHidden = scene != .node
            host.isHidden = scene != .lifecycle
            if scene == .lifecycle { updateComponent(transition: .immediate) }
            if scene == .interactive { prepareControlled() }
            phase = .ready
        }

        private func updateComponent(transition: ComponentTransition) {
            _ = host.update(
                transition: transition,
                component: AnyComponent(LifecycleComponent(expanded: expanded)),
                environment: {}, containerSize: host.bounds.size)
        }

        @objc private func run() {
            if scene == .interactive {
                if controlled == nil { reset() }
                let value: Float = progress.value < 0.5 ? 1 : 0
                progress.setValue(value, animated: false)
                progressChanged()
                return
            }
            expanded.toggle()
            generation += 1
            let current = generation
            let completion: (Bool) -> Void = { [weak self] finished in
                guard let self, self.generation == current else { return }
                self.phase = .completed(finished)
            }
            phase = .running
            switch scene {
            case .retarget:
                transition.setFrame(
                    view: card, frame: frame(atEnd: expanded), completion: completion)
            case .nested:
                transition.setFrame(
                    view: card, frame: frame(atEnd: expanded), completion: completion)
                transition.setPosition(
                    view: child, position: expanded ? CGPoint(x: 88, y: 72) : CGPoint(x: 29, y: 33))
                transition.setScale(view: child, scale: expanded ? 1.6 : 1)
                transition.animatePosition(
                    view: child, from: CGPoint(x: 0, y: -12), to: .zero, additive: true)
            case .axes:
                CombinedTransition(
                    horizontal: allowsMotion ? .animated(duration: 0.6, curve: .easeInOut) : .immediate,
                    vertical: allowsMotion ? .animated(duration: 1.2, curve: .spring) : .immediate
                )
                .updateFrame(
                    layer: card.layer, frame: frame(atEnd: expanded), completion: completion)
            case .node:
                contained.updateFrame(
                    node: node, frame: frame(atEnd: expanded), beginWithCurrentState: true,
                    completion: completion)
                contained.updateAlpha(
                    node: node, alpha: expanded ? 0.5 : 1, beginWithCurrentState: true)
                contained.updateTransformScale(
                    node: node, scale: expanded ? 0.85 : 1, beginWithCurrentState: true)
            case .lifecycle:
                updateComponent(transition: transition)
            case .runtime:
                let destination = frame(atEnd: expanded)
                transition.animateView(
                    {
                        self.card.frame = destination
                        self.card.layer.cornerRadius = self.expanded ? 42 : 18
                    }, completion: completion)
            case .interactive: break
            }
        }

        private func prepareControlled() {
            let animation = ControlledTransition(duration: 1, curve: .linear, interactive: true)
            let animator = animation.animator
            animator.updateFrame(layer: card.layer, frame: frame(atEnd: true), completion: nil)
            animator.updateAlpha(layer: card.layer, alpha: 0.3, completion: nil)
            animator.updateCornerRadius(layer: card.layer, cornerRadius: 44, completion: nil)
            animator.startAnimation()
            animator.setAnimationProgress(0)
            controlled = animation
        }

        @objc private func progressChanged() {
            let requested = progress.value
            if controlled == nil {
                reset()
                progress.value = requested
            }
            controlled?.animator.setAnimationProgress(CGFloat(progress.value))
            phase = .scrubbing
        }

        @objc private func finish() {
            controlled?.animator.finishAnimation()
            controlled = nil
            progress.value = 1
            phase = .finished
        }

        @objc private func toggleRepeat() {
            if repeatTimer != nil {
                stopRepeat()
                return
            }
            repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.22, repeats: true) {
                [weak self] _ in self?.run()
            }
            updateRepeatTitle()
            run()
        }

        private func stopRepeat() {
            repeatTimer?.invalidate()
            repeatTimer = nil
            updateRepeatTitle()
        }

        private func updateRepeatTitle() {
            let key = repeatTimer == nil ? "快速往返" : "停止往返"
            repeatButton.setTitle(context.snapshot.text(key), for: .normal)
        }
    }

    /// 用真实的组件宿主验证子视图的插入、重排及退出生命周期。
    private final class LifecycleComponent: CombinedComponent {
        typealias EnvironmentType = Empty
        let expanded: Bool

        init(expanded: Bool) {
            self.expanded = expanded
        }

        static func == (lhs: LifecycleComponent, rhs: LifecycleComponent) -> Bool {
            lhs.expanded == rhs.expanded
        }

        static var body: Body {
            let children = makeChildMap(environment: Empty.self, keyedBy: Int.self)
            return { context in
                let ids = context.component.expanded ? [2, 0, 3, 1] : [0, 1]
                for (index, id) in ids.enumerated() {
                    let child = children[id].update(
                        component: AnyComponent(
                            TransitionKit.Rectangle(
                                color: [
                                    UIColor.systemBlue, .systemTeal, .systemOrange, .systemPink,
                                ][id],
                                width: 52, height: 52
                            )),
                        availableSize: context.availableSize,
                        transition: context.transition
                    )
                    context.add(
                        child
                            .position(
                                CGPoint(
                                    x: 42 + CGFloat(index % 2) * 86, y: 45 + CGFloat(index / 2) * 86
                                )
                            )
                            .appear(.default(scale: true, alpha: true))
                            .disappear(.default(scale: true, alpha: true))
                    )
                }
                return context.availableSize
            }
        }
    }
#endif
