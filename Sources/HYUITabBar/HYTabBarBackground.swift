import UIKit
import HYUIDesign

/// 整条底边共用一张渐变遮罩。胶囊外仍能看到滚动内容，底部延续最后一个采样值。
@MainActor
final class HYTabBarEdgeView: UIView {
    static let extensionHeight: CGFloat = 8
    private let gradient = CAGradientLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        // 将自下而上的原始采样转为自上而下的位置和透明度，保留非线性曲线。
        let samples: [(position: Int, alpha: Int)] = [
            (287, 0), (227, 12), (209, 23), (200, 30), (194, 36), (189, 41), (184, 46), (180, 51),
            (177, 55), (174, 59), (172, 62), (169, 66), (167, 69), (165, 72), (163, 75), (161, 78),
            (159, 81), (157, 84), (155, 87), (153, 90), (151, 93), (149, 96), (147, 99), (145, 102),
            (143, 105), (142, 107), (140, 110), (138, 113), (136, 116), (135, 118), (133, 121),
            (131, 124), (130, 126), (128, 129), (126, 132), (124, 135), (122, 138), (120, 141),
            (118, 144), (116, 147), (114, 150), (113, 152), (111, 154), (109, 157), (108, 159),
            (106, 161), (104, 164), (102, 166), (100, 168), (98, 171), (96, 173), (94, 175),
            (92, 177), (90, 179), (88, 181), (87, 182), (86, 183), (85, 184), (84, 185), (83, 186),
            (82, 187), (81, 188), (79, 189), (78, 190), (77, 191), (75, 192), (74, 193), (73, 194),
            (71, 195), (70, 196), (68, 197), (67, 198), (65, 199), (63, 200), (61, 201), (60, 202),
            (58, 203), (55, 204), (52, 205), (49, 206), (46, 207), (44, 208), (41, 209), (38, 210),
            (35, 211), (31, 212), (25, 213), (17, 214), (6, 215), (0, 216)
        ]
        gradient.colors = samples.map { UIColor(white: 0, alpha: CGFloat($0.alpha) / 216).cgColor }
        gradient.locations = samples.map { NSNumber(value: 1 - Double($0.position) / 287) }
        gradient.startPoint = CGPoint(x: 0.5, y: 0)
        layer.mask = gradient
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.frame = bounds
        gradient.endPoint = CGPoint(x: 0.5, y: min(1, 40 / max(1, bounds.height)))
        CATransaction.commit()
    }
}

/// 胶囊内部承载选中背景和所有项目。外层投影与内层裁剪分开，避免切掉玻璃边缘。
@MainActor
final class HYTabBarSurface: UIView {
    let effectView = UIVisualEffectView(effect: nil)
    let lens = HYTabBarLensView()
    var selection: UIView { lens.selection }
    private let shadow = UIImageView()
    private var shadowRadius: CGFloat = 0
    private var appearance: Appearance?

    private enum Appearance: Equatable {
        case solid, blur, glass(UIColor)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(shadow)
        addSubview(effectView)
        effectView.contentView.addSubview(lens)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func update(design: HYDesign, configuration: HYTabBarConfiguration, dark: Bool) {
        let tint = configuration.backgroundColor
        let solid = UIAccessibility.isReduceTransparencyEnabled || design.theme.material == .solid
        var next: Appearance = solid ? .solid : .blur
        #if compiler(>=6.2)
        if #available(iOS 26, *), !solid, design.theme.material != .blur {
            next = .glass(tint ?? UIColor(white: 1, alpha: dark ? 0.025 : 0.1))
        }
        #endif
        // 仅材质或染色变化时替换 effect，切页、滚动和调整窗口大小不打断原生采样。
        if appearance != next {
            appearance = next
            switch next {
            case .solid:
                effectView.effect = nil
            case .blur:
                effectView.effect = UIBlurEffect(style: .systemUltraThinMaterial)
            #if compiler(>=6.2)
            case let .glass(color):
                if #available(iOS 26, *) {
                    let glass = UIGlassEffect(style: .regular)
                    glass.tintColor = color
                    glass.isInteractive = true
                    effectView.effect = glass
                }
            #else
            case .glass:
                break
            #endif
            }
            setNeedsLayout()
        }
        let native: Bool
        if case .glass = next { native = true } else { native = false }
        shadow.isHidden = native
        effectView.clipsToBounds = !native
        let panel = dark ? UIColor(white: 0.11, alpha: 0.85) : UIColor(white: 1, alpha: 0.7)
        if solid {
            effectView.contentView.backgroundColor = (tint ?? design.color(.background)).withAlphaComponent(1)
        } else {
            effectView.contentView.backgroundColor = native ? .clear : (tint ?? panel)
        }
        let rim = UIColor(white: 1, alpha: dark ? 0.15 : 0.6)
        let border = configuration.showsSeparator ? (configuration.separatorColor ?? .separator) : rim
        effectView.layer.borderColor = border.resolvedColor(with: traitCollection).cgColor
        effectView.layer.borderWidth = configuration.showsSeparator
            ? 1 / max(1, traitCollection.displayScale) : (native ? 0 : 0.8)
        lens.configure(glass: native, solid: solid, dark: dark, background: self)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let radius = min(bounds.width, bounds.height) / 2
        effectView.frame = bounds
        lens.frame = bounds
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            effectView.cornerConfiguration = .capsule(maximumRadius: radius)
        } else {
            effectView.layer.cornerRadius = radius
        }
        #else
        effectView.layer.cornerRadius = radius
        #endif
        guard !shadow.isHidden, radius > 0 else { return }
        shadow.frame = bounds.insetBy(dx: -32, dy: -32)
        if shadowRadius != radius {
            shadowRadius = radius
            shadow.image = Self.shadowImage(radius: radius)
        }
    }

    /// 旧系统的三层柔和投影只按圆角绘制一次，中段拉伸时不重复渲染。
    private static func shadowImage(radius: CGFloat) -> UIImage {
        let cap = 32 + radius
        let size = CGSize(width: cap * 2 + 1, height: cap * 2 + 1)
        let image = UIGraphicsImageRenderer(size: size).image { renderer in
            let context = renderer.cgContext
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 32, dy: 32)
            // 投影源内缩，清除中心时一并擦掉抗锯齿边缘，避免拉伸后在圆角留下黑点。
            let inset = min(1, radius / 2)
            let source = UIBezierPath(roundedRect: rect.insetBy(dx: inset, dy: inset),
                                      cornerRadius: radius - inset).cgPath
            for (offset, blur, alpha) in [(1.0, 40.0, 0.04), (0, 30, 0.045), (0, 20, 0.01)] {
                context.setShadow(offset: CGSize(width: 0, height: offset), blur: blur,
                                  color: UIColor(white: 0, alpha: alpha).cgColor)
                context.addPath(source)
                context.fillPath()
            }
            context.setShadow(offset: .zero, blur: 0, color: nil)
            context.setBlendMode(.clear)
            context.addPath(UIBezierPath(roundedRect: rect, cornerRadius: radius).cgPath)
            context.fillPath()
        }
        return image.resizableImage(withCapInsets: .init(top: cap, left: cap, bottom: cap, right: cap),
                                    resizingMode: .stretch)
    }
}
