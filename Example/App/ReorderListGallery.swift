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

        private lazy var context = view.hyDesignSource()
        private static let modes = ["gallery.reorder.off", "部分可拖", "全部可拖"]
        private let mode = UISegmentedControl(items: ReorderListGallery.modes)
        private let haptics = UISwitch()
        private let hint = UILabel()
        private var queue: [Track] = []
        private lazy var list = HYListView<Track, UIListContentView>(
            height: { [context] _, _ in
                max(60, ceil(context.snapshot.design.font(HYFont.f17.regular).lineHeight) + 28)
            },
            makeView: { UIListContentView(configuration: .cell()) },
            configure: { [weak self] row, track in self?.bind(row, to: track) })

        override func viewDidLoad() {
            super.viewDidLoad()
            let label = context.label("触觉反馈", HYFont.f17.regular)
            mode.accessibilityIdentifier = "list.reorder.mode"
            haptics.isOn = true
            mode.selectedSegmentIndex = 1
            for control in [mode as UIControl, haptics] {
                control.addTarget(self, action: #selector(updateRules), for: .valueChanged)
            }
            hint.numberOfLines = 0
            list.accessibilityIdentifier = "list.reorder"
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
            context.bind(self) { page, snapshot, _ in
                let design = snapshot.design
                snapshot.apply(to: page.view)
                page.title = snapshot.text("拖动排序")
                page.view.backgroundColor = design.color(.canvas)
                page.view.tintColor = design.color(.primary)
                page.list.backgroundColor = design.color(.background)
                page.haptics.onTintColor = design.color(.primary)
                page.haptics.accessibilityLabel = snapshot.text("触觉反馈")
                page.hint.font = design.font(HYFont.f13.regular, style: .footnote)
                page.hint.adjustsFontForContentSizeCategory = design.fonts.dynamicType
                page.hint.textColor = design.color(.textSecondary)
                page.mode.applyGalleryStyle(snapshot, titles: Self.modes)
                page.refreshPresentation()
            }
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
            } else {
                list.reordering = nil
            }
            refreshPresentation()
        }

        // 不重新提交初始队列或替换排序手势，保留用户已调整的顺序。
        private func refreshPresentation() {
            let keys = [
                "已关闭排序，仍可滚动浏览播放队列。",
                "长按曲目上下拖动，锁定的曲目不能移动或跨过。",
                "长按任意曲目拖动，靠近上下边缘时自动滚动。",
            ]
            hint.text = context.snapshot.text(keys[mode.selectedSegmentIndex])
            list.invalidatePresentation()
        }

        private func bind(_ row: UIListContentView, to track: Track) {
            let locked = isLocked(track)
            let movable = list.reordering != nil && !locked
            let snapshot = context.snapshot
            let design = snapshot.design
            let title = String(format: "%02d    %@", locale: Locale(identifier: snapshot.localization.resolvedLanguage),
                               track.id + 1, snapshot.text(track.title))
            var content = UIListContentConfiguration.cell()
            content.text = title
            content.textProperties.font = design.font(HYFont.f17.regular)
            content.textProperties.adjustsFontForContentSizeCategory = design.fonts.dynamicType
            content.textProperties.numberOfLines = 1
            content.textProperties.color = design.color(locked ? .textSecondary : .textPrimary)
            content.image = UIImage(
                systemName: locked ? "lock.fill" : movable ? "line.3.horizontal" : "music.note")
            content.imageProperties.tintColor = design.color(movable ? .primary : .textSecondary)
            content.imageProperties.reservedLayoutSize = CGSize(width: 24, height: 24)
            row.configuration = content
            row.backgroundColor = design.color(.background)
            row.isAccessibilityElement = true
            row.accessibilityIdentifier = "list.reorder.row.\(track.id)"
            row.accessibilityLabel = title
            row.accessibilityValue = locked ? snapshot.text("已锁定") : nil
            row.accessibilityCustomActions =
                movable
                ? [action(for: track, offset: -1), action(for: track, offset: 1)] : nil
        }

        private func action(for track: Track, offset: Int) -> UIAccessibilityCustomAction {
            UIAccessibilityCustomAction(name: context.snapshot.text(offset < 0 ? "上移" : "下移")) { [weak self] _ in
                guard let self, let index = queue.firstIndex(of: track) else { return false }
                return list.moveItem(from: index, to: index + offset)
            }
        }
    }

    /// 列表使用稳定的行标识，业务只维护按天分组的二维行程。
    final class GroupedReorderListGallery: UIViewController {
        private enum Row: Hashable, Identifiable {
            case day(Int)
            case stop(String)

            var id: Self { self }

            var isHeader: Bool {
                if case .day = self { return true }
                return false
            }
        }

        private let design: HYDesign
        private let status = UILabel()
        private var days: [[String]] = [
            ["老街早市", "城市博物馆", "河畔步道"],
            ["植物园", "山顶观景台", "海边书店"],
            [],
            ["灯塔", "渔港", "日落沙滩", "露天音乐会"],
        ]
        private lazy var list = HYListView<Row, UIListContentView>(
            height: { row, _ in
                let line = UIFont.preferredFont(forTextStyle: row.isHeader ? .headline : .body)
                return max(row.isHeader ? 44 : 60, ceil(line.lineHeight) + 20)
            },
            isPinnedHeader: { $0.isHeader },
            makeView: { UIListContentView(configuration: .cell()) },
            configure: { [weak self] view, row in self?.bind(view, to: row) })

        init(design: HYDesign) {
            self.design = design
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func viewDidLoad() {
            super.viewDidLoad()
            title = "分组拖动排序"
            view.backgroundColor = design.color(.canvas)
            status.font = .preferredFont(forTextStyle: .footnote)
            status.adjustsFontForContentSizeCategory = true
            status.textColor = design.color(.textSecondary)
            status.numberOfLines = 0
            status.text = "长按「植物园」拖到第 1 天，也可以拖到第 3 天的空组。"
            list.accessibilityIdentifier = "list.groupedReorder"
            list.backgroundColor = design.color(.background)
            let area = HYContentArea(in: view)
            for child in [status, list] {
                child.translatesAutoresizingMaskIntoConstraints = false
                view.addSubview(child)
            }
            let width = list.widthAnchor.constraint(equalTo: area.widthAnchor, constant: -32)
            width.priority = .defaultHigh
            NSLayoutConstraint.activate([
                width, list.widthAnchor.constraint(lessThanOrEqualToConstant: 720),
                list.centerXAnchor.constraint(equalTo: area.centerXAnchor),
                status.topAnchor.constraint(equalTo: area.topAnchor, constant: 12),
                status.leadingAnchor.constraint(equalTo: list.leadingAnchor),
                status.trailingAnchor.constraint(equalTo: list.trailingAnchor),
                list.topAnchor.constraint(equalTo: status.bottomAnchor, constant: 12),
                list.bottomAnchor.constraint(equalTo: area.bottomAnchor, constant: -12),
            ])

            list.reordering = .grouped(
                isHeader: { $0.isHeader },
                onMove: { [weak self] source, destination in
                    guard let self else { return }
                    let stop = days[source.section].remove(at: source.row)
                    days[destination.section].insert(stop, at: destination.row)
                    status.text =
                        "\(stop) · 第 \(source.section + 1) 天第 \(source.row + 1) 站 → 第 \(destination.section + 1) 天第 \(destination.row + 1) 站"
                })
            let rows = days.enumerated().flatMap { day, stops in
                [Row.day(day)] + stops.map(Row.stop)
            }
            list.apply(rows)
        }

        private func bind(_ view: UIListContentView, to row: Row) {
            var content = UIListContentConfiguration.cell()
            content.textProperties.numberOfLines = 1
            view.isAccessibilityElement = true
            switch row {
            case .day(let index):
                content.text = "第 \(index + 1) 天"
                content.textProperties.font = .preferredFont(forTextStyle: .headline)
                content.textProperties.color = design.color(.primary)
                view.backgroundColor = design.color(.canvas)
                view.accessibilityTraits = .header
                view.accessibilityCustomActions = nil
            case .stop(let stop):
                content.text = stop
                content.textProperties.color = design.color(.textPrimary)
                content.image = UIImage(systemName: "line.3.horizontal")
                content.imageProperties.tintColor = design.color(.primary)
                view.backgroundColor = design.color(.background)
                view.accessibilityTraits = .staticText
                view.accessibilityCustomActions = [-1, 1].map { step in
                    UIAccessibilityCustomAction(name: step < 0 ? "上移" : "下移") { [weak self] _ in
                        guard let self, let index = list.items.firstIndex(of: row) else {
                            return false
                        }
                        return list.moveItem(from: index, to: index + step)
                    }
                }
            }
            view.configuration = content
            view.accessibilityLabel = content.text
        }
    }
#endif
