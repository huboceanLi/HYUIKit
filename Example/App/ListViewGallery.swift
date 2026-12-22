#if canImport(HYUIListView)
    import HYUIKit
    import HYUIListView
    import Lottie
    import UIKit

    /// 阅读清单与样式面板共用 HYListView。所有数据只属于当前窗口。
    final class ListViewGallery: UIViewController {
        private struct Article: Identifiable, Equatable {
            let id: Int
            let title: String
            let symbol: String
            let detail: String
            var read: Bool
            var muted = false

            // 每五期一辑。按期号分组，筛选或删除后文章仍属于原来的一辑。
            var volume: Int { (id - 1) / 5 + 1 }
        }

        private struct Row: Identifiable, Equatable {
            enum ID: Hashable {
                case header(Int)
                case article(Int)
            }

            enum Content: Equatable {
                case header(volume: Int, count: Int, collapsed: Bool)
                case article(Article, first: Bool, last: Bool)
            }

            // 同一辑的篇数或折叠状态改变时，原位更新组头。
            var id: ID {
                switch content {
                case .header(let volume, _, _): return .header(volume)
                case .article(let article, _, _): return .article(article.id)
                }
            }

            let content: Content
            let style: ReadingStyle
            let height: CGFloat

            var isPinnedHeader: Bool {
                guard case .header = content else { return false }
                return style.pinsHeaders
            }
        }

        private var design: HYDesign
        private var style: ReadingStyle
        private var collapsedVolumes: Set<Int> = []
        private var articles = (1...120).map { ListViewGallery.article($0) }
        private var nextID = 121
        private let filter = UISegmentedControl(items: ["全部", "未读", "已读"])
        private let empty = UILabel()
        private let summary = UILabel()

        private lazy var list = HYListView<Row, ReadingButton>(
            height: { row, _ in row.height },
            isPinnedHeader: { $0.isPinnedHeader },
            swipeActions: { [weak self] row in self?.swipeActions(for: row) },
            makeView: { [weak self] in
                ReadingButton { id in self?.toggle(id) }
            },
            configure: { [weak self] button, row in
                guard let self else { return }
                button.display(row, design: design)
            }
        )

        init(design: HYDesign, layout: ReadingStyle.Layout = .standard, swipeEnabled: Bool = false)
        {
            self.design = design
            style = ReadingStyle(layout: layout, swipeEnabled: swipeEnabled)
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = design.color(.canvas)
            view.tintColor = design.color(.primary)
            navigationItem.rightBarButtonItems = [
                UIBarButtonItem(
                    title: "样式",
                    primaryAction: UIAction { [weak self] _ in
                        self?.showStyles()
                    }),
                UIBarButtonItem(image: UIImage(systemName: "ellipsis.circle"), menu: menu()),
            ]
            navigationItem.rightBarButtonItems?.last?.accessibilityLabel = "清单操作"
            filter.selectedSegmentIndex = 0
            filter.accessibilityLabel = "阅读状态"
            filter.addAction(UIAction { [weak self] _ in self?.refresh() }, for: .valueChanged)
            summary.font = .preferredFont(forTextStyle: .footnote)
            summary.adjustsFontForContentSizeCategory = true
            summary.textColor = design.color(.textSecondary)
            summary.numberOfLines = 2
            empty.numberOfLines = 0
            empty.textAlignment = .center
            empty.textColor = design.color(.textSecondary)
            empty.font = .preferredFont(forTextStyle: .body)
            empty.adjustsFontForContentSizeCategory = true
            list.accessibilityIdentifier = "list.articles"

            view.addSubview(filter)
            view.addSubview(summary)
            view.addSubview(list)
            view.addSubview(empty)
            list.hyDesignSource().bind(self, key: "readingList") { page, snapshot, _ in
                page.design = snapshot.design
                snapshot.apply(to: page.view)
                let design = snapshot.design
                page.view.backgroundColor = design.color(.canvas)
                page.view.tintColor = design.color(.primary)
                page.summary.font = design.font(HYFont.f13.regular, style: .footnote)
                page.empty.font = design.font(HYFont.f17.regular)
                page.summary.textColor = design.color(.textSecondary)
                page.empty.textColor = design.color(.textSecondary)
                page.list.invalidatePresentation()
                page.refresh()
            }
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            let area = GalleryLayout.content(in: view, maxWidth: 760, horizontal: 0, vertical: 0)
            let width = max(0, area.width - 32)
            let x = area.midX - width / 2
            filter.frame = CGRect(
                x: x, y: area.minY + 8, width: width, height: filter.intrinsicContentSize.height)
            let top = min(area.maxY, filter.frame.maxY + 12)
            let height = min((area.maxY - top) / 2, GalleryLayout.height(of: summary, width: width))
            summary.frame = CGRect(x: x, y: top, width: width, height: height)
            let y = min(area.maxY, summary.frame.maxY + 8)
            list.frame = CGRect(x: area.minX, y: y, width: area.width, height: area.maxY - y)
            empty.frame = CGRect(x: x, y: y, width: width, height: list.bounds.height)
        }

        override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
            super.traitCollectionDidChange(previousTraitCollection)
            if isViewLoaded,
                previousTraitCollection?.preferredContentSizeCategory
                    != traitCollection.preferredContentSizeCategory
            {
                refresh()
            }
        }

        private func showStyles() {
            let sheet = ListStyleController(style: style, design: design) { [weak self] updated in
                guard let self else { return }
                let changesGrouping =
                    (self.style.layout == .grouped) != (updated.layout == .grouped)
                self.style = updated
                self.refresh()
                if changesGrouping { self.scrollToFirstRow() }
            }
            let navigation = UINavigationController(rootViewController: sheet)
            navigation.modalPresentationStyle = .formSheet
            navigation.view.tintColor = design.color(.primary)
            if let presentation = navigation.sheetPresentationController {
                presentation.detents = [.medium(), .large()]
                presentation.prefersGrabberVisible = true
            }
            present(navigation, animated: true)
        }

        private func refresh(animated: Bool = false) {
            let selected = filter.selectedSegmentIndex
            let visible = articles.filter { selected == 0 || $0.read == (selected == 2) }
            let grouped = style.layout == .grouped
            title = grouped ? "分组列表" : "阅读清单"
            list.swipeTouchPolicy = HYListSwipeTouchPolicy(
                touchesPerRow: style.allowsTwoFingers ? 1...2 : 1...1,
                allowsSimultaneousRows: style.allowsSimultaneousRows)
            list.apply(rows(for: visible), animated: animated && style.animates)
            var hint = grouped ? "点按组头展开或收起" : "点按切换已读状态"
            if style.swipeEnabled {
                let rtl = list.effectiveUserInterfaceLayoutDirection == .rightToLeft
                hint = rtl ? "左滑切换已读，右滑静音或删除" : "右滑切换已读，左滑静音或删除"
            }
            summary.text = "\(visible.count) 篇  ·  \(style.layout.title)  ·  \(hint)"
            empty.text = articles.isEmpty ? "清单为空，请从右上角添加文章" : (selected == 1 ? "已全部读完" : "还没有已读文章")
            empty.isHidden = !visible.isEmpty
            view.setNeedsLayout()
        }

        private func rows(for visible: [Article]) -> [Row] {
            let height = style.rowHeight(design: design)
            guard style.layout == .grouped else {
                return visible.map {
                    Row(
                        content: .article($0, first: false, last: false), style: style,
                        height: height)
                }
            }

            let font = design.font(HYFont.f17.semibold, style: .headline)
            let headerHeight = max(48, ceil(font.lineHeight) + 24)
            var rows: [Row] = []
            var groups = Dictionary(grouping: visible, by: \.volume)
            // 按第一篇出现的顺序取出整组，保证新插入的文章所在分组排在最前。
            for article in visible {
                let volume = article.volume
                guard let group = groups.removeValue(forKey: volume) else { continue }
                let collapsed = collapsedVolumes.contains(volume)
                let header = Row.Content.header(
                    volume: volume, count: group.count, collapsed: collapsed)
                rows.append(Row(content: header, style: style, height: headerHeight))
                guard !collapsed else { continue }

                for (index, item) in group.enumerated() {
                    let content = Row.Content.article(
                        item, first: index == 0, last: index == group.count - 1)
                    rows.append(Row(content: content, style: style, height: height))
                }
            }
            return rows
        }

        private func scrollToFirstRow(animated: Bool = false) {
            guard let first = list.items.first else { return }
            list.scrollToItem(id: first.id, animated: animated)
        }

        private func toggle(_ id: Row.ID) {
            switch id {
            case .header(let volume):
                if collapsedVolumes.contains(volume) {
                    collapsedVolumes.remove(volume)
                } else {
                    collapsedVolumes.insert(volume)
                }
            case .article(let id):
                guard let index = articles.firstIndex(where: { $0.id == id }) else { return }
                articles[index].read.toggle()
            }
            refresh(animated: true)
        }

        private func swipeActions(for row: Row) -> HYListSwipeActions? {
            guard row.style.swipeEnabled, case .article(let article, _, _) = row.content else {
                return nil
            }
            let id = article.id
            let read = HYListSwipeAction(
                title: article.read ? "标为未读" : "标为已读",
                image: UIImage(systemName: article.read ? "envelope" : "envelope.open"),
                width: 96
            ) { [weak self] in
                self?.toggle(.article(id))
            }
            let mute = HYListSwipeAction(
                title: article.muted ? "取消静音" : "静音",
                backgroundColor: .systemOrange, width: 96,
                makeContentView: { MuteContent(muted: article.muted) },
                handler: { [weak self] in
                    guard let self, let index = self.articles.firstIndex(where: { $0.id == id })
                    else {
                        return
                    }
                    self.articles[index].muted.toggle()
                    self.refresh()
                })
            let remove = HYListSwipeAction(
                title: "删除", image: UIImage(systemName: "trash"), backgroundColor: .systemRed
            ) { [weak self] in
                self?.articles.removeAll { $0.id == id }
                self?.refresh(animated: true)
            }
            // 两侧的第一个操作都可逆。删除始终需要点按按钮。
            return HYListSwipeActions(
                leading: [read], trailing: [mute, remove],
                allowsFullSwipe: row.style.allowsFullSwipe)
        }

        private func menu() -> UIMenu {
            UIMenu(children: [
                UIAction(title: "插入一篇", image: UIImage(systemName: "plus")) { [weak self] _ in
                    guard let self else { return }
                    let id = self.nextID
                    self.nextID += 1
                    let article = Self.article(id, read: false)
                    self.articles.insert(article, at: 0)
                    self.collapsedVolumes.remove(article.volume)
                    self.filter.selectedSegmentIndex = 0
                    self.refresh(animated: true)
                    self.scrollToFirstRow(animated: self.style.animates)
                },
                UIAction(title: "移除已读", image: UIImage(systemName: "trash")) { [weak self] _ in
                    self?.articles.removeAll(where: { $0.read })
                    self?.refresh(animated: true)
                },
                UIAction(title: "跳到末尾", image: UIImage(systemName: "arrow.down.to.line")) {
                    [weak self] _ in
                    guard let self, let last = self.list.items.last else { return }
                    self.list.scrollToItem(id: last.id, animated: self.style.animates)
                },
                UIAction(title: "恢复示例数据", image: UIImage(systemName: "arrow.counterclockwise")) {
                    [weak self] _ in
                    guard let self else { return }
                    self.articles = (1...120).map { Self.article($0) }
                    self.nextID = 121
                    self.collapsedVolumes.removeAll()
                    self.filter.selectedSegmentIndex = 0
                    self.refresh()
                    self.scrollToFirstRow()
                },
            ])
        }

        private static func article(_ id: Int, read: Bool? = nil) -> Article {
            let topics = [
                ("透过窗户看城市", "building.2", "建筑"),
                ("从清晨出发的骑行路线", "bicycle", "户外"),
                ("给夜空拍一张照片", "moon.stars", "摄影"),
                ("唱片里的雨声", "headphones", "音乐"),
                ("一杯咖啡的风味地图", "cup.and.saucer", "生活"),
                ("在小屏幕上排好一段文字", "textformat", "设计"),
                ("海岸线上的灯塔", "sunset", "旅行"),
                ("记录四季的植物手册", "leaf", "自然"),
            ]
            let topic = topics[(id - 1) % topics.count]
            return Article(
                id: id, title: topic.0, symbol: topic.1,
                detail: "\(topic.2)  ·  第 \(id) 期  ·  \(3 + id % 9) 分钟",
                read: read ?? id.isMultiple(of: 4))
        }

        /// 业务侧将手势进度映射到动画帧，列表只需要拿到一个普通视图。
        private final class MuteContent: UIView, HYListSwipeActionContent {
            private static let animation = LottieAnimation.named("toast_mute", bundle: .main)
            private let icon: UIView
            private let label = UILabel()

            init(muted: Bool) {
                if !muted, !UIAccessibility.isReduceMotionEnabled, let animation = Self.animation {
                    icon = LottieAnimationView(animation: animation)
                } else {
                    icon = UIImageView(image: UIImage(systemName: muted ? "bell" : "bell.slash"))
                }
                super.init(frame: .zero)
                icon.tintColor = .white
                icon.contentMode = .scaleAspectFit
                label.text = muted ? "取消静音" : "静音"
                label.font = .preferredFont(forTextStyle: .subheadline)
                label.adjustsFontForContentSizeCategory = true
                label.textColor = .white
                label.textAlignment = .center
                addSubview(icon)
                addSubview(label)
            }

            @available(*, unavailable)
            required init?(coder: NSCoder) { fatalError() }

            override func layoutSubviews() {
                super.layoutSubviews()
                let height = min(bounds.height, ceil(label.font.lineHeight))
                let side = min(32, bounds.height - height - 4)
                icon.isHidden = side < 20
                let top = icon.isHidden ? 0 : side
                let y = (bounds.height - top - height) / 2
                icon.frame = CGRect(x: bounds.midX - top / 2, y: y, width: top, height: top)
                label.frame = CGRect(x: 0, y: y + top, width: bounds.width, height: height)
            }

            func updateRevealProgress(_ progress: CGFloat) {
                (icon as? LottieAnimationView)?.currentProgress = progress
            }
        }

        /// 点击只读取当前绑定的 ID。复用或调整样式不会增加事件监听。
        private final class ReadingButton: UIButton {
            private let icon = UIImageView()
            private let headline = UILabel()
            private let detail = UILabel()
            private let mark = UIImageView()
            private let card = UIView()
            private let separator = UIView()
            private var rowID: Row.ID?
            private var inset: CGFloat = 0
            private var verticalInset: CGFloat = 0

            init(onTap: @escaping (Row.ID) -> Void) {
                super.init(frame: .zero)
                isPointerInteractionEnabled = true
                headline.font = .preferredFont(forTextStyle: .headline)
                detail.font = .preferredFont(forTextStyle: .subheadline)
                headline.adjustsFontForContentSizeCategory = true
                detail.adjustsFontForContentSizeCategory = true
                icon.contentMode = .scaleAspectFit
                mark.contentMode = .scaleAspectFit
                for child in [icon, headline, detail, mark] { card.addSubview(child) }
                card.isUserInteractionEnabled = false
                card.layer.cornerCurve = .continuous
                addSubview(card)
                separator.backgroundColor = .separator
                separator.isUserInteractionEnabled = false
                addSubview(separator)
                addAction(
                    UIAction { [weak self] _ in
                        if let id = self?.rowID { onTap(id) }
                    }, for: .primaryActionTriggered)
            }

            @available(*, unavailable)
            required init?(coder: NSCoder) { fatalError() }

            override var isHighlighted: Bool {
                didSet { card.alpha = isHighlighted ? 0.55 : 1 }
            }

            override func layoutSubviews() {
                super.layoutSubviews()
                card.frame = bounds.insetBy(
                    dx: min(inset, bounds.width / 2), dy: min(verticalInset, bounds.height / 2))
                let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
                let content = card.bounds.insetBy(dx: min(16, card.bounds.width / 2), dy: 0)
                let side = min(24, content.width / 3, content.height)
                let iconX = rtl ? content.maxX - side : content.minX
                let markX = rtl ? content.minX : content.maxX - side
                let imageY = content.midY - side / 2
                icon.frame = CGRect(x: iconX, y: imageY, width: side, height: side)
                mark.frame = CGRect(x: markX, y: imageY, width: side, height: side)

                let leading = icon.isHidden ? 0 : side + 14
                let trailing = side + 14
                let x = content.minX + (rtl ? trailing : leading)
                let width = max(0, content.width - leading - trailing)
                let titleHeight = ceil(headline.font.lineHeight)
                let detailHeight = detail.isHidden ? 0 : ceil(detail.font.lineHeight)
                let gap: CGFloat = detail.isHidden ? 0 : 4
                let y = floor((content.height - titleHeight - gap - detailHeight) / 2)
                headline.frame = CGRect(x: x, y: y, width: width, height: titleHeight)
                detail.frame = CGRect(
                    x: x, y: headline.frame.maxY + gap, width: width, height: detailHeight)
                let pixel = 1 / max(1, traitCollection.displayScale)
                let margin = inset + 16
                separator.frame = CGRect(
                    x: margin, y: bounds.maxY - pixel, width: max(0, bounds.width - 2 * margin),
                    height: pixel)
            }

            func display(_ row: Row, design: HYDesign) {
                headline.font = design.font(HYFont.f17.semibold, style: .headline)
                detail.font = design.font(HYFont.f15.regular, style: .subheadline)
                rowID = row.id
                backgroundColor = row.isPinnedHeader ? design.color(.canvas) : .clear
                verticalInset = 0
                inset = 0
                switch row.content {
                case .header(let volume, let count, let collapsed):
                    card.backgroundColor = .clear
                    icon.isHidden = true
                    detail.isHidden = true
                    separator.isHidden = true
                    headline.text = "第 \(volume) 辑  ·  \(count) 篇"
                    headline.textColor = design.color(.textPrimary)
                    mark.image = UIImage(systemName: collapsed ? "chevron.forward" : "chevron.down")
                    mark.tintColor = design.color(.primary)
                    accessibilityTraits.insert(.header)
                    accessibilityLabel = headline.text
                    accessibilityValue = collapsed ? "已收起" : "已展开"
                    accessibilityHint = collapsed ? "展开本辑" : "收起本辑"
                case .article(let item, let first, let last):
                    displayArticle(item, style: row.style, first: first, last: last, design: design)
                }
                setNeedsLayout()
            }

            private func displayArticle(
                _ item: Article, style: ReadingStyle, first: Bool, last: Bool, design: HYDesign
            ) {
                let isCard = style.layout == .cards
                inset = isCard || style.layout == .grouped ? 16 : 0
                verticalInset = isCard ? 5 : 0
                // 单行分组同时拥有上下圆角。中间行上下相连，只在组内显示分隔线。
                var corners: CACornerMask = []
                if first || isCard {
                    corners.formUnion([.layerMinXMinYCorner, .layerMaxXMinYCorner])
                }
                if last || isCard {
                    corners.formUnion([.layerMinXMaxYCorner, .layerMaxXMaxYCorner])
                }
                card.layer.maskedCorners = corners
                card.backgroundColor = design.color(.background)
                card.layer.cornerRadius = inset
                separator.isHidden = isCard || last || !style.separators
                icon.image = UIImage(systemName: item.symbol) ?? UIImage(systemName: "book")
                icon.tintColor = design.color(.primary)
                icon.isHidden = !style.icons
                headline.text =
                    item.muted && style.layout == .compact ? "已静音 · " + item.title : item.title
                headline.textColor = design.color(item.read ? .textSecondary : .textPrimary)
                detail.text = item.muted ? "已静音  ·  " + item.detail : item.detail
                detail.isHidden = style.layout == .compact
                detail.textColor = design.color(.textSecondary)
                mark.image = UIImage(systemName: item.read ? "checkmark.circle.fill" : "circle")
                mark.tintColor = item.read ? design.color(.primary) : .tertiaryLabel
                accessibilityTraits.remove(.header)
                accessibilityLabel = item.title + "，" + item.detail
                accessibilityValue = item.read ? "已读" : "未读"
                if item.muted { accessibilityValue = (accessibilityValue ?? "") + "，已静音" }
                accessibilityHint = item.read ? "标为未读" : "标为已读"
            }
        }
    }
#endif
