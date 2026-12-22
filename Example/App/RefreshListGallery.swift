#if canImport(HYUIListView)
    import HYUIKit
    import HYUIListView
    import UIKit

    /// 首屏使用骨架，刷新使用默认指示器，分页使用自定义进度视图。
    final class RefreshListGallery: UIViewController {
        private struct Row: Identifiable, Equatable {
            let id: Int
            let version: Int
        }

        private lazy var context = view.hyDesignSource()
        private let status = UILabel()
        private let refresh = UIButton(configuration: .tinted())
        private let more = UIButton(configuration: .tinted())
        private let options = UIButton(configuration: .plain())
        private let emptyPage = RefreshEmptyView()
        private var message = "下拉刷新，上拉加载。共三页。"
        private var version = 1
        private var failNext = false
        private var simulateLateResponse = false
        private var initialLoad: Task<Void, Never>?
        private let pageSize = 16
        private var rowHeight: CGFloat = 54
        private lazy var list = HYListView<Row, UIListContentView>(
            height: { [weak self] _, _ in self?.rowHeight ?? 54 },
            makeView: { UIListContentView(configuration: .cell()) },
            configure: { [weak self] view, row in self?.bind(view, row: row) })

        override func viewDidLoad() {
            super.viewDidLoad()
            refresh.addAction(
                UIAction { [weak self] _ in self?.list.beginRefreshing() }, for: .touchUpInside)
            more.addAction(
                UIAction { [weak self] _ in self?.list.beginLoadingMore() }, for: .touchUpInside)
            options.configuration?.image = UIImage(systemName: "ellipsis.circle")
            options.showsMenuAsPrimaryAction = true
            refresh.accessibilityIdentifier = "list.refresh.reload"
            more.accessibilityIdentifier = "list.refresh.more"
            status.numberOfLines = 0
            status.textAlignment = .center
            list.accessibilityIdentifier = "list.refresh"
            list.clipsToBounds = true
            list.layer.cornerRadius = 16
            view.addSubview(refresh)
            view.addSubview(more)
            view.addSubview(options)
            view.addSubview(status)
            view.addSubview(list)

            emptyPage.reload.addAction(
                UIAction { [weak self] _ in self?.list.beginRefreshing() },
                for: .primaryActionTriggered)
            list.emptyView = emptyPage
            list.pullToRefresh = .init { [weak self] request in
                self?.load(request, firstPage: true)
            }
            list.loadMore = .init(
                threshold: 48, height: 48,
                makeIndicator: { RefreshProgressView() },
                action: { [weak self] request in self?.load(request, firstPage: false) })
            context.bind(self) { page, snapshot, _ in
                snapshot.apply(to: page.view)
                let design = snapshot.design
                page.title = snapshot.text("上下拉加载")
                page.view.backgroundColor = design.color(.canvas)
                page.view.tintColor = design.color(.primary)
                page.list.backgroundColor = design.color(.background)
                page.refresh.configuration?.title = snapshot.text("刷新")
                page.more.configuration?.title = snapshot.text("加载更多")
                page.options.accessibilityLabel = snapshot.text("加载选项")
                page.emptyPage.title.text = snapshot.text("暂无内容")
                page.emptyPage.title.textColor = design.color(.textSecondary)
                page.emptyPage.title.font = design.font(HYFont.f17.regular, style: .body)
                page.emptyPage.title.adjustsFontForContentSizeCategory = design.fonts.dynamicType
                page.emptyPage.reload.configuration?.title = snapshot.text("刷新")
                page.emptyPage.setNeedsLayout()
                page.status.textColor = design.color(.textSecondary)
                page.status.font = design.font(HYFont.f13.regular, style: .footnote)
                page.status.adjustsFontForContentSizeCategory = design.fonts.dynamicType
                page.rowHeight = max(54, ceil(design.font(HYFont.f17.regular).lineHeight) + 28)
                page.list.skeleton = .avatarAndText(
                    rowHeight: page.rowHeight, avatarSize: 24, lines: 1)
                page.updateControls()
                page.list.invalidatePresentation()
            }
            startInitialLoad()
        }

        /// 旋转、分屏和窗口缩放时，按当前可用区域重排，保留同一个列表实例。
        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            let content = GalleryLayout.content(in: view)
            let x = content.minX
            let width = content.width
            let bottom = content.maxY
            layoutActions(in: content)

            let statusY = min(bottom, refresh.frame.maxY + 12)
            let limit = CGSize(width: width, height: max(0, bottom - statusY) / 2)
            let height = min(limit.height, ceil(status.sizeThatFits(limit).height))
            status.frame = CGRect(x: x, y: statusY, width: width, height: height)
            let listY = min(bottom, status.frame.maxY + 12)
            list.frame = CGRect(x: x, y: listY, width: width, height: bottom - listY)
        }

        private func layoutActions(in content: CGRect) {
            let gap = min(8, content.width / 5)
            let menuWidth = min(44, content.width / 3)
            let width = (content.width - menuWidth - 2 * gap) / 2
            let limit = CGSize(width: width, height: .greatestFiniteMagnitude)
            let height = max(
                44, refresh.sizeThatFits(limit).height, more.sizeThatFits(limit).height)
            let rtl = view.effectiveUserInterfaceLayoutDirection == .rightToLeft
            func frame(leading: CGFloat, width: CGFloat) -> CGRect {
                let x = rtl ? content.maxX - leading - width : content.minX + leading
                return CGRect(
                    x: x, y: content.minY, width: width, height: min(height, content.height))
            }
            refresh.frame = frame(leading: 0, width: width)
            more.frame = frame(leading: width + gap, width: width)
            options.frame = frame(leading: content.width - menuWidth, width: menuWidth)
        }

        private func rows(count: Int) -> [Row] {
            (0..<count).map { Row(id: $0, version: version) }
        }

        private func bind(_ view: UIListContentView, row: Row) {
            let snapshot = context.snapshot
            var cell = UIListContentConfiguration.cell()
            cell.text = String(format: snapshot.text("第 %d 条 · 版本 %d"), row.id + 1, row.version)
            cell.textProperties.font = snapshot.design.font(HYFont.f17.regular)
            cell.textProperties.color = snapshot.design.color(.textPrimary)
            cell.textProperties.adjustsFontForContentSizeCategory =
                snapshot.design.fonts.dynamicType
            cell.textProperties.numberOfLines = 1
            cell.image = UIImage(systemName: "\(row.id / pageSize + 1).circle.fill")
            view.configuration = cell
        }

        private func updateControls() {
            let snapshot = context.snapshot
            refresh.isEnabled = !list.isRefreshing && !list.isShowingSkeleton
            emptyPage.reload.isEnabled = refresh.isEnabled
            more.isEnabled = refresh.isEnabled && !list.isLoadingMore && !list.hasNoMoreData
            status.text = snapshot.text(message)
            view.setNeedsLayout()
            let preload = list.loadMorePreloadDistance != nil
            options.menu = UIMenu(children: [
                UIAction(title: snapshot.text("模拟首屏加载")) { [weak self] _ in
                    self?.startInitialLoad()
                },
                UIAction(title: snapshot.text("提前加载"), state: preload ? .on : .off) {
                    [weak self] _ in
                    self?.list.loadMorePreloadDistance = preload ? nil : 160
                    self?.updateControls()
                },
                UIAction(title: snapshot.text("下一次失败"), state: failNext ? .on : .off) {
                    [weak self] _ in
                    self?.failNext.toggle()
                    self?.updateControls()
                },
                UIAction(title: snapshot.text("模拟旧分页晚到")) { [weak self] _ in
                    self?.simulateLatePage()
                },
                UIAction(title: snapshot.text("短列表")) { [weak self] _ in self?.reset(count: 2) },
                UIAction(title: snapshot.text("空列表")) { [weak self] _ in self?.reset(count: 0) },
                UIAction(
                    title: snapshot.text("空页面跟随上下拉"),
                    state: list.emptyViewFollowsPull ? .on : .off
                ) { [weak self] _ in
                    self?.list.emptyViewFollowsPull.toggle()
                    self?.updateControls()
                },
                UIAction(title: snapshot.text("取消加载")) { [weak self] _ in
                    guard let self else { return }
                    if self.list.isShowingSkeleton {
                        self.initialLoad?.cancel()
                        self.list.hideSkeleton()
                        self.message = "已取消加载"
                        self.updateControls()
                    } else {
                        self.list.cancelLoading()
                    }
                },
            ])
        }

        private func startInitialLoad() {
            initialLoad?.cancel()
            list.cancelLoading()
            list.resetLoadMore()
            // 模拟进入全新列表。真实刷新保留已有内容，不清空快照。
            list.apply([])
            list.showSkeleton()
            let shouldFail = failNext
            failNext = false
            message = "正在加载…"
            updateControls()
            initialLoad = Task { [weak self] in
                do {
                    try await Task.sleep(nanoseconds: 1_500_000_000)
                } catch { return }
                guard let self, !Task.isCancelled else { return }
                if shouldFail {
                    self.list.hideSkeleton()
                    self.message = "加载失败，可再次尝试。"
                } else {
                    self.list.apply(self.rows(count: self.pageSize))
                    self.message = "下拉刷新，上拉加载。共三页。"
                }
                self.updateControls()
            }
        }

        private func reset(count: Int) {
            initialLoad?.cancel()
            list.cancelLoading()
            list.resetLoadMore()
            failNext = false
            list.apply(rows(count: count))
            message = "下拉刷新，上拉加载。共三页。"
            updateControls()
        }

        private func load(_ request: HYListRefreshRequest, firstPage: Bool) {
            let ignoreCancellation = simulateLateResponse && !firstPage
            let shouldFail = failNext
            failNext = false
            message = firstPage ? "正在刷新…" : "正在加载下一页…"
            updateControls()
            let count = firstPage ? pageSize : min(list.items.count + pageSize, pageSize * 3)
            let lastPage = count == pageSize * 3
            let success: HYListRefreshResult = lastPage ? .noMoreData : .success
            let result: HYListRefreshResult = shouldFail ? .failure : success
            let task = Task { [weak self] in
                do {
                    try await Task.sleep(nanoseconds: firstPage ? 800_000_000 : 1_600_000_000)
                } catch { return }
                guard let self else { return }
                request.finish(result) {
                    if shouldFail {
                        self.message = "加载失败，可再次尝试。"
                    } else {
                        if firstPage { self.version += 1 }
                        self.list.apply(self.rows(count: count))
                        self.message = lastPage ? "已到末页，下拉可重新加载。" : "加载成功"
                    }
                    self.updateControls()
                }
            }
            request.onCancel { [weak self] in
                // 专门模拟不支持取消的服务。旧结果即使返回，finish 也不会执行数据写入。
                if !ignoreCancellation { task.cancel() }
                self?.message = "已取消加载"
                self?.updateControls()
            }
        }

        private func simulateLatePage() {
            reset(count: pageSize)
            simulateLateResponse = true
            list.beginLoadingMore()
            simulateLateResponse = false
            list.beginRefreshing()
        }
    }

    /// 自定义空页面保留独立的刷新按钮，按钮上也可以起手滚动列表。
    private final class RefreshEmptyView: UIView {
        let title = UILabel()
        let reload = UIButton(configuration: .tinted())
        private let icon = UIImageView(image: UIImage(systemName: "tray"))

        override init(frame: CGRect) {
            super.init(frame: frame)
            icon.contentMode = .scaleAspectFit
            icon.tintColor = .tertiaryLabel
            title.textAlignment = .center
            title.numberOfLines = 0
            reload.configuration?.image = UIImage(systemName: "arrow.clockwise")
            reload.configuration?.imagePadding = 6
            reload.accessibilityIdentifier = "list.refresh.empty.reload"
            addSubview(icon)
            addSubview(title)
            addSubview(reload)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        /// 矮窗口优先保留按钮，再按剩余空间显示标题和图标。
        override func layoutSubviews() {
            super.layoutSubviews()
            let width = max(0, bounds.width - 24)
            let limit = CGSize(width: width, height: .greatestFiniteMagnitude)
            let buttonSize = reload.sizeThatFits(limit)
            let buttonHeight = min(bounds.height, max(44, buttonSize.height))
            let buttonWidth = min(width, max(88, buttonSize.width))
            let titleHeight = ceil(title.sizeThatFits(limit).height)
            let available = bounds.height - buttonHeight
            title.isHidden = available < titleHeight + 12
            icon.isHidden = available < titleHeight + 68
            let titleSpace = title.isHidden ? 0 : titleHeight + 12
            let iconSpace: CGFloat = icon.isHidden ? 0 : 56
            let top = (available - titleSpace - iconSpace) / 2
            icon.frame = CGRect(x: bounds.midX - 22, y: top, width: 44, height: 44)
            title.frame = CGRect(x: 12, y: top + iconSpace, width: width, height: titleHeight)
            reload.frame = CGRect(
                x: bounds.midX - buttonWidth / 2, y: top + iconSpace + titleSpace,
                width: buttonWidth, height: buttonHeight)
        }
    }

    /// 只从组件接收进度和状态。动画、文案或第三方视图都可由业务在这一层实现。
    private final class RefreshProgressView: UIView, HYListRefreshIndicator {
        private let progress = UIProgressView(progressViewStyle: .default)
        private let label = UILabel()
        private var key: String?

        override init(frame: CGRect) {
            super.init(frame: frame)
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.backgroundColor = .secondarySystemBackground
            label.layer.cornerRadius = 14
            label.clipsToBounds = true
            addSubview(label)
            addSubview(progress)
            hyDesignSource().bind(self) { view, snapshot, _ in
                view.label.font = snapshot.design.font(HYFont.f13.regular)
                view.label.textColor = snapshot.design.color(.textPrimary)
                view.label.text = view.key.map { snapshot.text($0) }
            }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func layoutSubviews() {
            super.layoutSubviews()
            let width = min(240, bounds.width)
            let x = (bounds.width - width) / 2
            label.frame = CGRect(x: x, y: bounds.midY - 16, width: width, height: 30)
            progress.frame = CGRect(x: x, y: label.frame.maxY + 2, width: width, height: 2)
        }

        func update(_ state: HYListRefreshState) {
            let title: String?
            progress.isHidden = true
            switch state {
            case .idle: title = nil
            case .pulling(let value):
                progress.isHidden = false
                progress.progress = Float(value)
                title = "上拉加载"
            case .ready: title = "松手加载"
            case .loading: title = "正在加载下一页…"
            case .finished(.failure): title = "加载失败，可再次尝试。"
            case .finished(.success): title = "加载成功"
            case .finished(.noMoreData): title = "已到末页，下拉可重新加载。"
            }
            guard title != key else { return }
            key = title
            label.text = title.map { hyDesignSource().snapshot.text($0) }
        }
    }
#endif
