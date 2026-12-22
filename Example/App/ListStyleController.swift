#if canImport(HYUIListView)
    import HYUIKit
    import HYUIListView
    import UIKit

    /// 示例页的展示偏好。列表组件本身不需要了解这些业务样式。
    struct ReadingStyle: Equatable {
        enum Layout: CaseIterable, Hashable {
            case standard, compact, cards, grouped

            var title: String {
                switch self {
                case .standard: return "标准"
                case .compact: return "紧凑"
                case .cards: return "卡片"
                case .grouped: return "分组"
                }
            }
        }

        var layout = Layout.standard
        var pinsHeaders = true
        var icons = true
        var separators = true
        var animates = true
        var swipeEnabled = false
        var allowsFullSwipe = false
        var allowsTwoFingers = false
        var allowsSimultaneousRows = false

        func rowHeight(in traits: UITraitCollection) -> CGFloat {
            let title = UIFont.preferredFont(forTextStyle: .headline, compatibleWith: traits)
                .lineHeight
            if layout == .compact { return max(48, ceil(title) + 20) }
            let detail = UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: traits)
                .lineHeight
            return ceil(title + detail) + (layout == .cards ? 46 : 32)
        }
    }

    /// 样式选项也由 HYListView 渲染。修改只影响当前阅读清单，关闭面板后仍保留所选样式。
    final class ListStyleController: UIViewController {
        private enum Option: Hashable {
            case layout(ReadingStyle.Layout)
            case icons, separators, animation
            case swipe, fullSwipe, twoFingers, simultaneousRows

            var title: String {
                switch self {
                case .layout(let layout): return layout.title + "列表"
                case .icons: return "显示图标"
                case .separators: return "显示分隔线"
                case .animation: return "增删动画"
                case .swipe: return "左右侧滑"
                case .fullSwipe: return "全滑执行首个操作"
                case .twoFingers: return "同一行允许双指"
                case .simultaneousRows: return "允许多行同时侧滑"
                }
            }

            var symbol: String {
                switch self {
                case .layout(.standard): return "list.bullet"
                case .layout(.compact): return "line.3.horizontal"
                case .layout(.cards): return "rectangle.grid.1x2"
                case .layout(.grouped): return "list.bullet.indent"
                case .icons: return "photo"
                case .separators: return "minus"
                case .animation: return "sparkles"
                case .swipe: return "arrow.left.and.right"
                case .fullSwipe: return "arrow.right.to.line"
                case .twoFingers: return "hand.draw"
                case .simultaneousRows: return "rectangle.stack"
                }
            }
        }

        private struct Choice: Identifiable, Equatable {
            let id: Option
            let enabled: Bool
            let height: CGFloat
        }

        private var style: ReadingStyle
        private let design: HYDesign
        private let onChange: (ReadingStyle) -> Void
        private let pinSwitch = UISwitch()
        private let pinRow = UIStackView()
        private lazy var list = HYListView<Choice, UIButton>(
            height: { choice, _ in choice.height },
            makeView: { UIButton(type: .system) },
            configure: { [weak self] button, choice in self?.configure(button, with: choice) }
        )

        init(style: ReadingStyle, design: HYDesign, onChange: @escaping (ReadingStyle) -> Void) {
            self.style = style
            self.design = design
            self.onChange = onChange
            super.init(nibName: nil, bundle: nil)
            preferredContentSize = CGSize(width: 420, height: 570)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func viewDidLoad() {
            super.viewDidLoad()
            title = "列表样式"
            view.backgroundColor = design.color(.background)
            navigationItem.leftBarButtonItem = UIBarButtonItem(
                title: "重置",
                primaryAction: UIAction { [weak self] _ in
                    self?.apply(ReadingStyle())
                })
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                title: "完成",
                primaryAction: UIAction { [weak self] _ in
                    self?.dismiss(animated: true)
                })
            list.accessibilityIdentifier = "list.styles"
            configurePinRow()
            // 吸顶开关固定在选项下方，窄窗或半屏展示时也可以直接操作。
            let stack = UIStackView(arrangedSubviews: [list, pinRow])
            stack.axis = .vertical
            stack.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(stack)
            let area = view.safeAreaLayoutGuide
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: area.leadingAnchor, constant: 12),
                stack.trailingAnchor.constraint(equalTo: area.trailingAnchor, constant: -12),
                stack.topAnchor.constraint(equalTo: area.topAnchor),
                stack.bottomAnchor.constraint(equalTo: area.bottomAnchor),
            ])
            render()
        }

        private func configurePinRow() {
            let label = UILabel()
            label.text = "组头吸顶"
            label.font = .preferredFont(forTextStyle: .body)
            label.adjustsFontForContentSizeCategory = true
            label.textColor = design.color(.textPrimary)
            label.numberOfLines = 0
            label.isAccessibilityElement = false

            pinSwitch.accessibilityIdentifier = "list.styles.pinHeaders"
            pinSwitch.accessibilityLabel = label.text
            pinSwitch.onTintColor = design.color(.primary)
            pinSwitch.addAction(
                UIAction { [weak self] _ in
                    guard let self else { return }
                    var updated = self.style
                    updated.pinsHeaders = self.pinSwitch.isOn
                    self.apply(updated)
                }, for: .valueChanged)

            pinRow.alignment = .center
            pinRow.spacing = 12
            pinRow.isLayoutMarginsRelativeArrangement = true
            pinRow.directionalLayoutMargins = .init(top: 12, leading: 12, bottom: 12, trailing: 12)
            pinRow.addArrangedSubview(label)
            pinRow.addArrangedSubview(pinSwitch)
        }

        override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
            super.traitCollectionDidChange(previousTraitCollection)
            if isViewLoaded,
                previousTraitCollection?.preferredContentSizeCategory
                    != traitCollection.preferredContentSizeCategory
            {
                render()
            }
        }

        private func render() {
            pinRow.isHidden = style.layout != .grouped
            pinSwitch.isOn = style.pinsHeaders
            let font = UIFont.preferredFont(forTextStyle: .body, compatibleWith: traitCollection)
            let height = max(56, ceil(font.lineHeight) + 24)
            var choices = ReadingStyle.Layout.allCases.map {
                Choice(id: .layout($0), enabled: style.layout == $0, height: height)
            }
            choices.append(Choice(id: .icons, enabled: style.icons, height: height))
            if style.layout != .cards {
                choices.append(Choice(id: .separators, enabled: style.separators, height: height))
            }
            choices.append(Choice(id: .animation, enabled: style.animates, height: height))
            choices.append(Choice(id: .swipe, enabled: style.swipeEnabled, height: height))
            if style.swipeEnabled {
                choices.append(
                    Choice(id: .fullSwipe, enabled: style.allowsFullSwipe, height: height))
                choices.append(
                    Choice(id: .twoFingers, enabled: style.allowsTwoFingers, height: height))
                choices.append(
                    Choice(
                        id: .simultaneousRows, enabled: style.allowsSimultaneousRows, height: height
                    ))
            }
            list.apply(choices)
        }

        private func configure(_ button: UIButton, with choice: Choice) {
            var config = UIButton.Configuration.tinted()
            config.title = choice.id.title
            config.titleLineBreakMode = .byTruncatingTail
            config.image = UIImage(
                systemName: choice.enabled ? "checkmark.circle.fill" : choice.id.symbol)
            config.imagePadding = 12
            config.baseForegroundColor = design.color(choice.enabled ? .primary : .textPrimary)
            config.baseBackgroundColor = choice.enabled ? design.color(.primary) : .clear
            config.background.backgroundInsets = .init(top: 3, leading: 0, bottom: 3, trailing: 0)
            config.cornerStyle = .medium
            button.configuration = config
            button.contentHorizontalAlignment = .leading
            button.accessibilityLabel = choice.id.title
            button.accessibilityValue = choice.enabled ? "已开启" : "未开启"
            // 相同标识的 UIAction 会替换旧操作，复用时不会累计监听。
            let action = UIAction(identifier: UIAction.Identifier("list.style")) { [weak self] _ in
                self?.toggle(choice.id)
            }
            button.addAction(action, for: .primaryActionTriggered)
        }

        private func toggle(_ option: Option) {
            var updated = style
            switch option {
            case .layout(let layout): updated.layout = layout
            case .icons: updated.icons.toggle()
            case .separators: updated.separators.toggle()
            case .animation: updated.animates.toggle()
            case .swipe: updated.swipeEnabled.toggle()
            case .fullSwipe: updated.allowsFullSwipe.toggle()
            case .twoFingers: updated.allowsTwoFingers.toggle()
            case .simultaneousRows: updated.allowsSimultaneousRows.toggle()
            }
            apply(updated)
        }

        private func apply(_ updated: ReadingStyle) {
            guard style != updated else { return }
            style = updated
            render()
            onChange(updated)
        }
    }
#endif
