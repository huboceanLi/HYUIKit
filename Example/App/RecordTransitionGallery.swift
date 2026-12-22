#if canImport(TransitionKit) && canImport(HYUIListView)
    import HYUIButton
    import HYUIListView
    import TransitionKit
    import UIKit

    /// 行只显示静态缩略图。封面、唱片和播放进度全部由页面持有，滚动复用不会交换动画状态。
    final class RecordTransitionGallery: UIViewController {
        private struct Track: Identifiable, Equatable {
            let id: Int
            let album: Int
        }

        private let titles = ["日落前的海岸", "午夜蓝调", "山间来信", "柑橘汽水", "月光漫游", "薄荷色的风"]
        private let colors: [UIColor] = [
            .systemOrange, .systemBlue, .systemGreen, .systemPink, .systemPurple, .systemTeal,
        ]
        private lazy var covers = colors.enumerated().map {
            RecordArtwork.cover(color: $0.element, index: $0.offset)
        }
        private lazy var thumbnails = covers.map {
            $0.preparingThumbnail(of: CGSize(width: 56, height: 56)) ?? $0
        }
        private lazy var list = HYListView<Track, UIButton>(
            height: { _, _ in max(88, 2 * UIFont.preferredFont(forTextStyle: .body).lineHeight + 30)
            },
            makeView: { [weak self] in
                let row = UIButton(type: .system)
                row.contentHorizontalAlignment = .leading
                row.addAction(
                    UIAction { [weak self, weak row] _ in
                        guard let row else { return }
                        self?.open(row)
                    }, for: .primaryActionTriggered)
                return row
            },
            configure: { [weak self] row, track in
                guard let self else { return }
                row.tag = track.id
                var style = UIButton.Configuration.plain()
                style.title = self.titles[track.album]
                style.subtitle = String(
                    format: "SIDE %02d   /   VOL. %02d", track.album + 1,
                    track.id / self.colors.count + 1)
                style.image = self.thumbnails[track.album].withRenderingMode(.alwaysOriginal)
                style.imagePadding = 18
                style.baseForegroundColor = .label
                style.titleLineBreakMode = .byTruncatingTail
                row.configuration = style
                let isSource = self.selected == track.id
                if isSource { self.source = row }
                row.imageView?.alpha = isSource ? 0 : 1
                row.imageView?.clipsToBounds = true
                row.imageView?.layer.cornerRadius = 9
                row.accessibilityIdentifier = "records.row.\(track.id)"
                row.accessibilityHint = "展开唱片"
            })

        private let context: HYDesignContext
        private let backdrop = UIControl()
        private let glow = CAGradientLayer()
        private let disc = UIImageView(image: RecordArtwork.disc())
        private let sleeve = UIImageView()
        private let name = UILabel()
        private let waveform = UIStackView()
        private let controls = UIStackView()
        private lazy var play = HYButton(
            "暂停", image: UIImage(systemName: "pause.fill"), context: context
        ) {
            [weak self] in self?.togglePlaying()
        }
        private weak var source: UIButton?
        private var selected: Int?
        private var closing = false
        private var playing = false
        private var link: SharedDisplayLinkDriver.Link?
        private var angle: CGFloat = 0
        private var lastArea = CGRect.zero

        init(context: HYDesignContext) {
            self.context = context
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func viewDidLoad() {
            super.viewDidLoad()
            title = "黑胶唱片架"
            view.backgroundColor = .systemBackground
            let close = HYButton(
                "收起", image: UIImage(systemName: "chevron.down"), role: .secondary, context: context
            ) {
                [weak self] in self?.closePlayer()
            }
            close.accessibilityIdentifier = "records.close"
            play.accessibilityIdentifier = "records.play"
            controls.spacing = 12
            controls.distribution = .fillEqually
            controls.addArrangedSubview(play)
            controls.addArrangedSubview(close)
            name.font = .preferredFont(forTextStyle: .title2)
            name.adjustsFontForContentSizeCategory = true
            name.textAlignment = .center
            name.adjustsFontSizeToFitWidth = true
            name.textColor = .white
            waveform.spacing = 4
            waveform.distribution = .fillEqually
            for _ in 0..<23 {
                let bar = UIView()
                bar.layer.cornerRadius = 2
                bar.backgroundColor = .white
                waveform.addArrangedSubview(bar)
            }
            sleeve.clipsToBounds = true
            sleeve.accessibilityIdentifier = "records.sleeve"
            glow.type = .radial
            glow.startPoint = CGPoint(x: 0.45, y: 0.38)
            glow.endPoint = CGPoint(x: 1.15, y: 1.02)
            backdrop.layer.addSublayer(glow)
            backdrop.addAction(
                UIAction { [weak self] _ in self?.closePlayer() }, for: .touchUpInside)
            backdrop.isAccessibilityElement = false
            view.addSubview(list)
            for item in [backdrop, disc, sleeve, name, waveform, controls] as [UIView] {
                view.addSubview(item)
                item.isHidden = true
            }
            NotificationCenter.default.addObserver(
                self, selector: #selector(updatePlayback),
                name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
            list.apply((0..<60).map { Track(id: $0, album: $0 % colors.count) })
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            let area = view.safeAreaLayoutGuide.layoutFrame
            guard area != lastArea else { return }
            lastArea = area
            let width = min(660, area.width)
            list.frame = CGRect(
                x: area.midX - width / 2, y: area.minY, width: width, height: area.height)
            backdrop.frame = view.bounds
            glow.frame = backdrop.bounds
            if selected != nil {
                if closing { finishClosing() } else { layoutPlayer(using: .immediate) }
            }
        }

        private func open(_ row: UIButton) {
            guard selected == nil, let image = row.imageView else { return }
            let album = row.tag % colors.count
            selected = row.tag
            source = row
            list.isUserInteractionEnabled = false
            list.accessibilityElementsHidden = true
            backdrop.backgroundColor = UIColor(white: 0.045, alpha: 1)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            glow.colors = [colors[album].withAlphaComponent(0.56).cgColor, UIColor.clear.cgColor]
            CATransaction.commit()
            name.text = titles[album]
            sleeve.image = covers[album]
            let start = image.convert(image.bounds, to: view)
            image.alpha = 0
            sleeve.frame = start
            sleeve.layer.cornerRadius = 9
            disc.transform = .identity
            disc.frame = start
            angle = 0
            for item in [backdrop, disc, sleeve, name, waveform, controls] as [UIView] {
                item.isHidden = false
                item.alpha = item === sleeve ? 1 : 0
            }
            let motion = !UIAccessibility.isReduceMotionEnabled
            let transition: ComponentTransition = motion ? .spring(duration: 0.62) : .immediate
            layoutPlayer(using: transition)
            transition.setAlpha(view: backdrop, alpha: 1)
            transition.setAlpha(view: disc, alpha: 1, delay: 0.12)
            for (index, item) in [name, waveform, controls].enumerated() {
                let delay = 0.14 + Double(index) * 0.055
                transition.setAlpha(view: item, alpha: 1, delay: delay)
                transition.animatePosition(
                    view: item, from: CGPoint(x: 0, y: 36), to: .zero, delay: delay, additive: true)
            }
            playing = motion
            updatePlayback()
            UIAccessibility.post(notification: .screenChanged, argument: name)
        }

        private func layoutPlayer(using transition: ComponentTransition) {
            let area = lastArea.insetBy(dx: 16, dy: 8)
            let width = min(540, max(0, area.width))
            let controlHeight = max(
                52, controls.sizeThatFits(CGSize(width: width, height: 0)).height)
            let textHeight = max(32, name.font.lineHeight)
            let footer = controlHeight + textHeight + 88
            let side = max(24, min(width * 0.68, area.height - footer))
            let top = area.midY - (side + footer) / 2
            let cover = CGRect(x: area.midX - side * 0.71, y: top, width: side, height: side)
            transition.setFrame(view: sleeve, frame: cover)
            transition.setCornerRadius(layer: sleeve.layer, cornerRadius: side * 0.075)
            // 唱片有旋转变换，始终独立设置 bounds 和中心，避免按旋转后的外接矩形布局。
            let size = side * 0.94
            transition.setBounds(view: disc, bounds: CGRect(x: 0, y: 0, width: size, height: size))
            transition.setPosition(
                view: disc, position: CGPoint(x: area.midX + side * 0.24, y: cover.midY), delay: 0.1
            )
            name.frame = CGRect(
                x: area.midX - width / 2, y: cover.maxY + 22, width: width, height: textHeight)
            waveform.frame = CGRect(
                x: area.midX - 90, y: name.frame.maxY + 14, width: 180, height: 28)
            controls.frame = CGRect(
                x: name.frame.minX, y: waveform.frame.maxY + 24, width: width, height: controlHeight
            )
        }

        private func togglePlaying() {
            playing.toggle()
            updatePlayback()
            if !UIAccessibility.isReduceMotionEnabled {
                ComponentTransition.spring(duration: 0.35).animateScale(
                    view: play, from: 0.88, to: 1)
            }
        }

        @objc private func updatePlayback() {
            link?.invalidate()
            link = nil
            guard selected != nil, !closing else { return }
            let reduced = UIAccessibility.isReduceMotionEnabled
            play.isEnabled = !reduced
            if reduced { playing = false }
            play.bind(to: context, title: playing ? "暂停" : "播放")
            play.setContentImage(UIImage(systemName: playing ? "pause.fill" : "play.fill"))
            renderDisc()
            guard playing else { return }
            link = SharedDisplayLinkDriver.shared.add(framesPerSecond: .fps(60)) { [weak self] dt in
                guard let self else { return }
                self.angle = (self.angle + dt * 1.5).truncatingRemainder(dividingBy: 2 * .pi)
                self.renderDisc()
            }
        }

        private func renderDisc() {
            disc.transform = CGAffineTransform(rotationAngle: angle)
            for (index, bar) in waveform.arrangedSubviews.enumerated() {
                let wave = abs(
                    sin(CGFloat(index) * 0.73 + angle * 6) * cos(CGFloat(index) + angle * 3))
                bar.transform = CGAffineTransform(scaleX: 1, y: playing ? 0.18 + 0.82 * wave : 0.16)
            }
        }

        private func closePlayer() {
            guard let selected, !closing else { return }
            closing = true
            updatePlayback()
            guard !UIAccessibility.isReduceMotionEnabled, let source, source.tag == selected,
                let image = source.imageView, image.window != nil
            else {
                finishClosing()
                return
            }
            let target = image.convert(image.bounds, to: view)
            let fade = ComponentTransition.easeInOut(duration: 0.22)
            for item in [name, waveform, controls, disc] as [UIView] {
                fade.setAlpha(view: item, alpha: 0)
            }
            fade.setPosition(view: disc, position: sleeve.center)
            let exit = ComponentTransition.easeInOut(duration: 0.42)
            exit.setAlpha(view: backdrop, alpha: 0)
            exit.setCornerRadius(layer: sleeve.layer, cornerRadius: 9)
            exit.setFrame(view: sleeve, frame: target) { [weak self] _ in
                guard let self, self.closing else { return }
                self.finishClosing()
            }
        }

        private func finishClosing() {
            closing = false
            if source?.tag == selected { source?.imageView?.alpha = 1 }
            selected = nil
            link?.invalidate()
            link = nil
            for item in [backdrop, disc, sleeve, name, waveform, controls] as [UIView] {
                item.layer.removeAllAnimations()
                item.isHidden = true
            }
            list.isUserInteractionEnabled = true
            list.accessibilityElementsHidden = false
            UIAccessibility.post(notification: .screenChanged, argument: source)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            if selected != nil { finishClosing() }
        }
    }

    /// 只生成六种封面和一张唱片图。动画期间复用位图，不逐帧重绘纹理。
    private enum RecordArtwork {
        static func cover(color: UIColor, index: Int) -> UIImage {
            let size = CGSize(width: 240, height: 240)
            return UIGraphicsImageRenderer(size: size).image { renderer in
                let canvas = renderer.cgContext
                canvas.setFillColor(color.cgColor)
                canvas.fill(CGRect(origin: .zero, size: size))
                canvas.setFillColor(UIColor.white.withAlphaComponent(0.85).cgColor)
                canvas.fillEllipse(in: CGRect(x: 35 + index * 16, y: 35, width: 88, height: 88))
                for ridge in 0..<5 {
                    let base = CGFloat(95 + ridge * 26)
                    canvas.setFillColor(UIColor.black.withAlphaComponent(0.22).cgColor)
                    canvas.move(to: CGPoint(x: 0, y: base))
                    canvas.addCurve(
                        to: CGPoint(x: 240, y: base - 16),
                        control1: CGPoint(x: 85, y: base - CGFloat(85 - index * 13)),
                        control2: CGPoint(x: 145, y: base + CGFloat(80 - ridge * 17)))
                    canvas.addLine(to: CGPoint(x: 240, y: 240))
                    canvas.addLine(to: CGPoint(x: 0, y: 240))
                    canvas.fillPath()
                }
                let text = String(format: "WAVE   /   %02d", index + 1)
                text.draw(
                    at: CGPoint(x: 16, y: 204),
                    withAttributes: [
                        .font: UIFont.monospacedSystemFont(ofSize: 15, weight: .bold),
                        .foregroundColor: UIColor.white,
                    ])
            }
        }

        static func disc() -> UIImage {
            UIGraphicsImageRenderer(size: CGSize(width: 240, height: 240)).image { renderer in
                let canvas = renderer.cgContext
                let rect = CGRect(x: 0, y: 0, width: 240, height: 240)
                canvas.setFillColor(UIColor(white: 0.07, alpha: 1).cgColor)
                canvas.fillEllipse(in: rect)
                canvas.setStrokeColor(UIColor(white: 0.19, alpha: 1).cgColor)
                for inset in stride(from: 3, through: 82, by: 4) {
                    canvas.strokeEllipse(in: rect.insetBy(dx: CGFloat(inset), dy: CGFloat(inset)))
                }
                // 两道相向的反光随黑胶旋转，中心贴纸稍后覆盖扇形的尖端。
                let center = CGPoint(x: rect.midX, y: rect.midY)
                canvas.setFillColor(UIColor.white.withAlphaComponent(0.065).cgColor)
                for angle: CGFloat in [0, .pi] {
                    for width: CGFloat in [0.08, 0.17, 0.3] {
                        canvas.move(to: center)
                        canvas.addArc(
                            center: center, radius: 118, startAngle: angle - width,
                            endAngle: angle + width, clockwise: false)
                        canvas.fillPath()
                    }
                }
                canvas.setFillColor(UIColor.systemYellow.cgColor)
                canvas.fillEllipse(in: rect.insetBy(dx: 83, dy: 83))
                canvas.setFillColor(UIColor.black.cgColor)
                canvas.fillEllipse(in: rect.insetBy(dx: 113, dy: 113))
                canvas.fillEllipse(in: CGRect(x: 116, y: 92, width: 8, height: 8))
            }
        }
    }
#endif
