#if canImport(HYUIGridView)
    import HYUIGridView
    #if canImport(HYUIListView)
        import HYUIListView
    #endif
    import HYUIKit
    import UIKit

    /// 同一个网格切换列数、组头和内容类型。所有选项由页面持有，组件只负责展示。
    final class GridGallery: UIViewController {
        private struct Entry: Identifiable, Equatable {
            let id: Int
            var isSticker = false
        }

        private let layouts = UISegmentedControl(items: ["", "", ""])
        private let options = UIButton(configuration: .tinted())
        private let status = UILabel()
        private let empty = UILabel()
        private lazy var source = view.hyDesignSource()
        private var grouped = true
        private var stickers = false
        private var data = (1...120).map { Entry(id: $0) }
        private var lastTap: Int?
        private let symbols = [
            "photo.fill", "moon.stars.fill", "cloud.sun.fill", "leaf.fill", "paperplane.fill",
            "sun.max.fill",
        ]
        private let emoji = ["🐳", "🍉", "🧸", "🌱", "🪐", "🦄", "🐈", "🚲", "🥐"]

        private lazy var card = HYGridItem<Entry>(
            makeView: { GridCard() }, prepareForReuse: { $0.icon.image = nil },
            configure: { [weak self] card, item in
                guard let self else { return }
                let design = source.snapshot.design
                card.icon.image = UIImage(systemName: symbols[item.id % symbols.count])
                card.icon.tintColor = design.color(.primary)
                card.title.text = String(format: "%03d", item.id)
                card.title.font = design.font(HYFont.f13.regular)
                card.title.textColor = design.color(.textPrimary)
                card.accessibilityLabel = card.title.text
                card.backgroundColor = design.color(.primary).withAlphaComponent(
                    0.06 + CGFloat(item.id % 6) * 0.03)
                card.alpha = item.id.isMultiple(of: 7) ? 0.45 : 1
            })
        private lazy var sticker = HYGridItem<Entry>(
            makeView: { UILabel() },
            configure: { [weak self] label, item in
                guard let self else { return }
                label.text = emoji[item.id % emoji.count]
                label.font = .preferredFont(forTextStyle: .largeTitle)
                label.textAlignment = .center
                label.adjustsFontSizeToFitWidth = true
                label.minimumScaleFactor = 0.45
                label.alpha = item.id.isMultiple(of: 7) ? 0.45 : 1
            })
        private lazy var grid: HYGridView<Entry, UIView> = {
            let photo = card
            let icon = sticker
            return HYGridView(item: { $0.isSticker ? icon : photo })
        }()

        #if canImport(HYUIListView)
            // 组合只发生在页面。两种容器可以直接交换选择策略、业务 ID 和阅读锚点。
            private lazy var list = HYListView<Entry, UILabel>(
                height: { [weak self] _, _ in max(52, (self?.status.font.lineHeight ?? 0) + 20) },
                makeView: { UILabel() },
                configure: { [weak self] label, item in
                    guard let self else { return }
                    label.font = status.font
                    label.textColor = source.snapshot.design.color(.textPrimary)
                    label.text =
                        "\(item.isSticker ? emoji[item.id % emoji.count] : "▧")    #\(item.id)"
                    label.alpha = item.id.isMultiple(of: 7) ? 0.45 : 1
                })

            private lazy var switcher = UIBarButtonItem(
                image: UIImage(systemName: "list.bullet"), style: .plain,
                target: self, action: #selector(switchView))

            @objc private func switchView() {
                let showList = list.isHidden
                if showList {
                    grid.cancelLoading()
                    list.isHidden = false
                    list.apply(grid.items)
                    list.selection = grid.selection
                    list.setSelectedIDs(grid.selectedIDs)
                    if let anchor = grid.captureAnchor() { list.restoreAnchor(anchor) }
                    grid.isHidden = true
                } else {
                    let anchor = list.captureAnchor()
                    grid.isHidden = false
                    grid.setSelectedIDs(list.selectedIDs)
                    if let anchor { grid.restoreAnchor(anchor) }
                    list.isHidden = true
                }
                layouts.isEnabled = !showList
                options.isEnabled = !showList
                switcher.image = UIImage(systemName: showList ? "square.grid.3x3" : "list.bullet")
                updateStatus()
            }
        #endif

        override func viewDidLoad() {
            super.viewDidLoad()
            for child: UIView in [layouts, options, status, grid] { view.addSubview(child) }
            #if canImport(HYUIListView)
                list.isHidden = true
                list.accessibilityIdentifier = "grid.list"
                list.onSelectionChange = { [weak self] _ in self?.updateStatus() }
                view.addSubview(list)
                navigationItem.rightBarButtonItem = switcher
            #endif
            grid.accessibilityIdentifier = "grid.gallery"
            grid.itemSpacing = 6
            grid.lineSpacing = 6
            grid.pinsSectionHeaders = true
            grid.emptyView = empty
            empty.textAlignment = .center
            empty.numberOfLines = 0
            grid.onSelectionChange = { [weak self] _ in self?.updateStatus() }
            grid.onTap = { [weak self] item in
                self?.lastTap = item.id
                self?.updateStatus()
            }
            grid.pullToRefresh = .init { [weak self] request in self?.load(request, reset: true) }
            grid.loadMore = .init { [weak self] request in self?.load(request, reset: false) }
            layouts.selectedSegmentIndex = 0
            layouts.addTarget(self, action: #selector(changeLayout), for: .valueChanged)
            options.showsMenuAsPrimaryAction = true
            status.adjustsFontSizeToFitWidth = true
            status.minimumScaleFactor = 0.7
            changeLayout()
            enableSelection()
            source.bind(self) { page, snapshot, _ in
                snapshot.apply(to: page.view)
                page.title = "HYGridView"
                page.view.backgroundColor = snapshot.design.color(.background)
                page.view.tintColor = snapshot.design.color(.primary)
                page.status.textColor = snapshot.design.color(.textSecondary)
                page.status.font = snapshot.design.font(HYFont.f15.medium)
                page.empty.text = snapshot.text("暂无内容，下拉重新加载")
                page.empty.textColor = page.status.textColor
                page.empty.font = page.status.font
                for (index, name) in ["自适应", "三列", "四列"].enumerated() {
                    page.layouts.setTitle(snapshot.text(name), forSegmentAt: index)
                }
                page.options.configuration?.image = UIImage(systemName: "slider.horizontal.3")
                page.options.accessibilityLabel = snapshot.text("网格样式")
                #if canImport(HYUIListView)
                    page.switcher.accessibilityLabel = snapshot.text("切换列表与网格")
                    page.list.invalidatePresentation()
                #endif
                page.updateMenu()
                page.display()
                page.grid.invalidatePresentation()
                page.view.setNeedsLayout()
            }
        }

        private func enableSelection() {
            var policy = HYGridSelection<Entry>.multiple(maximumCount: 9)
            policy.canSelect = { !$0.id.isMultiple(of: 7) }
            policy.accessibilityLabel = { String($0.id) }
            grid.selection = policy
        }

        @objc private func changeLayout() {
            switch layouts.selectedSegmentIndex {
            case 1: grid.layout = .columns(3, aspectRatio: 0.8)
            case 2: grid.layout = .columns(4)
            default: grid.layout = .adaptive(minimumWidth: 88)
            }
        }

        private func updateMenu() {
            func option(
                _ title: String, _ enabled: Bool? = nil, _ action: @escaping (GridGallery) -> Void
            ) -> UIAction {
                UIAction(title: source.snapshot.text(title), state: enabled == true ? .on : .off) {
                    [weak self] _ in
                    guard let self else { return }
                    action(self)
                    updateMenu()
                    updateStatus()
                }
            }
            options.menu = UIMenu(children: [
                option("分组", grouped) { page in
                    page.grouped.toggle()
                    page.display()
                },
                option("组头吸顶", grid.pinsSectionHeaders) { $0.grid.pinsSectionHeaders.toggle() },
                option("紧凑间距", grid.itemSpacing == 1) { page in
                    page.grid.itemSpacing = page.grid.itemSpacing == 1 ? 6 : 1
                    page.grid.lineSpacing = page.grid.itemSpacing
                },
                option("表情网格", stickers) { page in
                    page.stickers.toggle()
                    page.display()
                },
                option("多选", grid.selection != nil) { page in
                    if page.grid.selection == nil {
                        page.enableSelection()
                    } else {
                        page.grid.selection = nil
                    }
                },
                option("切换首个可见项") { page in
                    guard let id = page.grid.visibleIDs.first,
                        let index = page.data.firstIndex(where: { $0.id == id })
                    else { return }
                    page.data[index].isSticker.toggle()
                    page.display()
                },
                option("清空或恢复") { page in
                    page.grid.cancelLoading()
                    page.grid.resetLoadMore()
                    page.data = page.data.isEmpty ? (1...120).map { Entry(id: $0) } : []
                    page.display()
                },
            ])
        }

        private func load(_ request: HYGridRefreshRequest, reset: Bool) {
            let work = DispatchWorkItem { [weak self, weak request] in
                guard let self else { return }
                let count = reset ? 120 : data.count + 24
                request?.finish(count >= 240 ? .noMoreData : .success) {
                    if reset { self.data.removeAll() }
                    self.data += ((self.data.count + 1)...count).map { Entry(id: $0) }
                    self.display()
                }
            }
            request.onCancel { work.cancel() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
        }

        private func display() {
            var entries = data
            for index in entries.indices {
                let useSticker = stickers || entries[index].id.isMultiple(of: 5)
                entries[index].isSticker = useSticker != data[index].isSticker
            }
            if grouped {
                let sections = stride(from: 0, to: entries.count, by: 24).map { start in
                    let end = min(entries.count, start + 24)
                    let header = HYGridSupplementary(height: max(40, status.font.lineHeight + 12)) {
                        [weak self] in
                        let label = UILabel()
                        label.font = self?.status.font
                        label.textColor = self?.view.tintColor
                        label.backgroundColor = self?.view.backgroundColor
                        label.text = "\(start + 1) – \(end)"
                        label.accessibilityTraits = .header
                        return label
                    }
                    return HYGridSection(items: Array(entries[start..<end]), header: header)
                }
                grid.apply(sections: sections, preserving: .top, animated: true)
            } else {
                grid.apply(entries, preserving: .top, animated: true)
            }
            updateStatus()
        }

        private func updateStatus() {
            var count = grid.selectedIDs.count
            #if canImport(HYUIListView)
                if !list.isHidden { count = list.selectedIDs.count }
            #endif
            if grid.selection != nil {
                status.text =
                    "\(source.snapshot.text("多选"))  \(count) / 9    ·    \(data.count)"
            } else {
                status.text = lastTap.map { "#\($0)" } ?? "—"
            }
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            let rect = GalleryLayout.content(in: view, maxWidth: 1400)
            let rtl = view.effectiveUserInterfaceLayoutDirection == .rightToLeft
            let button = min(48, rect.width)
            options.frame = CGRect(
                x: rtl ? rect.minX : rect.maxX - button, y: rect.minY, width: button, height: 44)
            layouts.frame = CGRect(
                x: rtl ? options.frame.maxX + 8 : rect.minX, y: rect.minY + 6,
                width: max(0, rect.width - button - 8), height: 32)
            status.frame = CGRect(
                x: rect.minX, y: options.frame.maxY, width: rect.width,
                height: max(36, status.font.lineHeight + 8))
            grid.frame = CGRect(
                x: rect.minX, y: status.frame.maxY, width: rect.width,
                height: max(0, rect.maxY - status.frame.maxY))
            #if canImport(HYUIListView)
                list.frame = grid.frame
            #endif
        }
    }

    private final class GridCard: UIView {
        let icon = UIImageView()
        let title = UILabel()

        override init(frame: CGRect) {
            super.init(frame: frame)
            layer.cornerRadius = 12
            icon.contentMode = .scaleAspectFit
            title.textAlignment = .center
            addSubview(icon)
            addSubview(title)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func layoutSubviews() {
            super.layoutSubviews()
            let height = min(bounds.height * 0.38, title.font.lineHeight + 8)
            let side = max(0, min(bounds.width * 0.48, bounds.height - height - 12))
            icon.frame = CGRect(
                x: bounds.midX - side / 2, y: (bounds.height - height - side) / 2 + 4,
                width: side, height: side)
            title.frame = CGRect(
                x: 0, y: bounds.height - height, width: bounds.width, height: height)
        }
    }
#endif
