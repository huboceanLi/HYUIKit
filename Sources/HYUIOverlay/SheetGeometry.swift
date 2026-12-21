import UIKit

/// 贴底面板的宽度策略。选择类面板在 iPad 上居中，最大宽度为 653 pt。
public enum HYSheetPanelStyle {
    case standard
    case selection
}

/// 窗口决定面板位置，显示屏尺寸仅用于估算屏幕圆角。卡片自身的尺寸不参与内外屏判断。
struct SheetGeometry {
    let width: CGFloat
    let centerOffset: CGFloat
    let bottomInset: CGFloat
    let top: CGFloat
    let bottomLeft: CGFloat
    let bottomRight: CGFloat
    let followsWindow: Bool

    init(bounds: CGRect, safe: CGRect, room: CGRect, screen: CGSize, scale: CGFloat,
         idiom: UIUserInterfaceIdiom, style: HYSheetPanelStyle, topRadius: CGFloat,
         statusBarHeight: CGFloat = 0) {
        func matches(_ short: CGFloat, _ long: CGFloat) -> Bool {
            idiom == .phone && abs(min(bounds.width, bounds.height) - short) <= 1 &&
                abs(max(bounds.width, bounds.height) - long) <= 1
        }
        let inner = matches(669, 951)
        let outer = matches(466, 678)
        let margin: CGFloat = inner && bounds.width > bounds.height ? 149 : 10
        // 折叠屏的侧边距相对整窗计算，遇到活动分隔或遮挡时仍以连续可用区域为边界。
        let left = (inner || outer) && room.minX == safe.minX ? bounds.minX : room.minX
        let right = (inner || outer) && room.maxX == safe.maxX ? bounds.maxX : room.maxX
        let available = max(0, right - left - 2 * margin)
        followsWindow = idiom == .pad && style == .selection
        width = followsWindow ? min(653, available) : available
        centerOffset = (left + right) / 2 - room.midX
        // 仅当面板靠近窗口底边时将安全区移到面板内部。键盘或折痕上方不重复留白。
        bottomInset = room.maxY == safe.maxY ? max(0, bounds.maxY - safe.maxY) : 0
        top = inner ? 48 : outer ? 40 : topRadius
        if inner || outer {
            bottomLeft = inner ? 48 : 8
            bottomRight = 48
        } else {
            let radius = Self.screenRadius(screen, scale: max(1, scale), statusBarHeight: statusBarHeight,
                                           homeIndicator: bounds.maxY > safe.maxY)
            bottomLeft = followsWindow ? topRadius : max(24, radius) - 2
            bottomRight = bottomLeft
        }
    }

    // 逻辑尺寸相同的屏幕使用相同的适配值，不查询私有属性或设备标识。
    private static func screenRadius(_ size: CGSize, scale: CGFloat, statusBarHeight: CGFloat,
                                     homeIndicator: Bool) -> CGFloat {
        let short = Int(min(size.width, size.height).rounded())
        let long = Int(max(size.width, size.height).rounded())
        switch (short, long) {
        case (375, 812): return statusBarHeight == 47 ? 53 + 1 / scale : 39
        case (414, 896): return scale == 2 ? 41.5 : 39
        case (390, 844), (320, 693): return 47 + 1 / scale
        case (428, 926): return 53 + 1 / scale
        case (393, 852), (430, 932): return 55
        case (402, 874), (440, 956), (420, 912): return 62
        default: return homeIndicator && long < 1024 ? 39 : 0
        }
    }

    @MainActor
    func applyCorners(to card: UIView, surface: UIVisualEffectView) {
        guard !card.bounds.isEmpty else { return }
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            func lower(_ corner: UIRectCorner, _ fallback: CGFloat) -> UICornerRadius {
                guard followsWindow else { return .fixed(fallback) }
                let radius = card.window?.effectiveRadius(corner: corner) ?? 0
                return radius > 0 ? .fixed(radius) : .containerConcentric(minimum: fallback)
            }
            let corners = UICornerConfiguration.corners(
                topLeftRadius: .fixed(top), topRightRadius: .fixed(top),
                bottomLeftRadius: lower(.bottomLeft, bottomLeft), bottomRightRadius: lower(.bottomRight, bottomRight))
            for view in [card, surface] where view.cornerConfiguration != corners {
                view.cornerConfiguration = corners
            }
            return
        }
        #endif
        // 旧系统在固定容器上裁剪底板和内容，滚动时轮廓保持原位。
        let rect = card.bounds
        let limit = min(rect.width, rect.height) / 2
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.midX, y: 0))
        let tr = CGPoint(x: rect.width, y: 0)
        let br = CGPoint(x: rect.width, y: rect.height)
        let bl = CGPoint(x: 0, y: rect.height)
        path.addArc(tangent1End: tr, tangent2End: br, radius: min(limit, top))
        path.addArc(tangent1End: br, tangent2End: bl, radius: min(limit, bottomRight))
        path.addArc(tangent1End: bl, tangent2End: .zero, radius: min(limit, bottomLeft))
        path.addArc(tangent1End: .zero, tangent2End: tr, radius: min(limit, top))
        path.closeSubpath()
        let mask = card.layer.mask as? CAShapeLayer ?? CAShapeLayer()
        guard mask.path != path else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.frame = rect
        mask.path = path
        card.layer.mask = mask
        CATransaction.commit()
    }
}
