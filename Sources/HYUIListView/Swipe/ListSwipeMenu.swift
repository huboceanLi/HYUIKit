import UIKit

/// 仅拖出操作区时创建。各按钮从物理边缘向内排列，显示顺序不随拖动改变。
final class ListSwipeMenu: UIView {
    let actions: [HYListSwipeAction]
    let onLeft: Bool
    let motion: ListSwipeMotion
    private let widths: [CGFloat]
    private var buttons: [UIButton] = []
    private var observers: [HYListSwipeActionContent] = []
    private var lastProgress: CGFloat?

    init(
        actions: [HYListSwipeAction], onLeft: Bool, size: CGSize, allowsFullSwipe: Bool,
        select: @escaping (ListSwipeMenu, HYListSwipeAction) -> Void
    ) {
        self.actions = actions
        self.onLeft = onLeft
        motion = ListSwipeMotion(
            rowWidth: size.width, actions: actions, allowsFullSwipe: allowsFullSwipe)
        let requested = actions.map { min($0.width, size.width) }
        let scale = motion.menuWidth / max(1, requested.reduce(0, +))
        widths = requested.map { $0 * scale }
        super.init(frame: CGRect(origin: .zero, size: size))
        clipsToBounds = true
        isUserInteractionEnabled = false
        for action in actions {
            let button = makeButton(action, height: size.height)
            button.addAction(
                UIAction { [weak self] _ in
                    if let self { select(self, action) }
                }, for: .primaryActionTriggered)
            buttons.append(button)
            addSubview(button)
        }
        update(distance: 0)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func makeButton(_ action: HYListSwipeAction, height: CGFloat) -> UIButton {
        let button = UIButton(type: .system)
        button.clipsToBounds = true
        button.backgroundColor = action.backgroundColor
        button.accessibilityLabel = action.title
        button.isPointerInteractionEnabled = true
        if let content = action.makeContentView?() {
            button.frame = CGRect(
                x: 0, y: 0, width: min(bounds.width, action.width), height: height)
            content.frame = button.bounds
            content.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            content.isUserInteractionEnabled = false
            content.accessibilityElementsHidden = true
            button.addSubview(content)
            if let observer = content as? HYListSwipeActionContent { observers.append(observer) }
        } else {
            var configuration = UIButton.Configuration.plain()
            configuration.title = action.title
            configuration.titleLineBreakMode = .byTruncatingTail
            configuration.baseForegroundColor = action.foregroundColor
            configuration.contentInsets = .init(top: 0, leading: 4, bottom: 0, trailing: 4)
            // 行高由列表宿主决定。组合音标占用更多高度时，沿用窄空间下只展示标题的规则。
            var minimum: CGFloat = 56
            if action.adjustsLineHeightForContent, let image = action.image, let font = button.titleLabel?.font {
                let needed = listTitleHeight([action.title], font: font, minimum: ceil(font.lineHeight))
                if needed > ceil(font.lineHeight) { minimum = max(minimum, needed + image.size.height + 3) }
            }
            if height >= minimum && !traitCollection.preferredContentSizeCategory.isAccessibilityCategory {
                configuration.image = action.image
                configuration.imagePlacement = .top
                configuration.imagePadding = 3
            }
            button.configuration = configuration
        }
        return button
    }

    func update(distance: CGFloat) {
        let width = motion.menuWidth
        guard width > 0 else { return }
        let progress = min(1, max(0, distance / width))
        let extra = max(0, distance - width)
        // 正文可能透明，裁剪范围必须跟随实际位移。
        frame = CGRect(
            x: onLeft ? 0 : motion.rowWidth - distance, y: 0, width: distance, height: bounds.height
        )
        // 全滑时边缘按钮逐渐盖过其他操作，越过执行阈值时只展示即将执行的操作。
        let threshold = motion.fullSwipeThreshold
        let expansion = motion.allowsFullSwipe ? min(1, extra / (threshold - width)) : 0
        var edge: CGFloat = 0
        for (index, button) in buttons.enumerated() {
            let natural = widths[index]
            let buttonWidth =
                index == 0
                ? natural + extra + (width - natural) * expansion
                : natural * (1 - expansion)
            let x = onLeft ? edge : bounds.width - edge - buttonWidth
            button.frame = CGRect(x: x, y: 0, width: buttonWidth, height: bounds.height)
            edge += buttonWidth
        }
        if progress != lastProgress {
            lastProgress = progress
            for observer in observers { observer.updateRevealProgress(progress) }
        }
    }
}
