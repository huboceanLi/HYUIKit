#if canImport(TransitionKit)
    import HYUIButton
    import TransitionKit
    import UIKit

    /// 从图文按钮发射纸飞机。播放、暂停和手动拖动都使用相同的归一化进度。
    final class OrbitTransitionGallery: UIViewController {
        private lazy var context = view.hyDesignSource()
        private var allowsMotion: Bool {
            context.snapshot.design.animation.enabled && !UIAccessibility.isReduceMotionEnabled
        }
        private let sky = OrbitCanvas()
        private let timeline = UISlider()
        private let status = UILabel()
        private var animator: DisplayLinkAnimator?
        private lazy var launch = HYButton(
            "发射纸飞机", image: UIImage(systemName: "paperplane.fill"), context: context
        ) {
            [weak self] in self?.toggleFlight()
        }

        override func viewDidLoad() {
            super.viewDidLoad()
            launch.accessibilityIdentifier = "orbit.launch"
            launch.onHighlight = { [weak self] highlighted in
                guard let self, self.allowsMotion else { return }
                let transition = ComponentTransition.spring(duration: 0.32)
                transition.setScale(
                    layer: self.launch.layer, scale: highlighted ? 0.94 : 1,
                    beginWithCurrentState: true)
            }
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                title: nil, style: .plain, target: self, action: #selector(reset))
            timeline.accessibilityIdentifier = "orbit.timeline"
            timeline.addAction(UIAction { [weak self] _ in self?.scrub() }, for: .valueChanged)
            status.numberOfLines = 0
            status.textAlignment = .center
            let scroll = UIScrollView()
            let column = UIStackView(arrangedSubviews: [sky, launch, timeline, status])
            column.axis = .vertical
            column.spacing = 16
            column.translatesAutoresizingMaskIntoConstraints = false
            scroll.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(scroll)
            scroll.addSubview(column)
            let safe = view.safeAreaLayoutGuide
            let width = column.widthAnchor.constraint(
                equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -36)
            width.priority = .defaultHigh
            // 高窗口居中，横屏或大字号下允许内容自然撑高并滚动。
            let preferredHeight = scroll.contentLayoutGuide.heightAnchor.constraint(
                equalTo: scroll.frameLayoutGuide.heightAnchor)
            preferredHeight.priority = UILayoutPriority(200)
            NSLayoutConstraint.activate([
                scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
                scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
                scroll.topAnchor.constraint(equalTo: safe.topAnchor),
                scroll.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
                scroll.contentLayoutGuide.widthAnchor.constraint(
                    equalTo: scroll.frameLayoutGuide.widthAnchor),
                scroll.contentLayoutGuide.heightAnchor.constraint(
                    greaterThanOrEqualTo: scroll.frameLayoutGuide.heightAnchor),
                preferredHeight,
                column.centerYAnchor.constraint(equalTo: scroll.contentLayoutGuide.centerYAnchor),
                column.topAnchor.constraint(
                    greaterThanOrEqualTo: scroll.contentLayoutGuide.topAnchor, constant: 16),
                column.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor),
                column.widthAnchor.constraint(lessThanOrEqualToConstant: 560), width,
                sky.heightAnchor.constraint(equalTo: sky.widthAnchor),
                timeline.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            ])
            // 飞机可以穿过画布下边缘，按钮和滑块仍保留各自的触控区域。
            column.bringSubviewToFront(sky)
            NotificationCenter.default.addObserver(
                self, selector: #selector(reset),
                name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
            context.bind(self) { page, snapshot, changes in
                let design = snapshot.design
                snapshot.apply(to: page.view)
                page.title = snapshot.text("星轨信使")
                page.navigationItem.rightBarButtonItem?.title = snapshot.text("hy.action.reset")
                page.view.backgroundColor = design.color(.canvas)
                page.view.tintColor = design.color(.primary)
                page.timeline.accessibilityLabel = snapshot.text("飞行进度")
                page.status.font = design.font(HYFont.f15.regular, style: .subheadline)
                page.status.adjustsFontForContentSizeCategory = design.fonts.dynamicType
                page.status.textColor = design.color(.textSecondary)
                if changes.contains(.motion), !page.allowsMotion, page.animator != nil {
                    page.stop()
                } else {
                    page.updateControls()
                }
            }
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            if let icon = launch.imageView, timeline.value < 0.18 {
                sky.flightOrigin = icon.convert(
                    CGPoint(x: icon.bounds.midX, y: icon.bounds.midY), to: sky)
            }
        }

        private func toggleFlight() {
            if animator != nil {
                stop()
                return
            }
            if timeline.value == 1 { timeline.value = 0 }
            if !allowsMotion {
                show(1)
                updateControls()
                return
            }
            if timeline.value == 0, let icon = launch.imageView {
                sky.flightOrigin = icon.convert(
                    CGPoint(x: icon.bounds.midX, y: icon.bounds.midY), to: sky)
            }
            let start = CGFloat(timeline.value)
            animator = DisplayLinkAnimator(duration: 3.6 * Double(1 - start), from: start, to: 1) {
                [weak self] progress in
                self?.show(progress)
            } completion: { [weak self] in
                guard let self else { return }
                self.stop()
                ComponentTransition.spring(duration: 0.42).animateScale(
                    view: self.launch, from: 0.86, to: 1)
            }
            updateControls()
        }

        private func show(_ progress: CGFloat) {
            timeline.value = Float(progress)
            sky.progress = progress
        }

        private func scrub() {
            animator?.invalidate()
            animator = nil
            sky.progress = CGFloat(timeline.value)
            updateControls()
        }

        private func stop() {
            animator?.invalidate()
            animator = nil
            updateControls()
        }

        @objc private func reset() {
            show(0)
            stop()
        }

        private var actionKey: String?

        private func updateControls() {
            let action: (String, String, String)
            if animator != nil {
                action = ("暂停", "pause.fill", "拖动时间轴，逐帧查看飞行轨迹和星光。")
            } else if timeline.value == 1 {
                action = ("再次发射", "paperplane.fill", "已送达 · 拖动时间轴可倒放。")
            } else if timeline.value > 0 {
                action = ("继续飞行", "play.fill", "已暂停 · 点按继续或拖动时间轴。")
            } else {
                action = ("发射纸飞机", "paperplane.fill", "轻触发射，也可以拖动时间轴。")
            }
            status.text = context.snapshot.text(action.2)
            // 语言变化时 HYButton 自行刷新，仅在飞行状态改变时替换绑定和图标。
            guard actionKey != action.0 else { return }
            actionKey = action.0
            launch.bind(to: context, title: action.0)
            launch.setContentImage(UIImage(systemName: action.1))
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            stop()
        }
    }

    private final class OrbitCanvas: UIView {
        var flightOrigin = CGPoint.zero { didSet { if flightOrigin != oldValue { render() } } }
        var progress: CGFloat = 0 { didSet { render() } }
        private let sky = CAGradientLayer()
        private let planet = CAGradientLayer()
        private let stars = CAShapeLayer()
        private let orbit = CAShapeLayer()
        private let trail = CAShapeLayer()
        private let flash = CAShapeLayer()
        private let plane = UIImageView(image: UIImage(systemName: "paperplane.fill"))
        private let stamp = UIImageView(image: UIImage(systemName: "checkmark.seal.fill"))
        private let sparks = (0..<32).map { _ in CALayer() }
        private let turquoise = UIColor(red: 0.32, green: 1, blue: 0.91, alpha: 1)
        private var centerPoint = CGPoint.zero
        private var radius: CGFloat = 0
        private var canvasSize = CGSize.zero

        override init(frame: CGRect) {
            super.init(frame: frame)
            sky.colors = [
                UIColor(red: 0.04, green: 0.06, blue: 0.19, alpha: 1).cgColor,
                UIColor(red: 0.27, green: 0.13, blue: 0.48, alpha: 1).cgColor,
            ]
            sky.cornerRadius = 28
            sky.masksToBounds = true
            layer.addSublayer(sky)
            stars.fillColor = UIColor.white.withAlphaComponent(0.55).cgColor
            sky.addSublayer(stars)
            planet.colors = [
                turquoise.cgColor, UIColor.systemIndigo.cgColor, UIColor.black.cgColor,
            ]
            planet.startPoint = CGPoint(x: 0.25, y: 0)
            planet.endPoint = CGPoint(x: 0.8, y: 1)
            planet.shadowColor = UIColor.systemIndigo.cgColor
            planet.shadowRadius = 24
            planet.shadowOpacity = 1
            sky.addSublayer(planet)
            for line in [orbit, trail, flash] {
                line.fillColor = nil
                line.lineCap = .round
                line.strokeColor = turquoise.cgColor
                sky.addSublayer(line)
            }
            orbit.lineDashPattern = [2, 7]
            orbit.opacity = 0.42
            trail.lineWidth = 3
            trail.shadowColor = turquoise.cgColor
            trail.shadowRadius = 7
            trail.shadowOpacity = 1
            trail.shadowOffset = .zero
            for (index, spark) in sparks.enumerated() {
                spark.bounds = CGRect(
                    x: 0, y: 0, width: index.isMultiple(of: 2) ? 10 : 5, height: 3)
                spark.cornerRadius = 1.5
                spark.backgroundColor =
                    [turquoise, .systemYellow, .white, .systemPink][index % 4].cgColor
                sky.addSublayer(spark)
            }
            for symbol in [plane, stamp] {
                symbol.tintColor = .white
                symbol.contentMode = .scaleAspectFit
                symbol.preferredSymbolConfiguration = UIImage.SymbolConfiguration(
                    pointSize: 44, weight: .bold)
                addSubview(symbol)
            }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard canvasSize != bounds.size else { return }
            canvasSize = bounds.size
            radius = min(canvasSize.width, canvasSize.height) * 0.31
            centerPoint = CGPoint(x: bounds.midX, y: bounds.midY + radius * 0.12)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            sky.frame = bounds
            let dots = UIBezierPath()
            for n in 1...92 {
                let x = CGFloat(n * 83 % 97) / 97 * canvasSize.width
                let y = CGFloat(n * n * 17 % 101) / 101 * canvasSize.height
                let side: CGFloat = n.isMultiple(of: 5) ? 2.4 : 1.2
                dots.append(UIBezierPath(ovalIn: CGRect(x: x, y: y, width: side, height: side)))
            }
            stars.path = dots.cgPath
            planet.bounds = CGRect(x: 0, y: 0, width: radius, height: radius)
            planet.position = centerPoint
            planet.cornerRadius = radius / 2
            orbit.path =
                UIBezierPath(
                    arcCenter: centerPoint, radius: radius, startAngle: 0,
                    endAngle: 2 * .pi, clockwise: true
                ).cgPath
            let path = UIBezierPath()
            for n in 0..<3 {
                let start = CGFloat(n) * .pi + .pi / 2
                path.addArc(
                    withCenter: centerPoint, radius: radius, startAngle: start,
                    endAngle: start + .pi, clockwise: true)
            }
            trail.path = path.cgPath
            flash.path =
                UIBezierPath(
                    arcCenter: .zero, radius: radius * 0.7, startAngle: 0,
                    endAngle: 2 * .pi, clockwise: true
                ).cgPath
            flash.position = target
            plane.bounds = CGRect(x: 0, y: 0, width: 32, height: 32)
            stamp.bounds = CGRect(x: 0, y: 0, width: 44, height: 44)
            stamp.center = target
            CATransaction.commit()
            render()
        }

        private var target: CGPoint { CGPoint(x: centerPoint.x, y: centerPoint.y - radius) }

        // 每帧只改变已有图层的几何和透明度，任意进度都能直接重建，无需依赖上一次播放。
        private func render() {
            guard radius > 0 else { return }
            let lift = min(1, progress / 0.18)
            let flight = min(1, max(0, (progress - 0.18) / 0.56))
            let burst = min(1, max(0, (progress - 0.74) / 0.26))
            let angle = .pi / 2 + flight * 3 * .pi
            let end = CGPoint(
                x: centerPoint.x + cos(angle) * radius, y: centerPoint.y + sin(angle) * radius)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let start =
                flightOrigin == .zero ? CGPoint(x: bounds.midX, y: bounds.maxY) : flightOrigin
            plane.center = CGPoint(
                x: start.x + (end.x - start.x) * lift + sin(.pi * lift) * radius * 0.38,
                y: start.y + (end.y - start.y) * lift)
            plane.alpha = progress == 0 ? 0 : 1 - min(1, burst * 6)
            plane.transform = CGAffineTransform(
                rotationAngle: angle + .pi * 0.75 - (1 - lift) * .pi * 1.25)
            trail.strokeEnd = flight
            trail.strokeStart = max(0, trail.strokeEnd - 0.19 + burst * 0.19)
            planet.setAffineTransform(CGAffineTransform(rotationAngle: flight * .pi * 2))
            let expansion = 1 - pow(1 - burst, 3)
            flash.setAffineTransform(CGAffineTransform(scaleX: expansion, y: expansion))
            flash.opacity = Float(1 - burst)
            stamp.alpha = min(1, burst * 5)
            let pop = 1 + 0.35 * sin(.pi * burst * 2) * (1 - burst)
            stamp.transform = CGAffineTransform(scaleX: pop, y: pop)
            for (index, spark) in sparks.enumerated() {
                let direction = CGFloat(index) * 2 * .pi / CGFloat(sparks.count)
                let distance = expansion * radius * (index.isMultiple(of: 2) ? 0.55 : 0.85)
                spark.position = CGPoint(
                    x: target.x + cos(direction) * distance,
                    y: target.y + sin(direction) * distance + radius * burst * burst * 0.25)
                spark.setAffineTransform(CGAffineTransform(rotationAngle: direction))
                spark.opacity = Float(sin(.pi * burst))
            }
            CATransaction.commit()
        }
    }
#endif
