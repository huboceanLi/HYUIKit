#if canImport(HYUIListView)
    import HYUIKit
    import HYUIListView
    import UIKit

    /// 同一列表展示两种内容类型，通过保留 ID 的快照更新切换行类型。
    final class MixedListGallery: UIViewController {
        private struct Item: Identifiable, Equatable {
            let id: Int
            var showsImage: Bool
            var selectable: Bool { id % 7 != 0 }
        }

        private lazy var source = view.hyDesignSource()
        private let mode = UISegmentedControl(items: ["", ""])
        private let edit = UISwitch()
        private let status = UILabel()
        private let swap = UIButton(configuration: .plain())
        private var items = (1...120).map { Item(id: $0, showsImage: $0.isMultiple(of: 3)) }

        private lazy var textRow = HYListRow<Item>(
            height: { [weak self] _, _ in
                max(52, ceil(self?.font.lineHeight ?? 0) + 20)
            },
            makeView: { UILabel() },
            prepareForReuse: { label in label.text = nil },
            configure: { [weak self] label, item in
                guard let self else { return }
                label.font = self.font
                label.text = self.title(for: item)
                label.textColor = self.source.snapshot.design.color(
                    item.selectable ? .textPrimary : .textSecondary)
            })

        private lazy var cardRow = HYListRow<Item>(
            height: { [weak self] _, _ in
                max(88, ceil(self?.font.lineHeight ?? 0) + 32)
            },
            makeView: { Card() },
            prepareForReuse: { card in card.picture.image = nil },
            configure: { [weak self] card, item in
                guard let self else { return }
                let design = self.source.snapshot.design
                card.title.font = self.font
                card.title.text = self.title(for: item)
                card.title.textColor = design.color(item.selectable ? .textPrimary : .textSecondary)
                card.picture.image = UIImage(
                    systemName: item.id.isMultiple(of: 2) ? "leaf.fill" : "photo.fill")
                card.backgroundColor = design.color(.canvas)
            })

        private lazy var list: HYListView<Item, UIView> = {
            let text = self.textRow
            let card = self.cardRow
            return HYListView<Item, UIView>(row: { $0.showsImage ? card : text })
        }()

        private var font: UIFont { source.snapshot.design.font(HYFont.f17.regular) }

        override func viewDidLoad() {
            super.viewDidLoad()
            for child: UIView in [mode, edit, status, swap, list] { view.addSubview(child) }
            list.accessibilityIdentifier = "list.mixed"
            mode.selectedSegmentIndex = 1
            mode.addTarget(self, action: #selector(updateMode), for: .valueChanged)
            edit.isOn = true
            edit.addTarget(self, action: #selector(updateMode), for: .valueChanged)
            swap.configuration?.image = UIImage(systemName: "arrow.triangle.2.circlepath")
            swap.addTarget(self, action: #selector(changeType), for: .primaryActionTriggered)
            status.adjustsFontForContentSizeCategory = true
            list.onSelectionChange = { [weak self] _ in self?.updateStatus() }
            list.apply(items)
            updateMode()
            source.bind(self) { page, snapshot, _ in
                snapshot.apply(to: page.view)
                page.view.backgroundColor = snapshot.design.color(.background)
                page.view.tintColor = snapshot.design.color(.primary)
                page.title = snapshot.text("混合列表与多选")
                page.mode.accessibilityLabel = snapshot.text("选择模式")
                page.mode.setTitle(snapshot.text("单选"), forSegmentAt: 0)
                page.mode.setTitle(snapshot.text("多选"), forSegmentAt: 1)
                page.edit.accessibilityLabel = snapshot.text("切换编辑")
                page.edit.onTintColor = page.view.tintColor
                page.swap.accessibilityLabel = snapshot.text("切换行类型")
                page.swap.configuration?.title = snapshot.text("切换行类型")
                page.status.textColor = snapshot.design.color(.textSecondary)
                page.status.font = snapshot.design.font(HYFont.f15.medium)
                page.updateStatus()
                page.list.invalidatePresentation()
            }
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            let area = GalleryLayout.content(in: view)
            let rtl = view.effectiveUserInterfaceLayoutDirection == .rightToLeft
            let editSize = edit.intrinsicContentSize
            let editWidth = min(area.width, editSize.width)
            let controlsHeight = min(area.height, max(44, mode.intrinsicContentSize.height))
            edit.frame = CGRect(
                x: rtl ? area.minX : area.maxX - editWidth,
                y: area.minY + (controlsHeight - editSize.height) / 2, width: editWidth,
                height: editSize.height)
            mode.frame = CGRect(
                x: rtl ? edit.frame.maxX + 12 : area.minX, y: area.minY,
                width: max(0, area.width - editWidth - 12), height: controlsHeight)
            let h = min(
                max(0, area.height - controlsHeight), max(44, ceil(status.font.lineHeight) + 12))
            let width = min(area.width / 2, max(44, swap.intrinsicContentSize.width))
            swap.frame = CGRect(
                x: rtl ? area.minX : area.maxX - width, y: mode.frame.maxY, width: width, height: h)
            status.frame = CGRect(
                x: rtl ? swap.frame.maxX : area.minX, y: mode.frame.maxY, width: area.width - width,
                height: h)
            list.frame = CGRect(
                x: area.minX, y: status.frame.maxY, width: area.width,
                height: max(0, area.maxY - status.frame.maxY))
        }

        private func title(for item: Item) -> String {
            let snapshot = source.snapshot
            let name = snapshot.text(item.showsImage ? "图文卡片" : "普通文本")
            let suffix = item.selectable ? "" : " · " + snapshot.text("不可选")
            return "\(name) \(item.id)\(suffix)"
        }

        @objc private func updateMode() {
            var selection: HYListSelection<Item> =
                mode.selectedSegmentIndex == 0 ? .single : .multiple(maximumCount: 5)
            selection.onlyWhileEditing = true
            selection.canSelect = { $0.selectable }
            selection.accessibilityLabel = { [weak self] item in self?.title(for: item) }
            list.selection = selection
            list.isEditing = edit.isOn
            updateStatus()
        }

        private func updateStatus() {
            let count = String(format: source.snapshot.text("已选 %d 项"), list.selectedIDs.count)
            status.text = mode.selectedSegmentIndex == 1 ? count + " / 5" : count
            view.setNeedsLayout()
        }

        @objc private func changeType() {
            guard let id = list.captureAnchor()?.id,
                let index = items.firstIndex(where: { $0.id == id })
            else { return }
            items[index].showsImage.toggle()
            list.apply(items, preserving: .top)
        }
    }

    private final class Card: UIView {
        let picture = UIImageView()
        let title = UILabel()

        override init(frame: CGRect) {
            super.init(frame: frame)
            picture.contentMode = .scaleAspectFit
            addSubview(picture)
            addSubview(title)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func layoutSubviews() {
            super.layoutSubviews()
            let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
            let side = min(bounds.width / 4, bounds.height, 48)
            picture.frame = CGRect(
                x: rtl ? bounds.width - side : 0, y: bounds.midY - side / 2, width: side,
                height: side)
            title.frame = CGRect(
                x: rtl ? 0 : side + 12, y: 0, width: max(0, bounds.width - side - 12),
                height: bounds.height)
        }
    }
#endif
