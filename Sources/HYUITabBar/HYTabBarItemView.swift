import HYUIDesign
import UIKit
import HYUIBadge
import Lottie

/// 纯展示层。普通态和选中态分别解析颜色，动画共享模型，只有提交选中时才同步播放。
@MainActor
final class HYTabBarItemFace: UIView {
    let icon = UIImageView()
    let caption = HYAdaptiveLabel()
    let animation: LottieAnimationView?
    private let content: HYTabBarContent?
    private var animationColor: UIColor?
    private var iconSize = CGSize.zero
    private var gap: CGFloat = 0

    init(content: HYTabBarContent?, model: LottieAnimation?) {
        self.content = content
        animation = model.map { LottieAnimationView(animation: $0) }
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        if let content {
            addSubview(content)
        } else {
            icon.contentMode = .scaleAspectFit
            caption.textAlignment = .center
            caption.adjustsFontSizeToFitWidth = true
            caption.minimumScaleFactor = 0.75
            addSubview(icon)
            addSubview(caption)
            if let animation {
                animation.contentMode = .scaleAspectFit
                animation.loopMode = .playOnce
                addSubview(animation)
            }
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func update(_ state: HYTabBarItemState, item: HYTabBarItem, configuration: HYTabBarConfiguration,
                committed: Bool, changed: Bool, play: Bool) {
        alpha = state.isEnabled ? 1 : 0.4
        iconSize = item.style.imageSize ?? configuration.itemStyle.imageSize ?? CGSize(width: 25, height: 25)
        gap = max(0, item.style.spacing ?? configuration.itemStyle.spacing ?? 2)
        content?.update(state)
        caption.font = state.font
        caption.text = state.title
        caption.textColor = state.titleColor
        icon.tintColor = state.tintColor
        let image = state.isSelected ? item.selectedImage ?? item.image : item.image ?? item.selectedImage
        icon.image = image?.renderingMode == .alwaysOriginal ? image : image?.withRenderingMode(.alwaysTemplate)
        if let animation {
            let resolved = state.tintColor.resolvedColor(with: traitCollection)
            if resolved != animationColor {
                animationColor = resolved
                for path in item.animationColorKeypaths {
                    animation.setValueProvider(ColorValueProvider(resolved.lottieColorValue),
                                               keypath: AnimationKeypath(keypath: path))
                }
            }
            let visible = state.isSelected || item.image == nil || !item.animationColorKeypaths.isEmpty
            icon.isHidden = visible
            animation.isHidden = !visible
            if play && visible {
                animation.play(fromProgress: 0, toProgress: 1, loopMode: .playOnce)
            } else if changed || !state.allowsMotion || !animation.isAnimationPlaying {
                animation.currentProgress = committed ? 1 : 0
            }
        }
        setNeedsLayout()
    }

    var iconFrame: CGRect {
        geometry().icon
    }

    private func geometry() -> (icon: CGRect, title: CGRect) {
        let hasIcon = content != nil || animation != nil || icon.image != nil
        let hidden = hasIcon && traitCollection.verticalSizeClass == .compact
        let hasTitle = content == nil && !hidden && caption.text?.isEmpty == false
        let measured = hasTitle ? caption.lineHeight(
            minimum: ceil(caption.font.lineHeight), width: max(0, bounds.width - 4)) : 0
        let titleHeight = min(measured, bounds.height * (hasIcon ? 0.48 : 1))
        let space = hasTitle && hasIcon ? min(bounds.height / 4, gap) : 0
        let size = CGSize(width: min(bounds.width, max(0, iconSize.width)),
                          height: hasIcon ? min(bounds.height - titleHeight - space, max(0, iconSize.height)) : 0)
        let y = (bounds.height - size.height - space - titleHeight) / 2
        let frame = CGRect(x: bounds.midX - size.width / 2, y: y, width: size.width, height: size.height)
        return (frame, CGRect(x: 2, y: frame.maxY + space, width: max(0, bounds.width - 4), height: titleHeight))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        content?.frame = bounds
        let frames = geometry()
        icon.frame = frames.icon
        animation?.frame = frames.icon
        caption.frame = frames.title
        caption.isHidden = frames.title.isEmpty
    }
}

/// 单一命中区和读屏入口。两个展示层不接收触摸，角标也不参加镜片裁切。
@MainActor
final class HYTabBarItemView: UIControl {
    let id: String
    let normal: HYTabBarItemFace
    let highlightedFace: HYTabBarItemFace
    var hasAnimation: Bool { highlightedFace.animation != nil }
    private let sharedContent: HYTabBarContent?
    private let customBadge: HYTabBarContent?
    private let badge: HYBadgeView
    private let textBadge = HYAdaptiveLabel()
    private var textBadgeSize = CGSize.zero
    private var offset = UIOffset.zero
    var onTap: (() -> Void)?

    init(_ item: HYTabBarItem, context: HYDesignContext) {
        id = item.id
        let first = item.customView?()
        let second = item.customView?()
        let shared = first != nil && first === second
        sharedContent = shared ? first : nil
        let model = item.customView == nil ? Self.model(item.animation) : nil
        normal = HYTabBarItemFace(content: shared ? nil : first, model: model)
        highlightedFace = HYTabBarItemFace(content: shared ? nil : second, model: model)
        normal.isHidden = shared
        highlightedFace.isHidden = shared
        customBadge = item.customBadgeView?()
        badge = HYBadgeView(context: context)
        super.init(frame: .zero)
        isAccessibilityElement = true
        accessibilityIdentifier = "HYTabBar." + id
        textBadge.textAlignment = .center
        textBadge.clipsToBounds = true
        if let sharedContent { addSubview(sharedContent) }
        addSubview(badge)
        addSubview(textBadge)
        if let customBadge { addSubview(customBadge) }
        for child in subviews { child.isUserInteractionEnabled = false }
        addTarget(self, action: #selector(tapped), for: .touchUpInside)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private static func model(_ source: HYTabBarItem.Animation?) -> LottieAnimation? {
        let model: LottieAnimation?
        switch source {
        case let .named(name, bundle):
            let key = name.hasSuffix(".json") ? String(name.dropLast(5)) : name
            model = LottieAnimation.named(key, bundle: bundle)
        case .data(let data): model = try? LottieAnimation.from(data: data)
        case nil: return nil
        }
        guard let model, !model.bounds.isEmpty,
              model.duration.isFinite, model.duration > 0 else { return nil }
        return model
    }

    @objc private func tapped() { if isEnabled { onTap?() } }

    override func accessibilityActivate() -> Bool {
        guard isEnabled else { return false }
        onTap?()
        return true
    }

    func update(_ item: HYTabBarItem, selected: Bool, configuration: HYTabBarConfiguration,
                snapshot: HYDesignSnapshot, animate: Bool) {
        normal.caption.adjustsLineHeightForContent = configuration.adjustsLineHeightForContent
        highlightedFace.caption.adjustsLineHeightForContent = configuration.adjustsLineHeightForContent
        badge.adjustsLineHeightForContent = configuration.adjustsLineHeightForContent
        textBadge.adjustsLineHeightForContent = configuration.adjustsLineHeightForContent
        let changed = isSelected != selected
        isSelected = selected
        isEnabled = item.isEnabled
        alpha = isEnabled ? 1 : 0.4
        offset = item.badgeOffset ?? configuration.badgeOffset
        let design = snapshot.design
        let style = item.style, shared = configuration.itemStyle
        let motion = design.animation.enabled && !UIAccessibility.isReduceMotionEnabled && UIView.areAnimationsEnabled
        func state(_ active: Bool) -> HYTabBarItemState {
            let color = active
                ? style.selectedColor ?? shared.selectedColor ?? design.color(.primary)
                : style.normalColor ?? shared.normalColor ?? design.color(.textPrimary)
            let title = active
                ? style.selectedTitleColor ?? shared.selectedTitleColor ?? color
                : style.titleColor ?? shared.titleColor ?? color
            let selectedFont = style.selectedFont ?? style.font ?? shared.selectedFont ?? shared.font
            let font = active ? selectedFont ?? HYFont.size(10).medium : style.font ?? shared.font ?? HYFont.size(10).regular
            return HYTabBarItemState(id: id, title: snapshot.text(item.title), isSelected: active,
                isEnabled: isEnabled, badge: item.badge, snapshot: snapshot, tintColor: color, titleColor: title,
                font: design.font(font, style: .caption2), allowsMotion: motion)
        }
        let idle = state(false), active = state(true)
        let play = changed && selected && animate && motion && window != nil
        normal.update(idle, item: item, configuration: configuration, committed: selected, changed: changed, play: play)
        highlightedFace.update(active, item: item, configuration: configuration, committed: selected,
                               changed: changed, play: play)
        let current = selected ? active : idle
        sharedContent?.update(current)
        accessibilityTraits = selected ? [.button, .selected] : .button
        if !isEnabled { accessibilityTraits.insert(.notEnabled) }
        accessibilityLabel = current.title
        updateBadge(current, style: item.badgeStyle ?? configuration.badgeStyle, animate: animate && motion)
        setNeedsLayout()
    }

    private func updateBadge(_ state: HYTabBarItemState, style: HYTabBarBadgeStyle?, animate: Bool) {
        let value = state.badge
        let unread = state.snapshot.text("hy.status.unread", fallback: "Unread")
        let maximum = max(1, style?.maximumCount ?? 99)
        var native = HYBadgeView.Badge.none
        var text: String?
        accessibilityValue = nil
        if value.isVisible {
            switch value {
            case .none: break
            case .dot:
                native = .dot
                accessibilityValue = unread
            case .count(let count):
                native = .count(count)
                text = count > maximum ? "\(maximum)+" : String(count)
                accessibilityValue = "\(unread) \(count)"
            case .text(let label):
                text = label
                accessibilityValue = label
            }
        }
        let useNative = style == nil && customBadge == nil && native.isVisible
        badge.setBadge(useNative ? native : .none, animated: animate && (useNative || !value.isVisible))
        customBadge?.isHidden = !value.isVisible
        customBadge?.update(state)
        textBadge.isHidden = !value.isVisible || useNative || customBadge != nil
        guard !textBadge.isHidden else { return }
        let appearance = style ?? HYTabBarBadgeStyle()
        let design = state.snapshot.design
        textBadge.font = design.font(appearance.font, style: .caption2)
        textBadge.text = text
        textBadge.backgroundColor = appearance.backgroundColor ?? design.color(.destructive)
        textBadge.textColor = appearance.textColor ?? design.color(.onPrimary)
        let h = text == nil ? max(1, appearance.dotSize)
            : textBadge.lineHeight(minimum: max(16, ceil(textBadge.font.lineHeight) + 2), width: .greatestFiniteMagnitude)
        textBadgeSize = CGSize(width: text == nil ? h : max(h, textBadge.intrinsicContentSize.width + 8), height: h)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        sharedContent?.frame = bounds
        let frame = (isSelected ? highlightedFace : normal).iconFrame
        let y = frame.minY
        let bubble: UIView
        let desired: CGSize
        if let customBadge {
            bubble = customBadge
            let intrinsic = customBadge.intrinsicContentSize
            desired = intrinsic.width > 0 && intrinsic.height > 0 ? intrinsic : customBadge.sizeThatFits(bounds.size)
        } else {
            bubble = textBadge.isHidden ? badge : textBadge
            desired = textBadge.isHidden ? badge.intrinsicContentSize : textBadgeSize
        }
        let width = max(0, min(desired.width, bounds.width - 2))
        let height = max(0, min(desired.height, bounds.height))
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let x = (rtl ? frame.minX : frame.maxX) + offset.horizontal
        bubble.bounds.size = CGSize(width: width, height: height)
        bubble.center = CGPoint(x: max(width / 2, min(x, bounds.width - width / 2)),
                                y: max(height / 2, min(y + offset.vertical, bounds.height - height / 2)))
        textBadge.layer.cornerRadius = height / 2
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            normal.animation?.currentProgress = isSelected ? 1 : 0
            highlightedFace.animation?.currentProgress = isSelected ? 1 : 0
        }
    }
}
