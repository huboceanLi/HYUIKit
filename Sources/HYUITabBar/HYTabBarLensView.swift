import UIKit

/// 两层图标共用同一条镜片轮廓。普通层挖去镜片内部，选中层只显示镜片内部。
/// 点击区域和角标位于这两层上方，拖动不会改变业务命中范围。
@MainActor
final class HYTabBarLensView: UIView {
    let normal = UIView()
    let highlighted = UIView()
    let selection = UIView()
    private let material = UIVisualEffectView(effect: nil)
    private let normalMask = CAShapeLayer()
    private let selectedMask = CAShapeLayer()
    private var motion = HYTabBarLensMotion()
    private var link: CADisplayLink?
    private var solid = false
    private var glass = false
    private var restingColor = UIColor.clear
    private var raised = false
    #if HY_TABBAR_PRIVATE_LENS && !targetEnvironment(macCatalyst)
    private var native: HYTabBarNativeLens?
    #endif

    /// DisplayLink 持有代理，代理只弱引用镜片。离开窗口时也会主动停止。
    private final class Driver: NSObject {
        weak var owner: HYTabBarLensView?
        @MainActor @objc func tick(_ sender: CADisplayLink) {
            guard let owner else { sender.invalidate(); return }
            owner.step()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        addSubview(selection)
        selection.addSubview(material)
        addSubview(normal)
        addSubview(highlighted)
        normalMask.fillRule = .evenOdd
        normal.layer.mask = normalMask
        highlighted.layer.mask = selectedMask
        selection.isHidden = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func configure(glass: Bool, solid: Bool, dark: Bool, background: UIView) {
        restingColor = UIColor(white: 0, alpha: dark ? 0.35 : 0.075)
        self.solid = solid
        self.glass = glass
        #if HY_TABBAR_PRIVATE_LENS && !targetEnvironment(macCatalyst)
        if glass && native == nil {
            native = HYTabBarNativeLens(in: self, background: background)
            native?.view.isHidden = motion.target.isEmpty
            bringSubviewToFront(normal)
            bringSubviewToFront(highlighted)
        } else if !glass {
            native?.remove()
            native = nil
        }
        #endif
        updateMaterial()
        setNeedsLayout()
    }

    private func updateMaterial() {
        var needsEffect = raised && !solid
        #if HY_TABBAR_PRIVATE_LENS && !targetEnvironment(macCatalyst)
        if native != nil { needsEffect = false }
        #endif
        var effect: UIVisualEffect?
        if needsEffect {
            #if compiler(>=6.2)
            if #available(iOS 26, *), glass {
                effect = UIGlassEffect(style: .regular)
            } else {
                effect = UIBlurEffect(style: .systemUltraThinMaterial)
            }
            #else
            effect = UIBlurEffect(style: .systemUltraThinMaterial)
            #endif
        }
        material.effect = effect
        selection.backgroundColor = raised && !solid ? restingColor.withAlphaComponent(0.035) : restingColor
        material.clipsToBounds = !glass
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            material.cornerConfiguration = .capsule()
        }
        #endif
        selection.layer.shadowOpacity = needsEffect ? 0.15 : 0
        selection.layer.shadowRadius = 8
        selection.layer.shadowOffset = CGSize(width: 0, height: 3)
        selection.layer.borderWidth = needsEffect && !glass ? 1 : 0
        selection.layer.borderColor = UIColor.white.withAlphaComponent(0.6).cgColor
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        normal.frame = bounds
        highlighted.frame = bounds
        render(at: CACurrentMediaTime())
    }

    func press(_ frame: CGRect) {
        let time = CACurrentMediaTime()
        motion.press(frame, at: time)
        start(at: time)
    }

    func drag(to x: CGFloat) {
        let time = CACurrentMediaTime()
        motion.drag(to: x, at: time)
        render(at: time)
    }

    func settle(on frame: CGRect, animated: Bool, cancelled: Bool = false) {
        let time = CACurrentMediaTime()
        if !animated || motion.target.isEmpty || frame.isEmpty {
            stop()
            motion.reset(to: frame)
            render(at: time)
        } else {
            motion.settle(on: frame, at: time, cancelled: cancelled)
            start(at: time)
        }
    }

    private func start(at time: CFTimeInterval) {
        render(at: time)
        guard link == nil else { return }
        let driver = Driver()
        driver.owner = self
        let displayLink = CADisplayLink(target: driver, selector: #selector(Driver.tick(_:)))
        displayLink.add(to: .main, forMode: .common)
        link = displayLink
    }

    private func step() {
        let time = CACurrentMediaTime()
        if !motion.advance(to: time) { stop() }
        render(at: time)
    }

    private func stop() {
        link?.invalidate()
        link = nil
    }

    /// 一帧内同时更新背景、两个遮罩和选中内容缩放，避免快速移动时露出重影。
    private func render(at time: CFTimeInterval) {
        let visible = !motion.target.isEmpty
        let isRaised = motion.isRaised(at: time) && visible
        if raised != isRaised {
            raised = isRaised
            updateMaterial()
        }
        var rect = motion.frame
        if !glass {
            // 模糊面板需要裁剪圆角。每侧只扩 2 点，避免放大后上下两端被胶囊截平。
            let inset = 6 * motion.lift
            rect = rect.insetBy(dx: inset, dy: inset)
        }
        // 高速甩到首尾时限制惯性越界，保留镜片抬起和弹性伸缩所需的空间。
        if visible, bounds.width > 0 {
            let margin = min(bounds.width / 2, motion.target.width / 2 + 4)
            let center = max(margin, min(rect.midX, bounds.width - margin))
            rect.origin.x = center - rect.width / 2
        }
        let radius = min(rect.width, rect.height) / 2
        #if HY_TABBAR_PRIVATE_LENS && !targetEnvironment(macCatalyst)
        native?.view.isHidden = !visible
        native?.update(frame: rect, raised: raised, animated: link != nil || raised)
        #endif
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        selection.isHidden = !visible
        selection.frame = rect
        selection.layer.cornerRadius = radius
        material.frame = selection.bounds
        #if compiler(>=6.2)
        if #unavailable(iOS 26) { material.layer.cornerRadius = radius }
        #else
        material.layer.cornerRadius = radius
        #endif
        let path = UIBezierPath(roundedRect: rect, cornerRadius: radius)
        let outside = UIBezierPath(rect: bounds.insetBy(dx: -16, dy: -16))
        if visible { outside.append(path) }
        normalMask.frame = bounds
        normalMask.path = outside.cgPath
        selectedMask.frame = bounds
        selectedMask.path = path.cgPath
        highlighted.isHidden = !visible
        let scale = 1 + 0.15 * motion.lift
        for item in highlighted.subviews {
            item.transform = CGAffineTransform(scaleX: scale, y: scale)
        }
    }
}
