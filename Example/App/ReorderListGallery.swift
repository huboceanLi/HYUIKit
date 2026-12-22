#if canImport(HYUIListView)
    import HYUIKit
    import HYUIListView
    import UIKit

    /// 用播放队列演示部分曲目固定、长距离拖动与读屏排序。
    final class ReorderListGallery: UIViewController {
        private struct Track: Identifiable, Equatable {
            let id: Int
            let title: String
        }

        private let design: HYDesign
        private let mode = UISegmentedControl(items: ["关闭", "部分可拖", "全部可拖"])
        private let haptics = UISwitch()
        private let hint = UILabel()
        private var queue: [Track] = []
        private lazy var list = HYListView<Track, UIListContentView>(
            height: { _, _ in
                max(60, ceil(UIFont.preferredFont(forTextStyle: .body).lineHeight) + 28)
            },
            makeView: { UIListContentView(configuration: .cell()) },
            configure: { [weak self] row, track in self?.bind(row, to: track) })

        init(design: HYDesign) {
            self.design = design
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func viewDidLoad() {
            super.viewDidLoad()
            title = "拖动排序"
            view.backgroundColor = design.color(.canvas)
            view.tintColor = design.color(.primary)
            let label = UILabel()
            label.text = "触觉反馈"
            label.font = .preferredFont(forTextStyle: .body)
            label.adjustsFontForContentSizeCategory = true
            label.textColor = design.color(.textPrimary)
            haptics.accessibilityLabel = label.text
            haptics.isOn = true
            mode.selectedSegmentIndex = 1
            for control in [mode as UIControl, haptics] {
                control.addTarget(self, action: #selector(updateRules), for: .valueChanged)
            }
            hint.numberOfLines = 0
            hint.font = .preferredFont(forTextStyle: .footnote)
            hint.adjustsFontForContentSizeCategory = true
            hint.textColor = design.color(.textSecondary)
            list.accessibilityIdentifier = "list.reorder"
            list.backgroundColor = design.color(.background)
            list.clipsToBounds = true
            list.layer.cornerRadius = 16

            let feedback = UIStackView(arrangedSubviews: [label, haptics])
            feedback.alignment = .center
            let stack = UIStackView(arrangedSubviews: [mode, feedback, hint, list])
            stack.axis = .vertical
            stack.spacing = 12
            stack.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(stack)
            let area = HYContentArea(in: view)
            let width = stack.widthAnchor.constraint(equalTo: area.widthAnchor, constant: -32)
            width.priority = .defaultHigh
            NSLayoutConstraint.activate([
                width, stack.widthAnchor.constraint(lessThanOrEqualToConstant: 720),
                stack.centerXAnchor.constraint(equalTo: area.centerXAnchor),
                stack.topAnchor.constraint(equalTo: area.topAnchor, constant: 12),
                stack.bottomAnchor.constraint(equalTo: area.bottomAnchor, constant: -12),
            ])

            let titles = ["沿岸公路", "旧车站", "雨后街角", "晚风", "过隧道", "日落之前", "灯塔", "回程"]
            queue = (0..<32).map { Track(id: $0, title: titles[$0 % titles.count]) }
            list.apply(queue)
            updateRules()
        }

        private func isLocked(_ track: Track) -> Bool {
            mode.selectedSegmentIndex == 1 && track.id % 8 == 4
        }

        @objc private func updateRules() {
            let enabled = mode.selectedSegmentIndex != 0
            haptics.isEnabled = enabled
            if enabled {
                list.reordering = .init(
                    canMove: { [weak self] in self?.isLocked($0) == false },
                    hapticsEnabled: haptics.isOn,
                    onMove: { [weak self] order in self?.queue = order })
                hint.text =
                    mode.selectedSegmentIndex == 1
                    ? "长按曲目上下拖动，锁定的曲目不能移动或跨过。"
                    : "长按任意曲目拖动，靠近上下边缘时自动滚动。"
            } else {
                list.reordering = nil
                hint.text = "已关闭排序，仍可滚动浏览播放队列。"
            }
            list.invalidatePresentation()
        }

        private func bind(_ row: UIListContentView, to track: Track) {
            let locked = isLocked(track)
            let movable = list.reordering != nil && !locked
            let title = String(format: "%02d    %@", track.id + 1, track.title)
            var content = UIListContentConfiguration.cell()
            content.text = title
            content.textProperties.numberOfLines = 1
            content.textProperties.color = design.color(locked ? .textSecondary : .textPrimary)
            content.image = UIImage(
                systemName: locked ? "lock.fill" : movable ? "line.3.horizontal" : "music.note")
            content.imageProperties.tintColor = design.color(movable ? .primary : .textSecondary)
            content.imageProperties.reservedLayoutSize = CGSize(width: 24, height: 24)
            row.configuration = content
            row.backgroundColor = design.color(.background)
            row.isAccessibilityElement = true
            row.accessibilityLabel = title
            row.accessibilityValue = locked ? "已锁定" : nil
            row.accessibilityCustomActions =
                movable
                ? [action(for: track, offset: -1), action(for: track, offset: 1)] : nil
        }

        private func action(for track: Track, offset: Int) -> UIAccessibilityCustomAction {
            UIAccessibilityCustomAction(name: offset < 0 ? "上移" : "下移") { [weak self] _ in
                guard let self, let index = queue.firstIndex(of: track) else { return false }
                return list.moveItem(from: index, to: index + offset)
            }
        }
    }
#endif
