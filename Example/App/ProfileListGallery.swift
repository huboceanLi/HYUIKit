#if canImport(HYUIListView)
    import HYUIKit
    import HYUIListView
    import UIKit

    /// 同一个资料头下切换长列表、短列表和空列表，检查吸顶与阅读位置。
    final class ProfileListGallery: UIViewController {
        private struct Section: Identifiable, Equatable {
            let id: String
            let symbol: String
            let count: Int
        }

        private struct Post: Identifiable, Equatable {
            let id: Int
            let section: Section
            var saved: Bool
        }

        private let sections = [
            Section(id: "动态", symbol: "text.bubble", count: 120),
            Section(id: "照片", symbol: "photo", count: 60),
            Section(id: "文件", symbol: "doc.text", count: 2),
            Section(id: "链接", symbol: "link", count: 32),
            Section(id: "语音", symbol: "waveform", count: 0),
        ]
        private let design: HYDesign
        private let profile = ProfileHeader()
        private let indicator = StretchIndicator(frame: .zero)
        private var posts: [String: [Post]] = [:]
        private var pinned = false
        private lazy var pages: HYListSegmentedView<Section, Post, UIButton> = .init(
            title: { $0.id },
            items: { [weak self] section in self?.posts[section.id] ?? [] },
            makeList: { [weak self] in
                HYListView(
                    height: { _, _ in
                        max(68, ceil(UIFont.preferredFont(forTextStyle: .body).lineHeight) * 2 + 20)
                    },
                    makeView: { UIButton(type: .system) },
                    configure: { [weak self] button, post in self?.bind(button, to: post) })
            })

        init(design: HYDesign) {
            self.design = design
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func viewDidLoad() {
            super.viewDidLoad()
            title = "个人主页"
            view.backgroundColor = design.color(.background)
            view.tintColor = design.color(.primary)
            for section in sections {
                posts[section.id] = (0..<section.count).map {
                    Post(id: $0, section: section, saved: false)
                }
            }
            pages.accessibilityIdentifier = "list.profile"
            view.addSubview(pages)
            makeProfile()
            pages.headerView = profile
            pages.indicator = .custom(indicator)
            pages.onHeaderProgressChange = { [weak self] progress in
                self?.profile.avatar.alpha = 1 - progress
            }
            pages.onSelectionChange = { [weak self] name in
                self?.title = name == "语音" ? "暂无语音" : "个人主页"
            }
            pages.onReselect = { [weak self] _ in self?.pages.selectedList?.scrollToItem(id: 0) }
            pages.apply(sections)
            updateMenu()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            pages.frame = GalleryLayout.content(in: view, maxWidth: 760, horizontal: 0, vertical: 0)
        }

        private func makeProfile() {
            profile.backgroundColor = design.color(.canvas)
            profile.layer.cornerRadius = 20
            profile.layer.cornerCurve = .continuous
            profile.avatar.tintColor = design.color(.primary)
            profile.bio.textColor = design.color(.textSecondary)
            profile.details.setTitle("展开简介", for: .normal)
            profile.details.addAction(
                UIAction { [weak self] _ in
                    guard let self else { return }
                    self.profile.details.isSelected.toggle()
                    self.profile.details.setTitle(
                        self.profile.details.isSelected ? "收起简介" : "展开简介", for: .normal)
                    self.profile.bio.text =
                        self.profile.details.isSelected
                        ? "杭州  ·  街头摄影与旅行手记\n喜欢沿运河散步，记录旧街巷的晨光。\n点按下方条目可以收藏。"
                        : "杭州  ·  街头摄影与旅行手记"
                    self.profile.setNeedsLayout()
                    self.pages.invalidateHeaderLayout()
                }, for: .primaryActionTriggered)
        }

        private func bind(_ button: UIButton, to post: Post) {
            let titles = ["河岸的清晨", "在老街等一场雨", "日落之前", "沿着春天出发"]
            var config = UIButton.Configuration.plain()
            config.title = titles[post.id % titles.count]
            config.subtitle =
                "\(post.section.id)  ·  第 \(post.id + 1) 条" + (post.saved ? "  ·  已收藏" : "")
            config.image = UIImage(systemName: post.saved ? "bookmark.fill" : post.section.symbol)
            config.imagePadding = 16
            config.baseForegroundColor = design.color(post.saved ? .primary : .textPrimary)
            button.configuration = config
            button.contentHorizontalAlignment = .leading
            button.isPointerInteractionEnabled = true
            button.accessibilityHint = post.saved ? "取消收藏" : "收藏"
            button.addAction(
                UIAction(identifier: UIAction.Identifier("profile.save")) { [weak self] _ in
                    self?.posts[post.section.id]?[post.id].saved.toggle()
                    self?.pages.reload(id: post.section.id)
                }, for: .primaryActionTriggered)
        }

        private func updateMenu() {
            let styles: [(String, HYListSegmentIndicator)] = [
                ("伸缩指示器", .custom(indicator)), ("胶囊", .capsule),
                ("短线", .underline(width: 24, height: 4, bottomInset: 3)), ("隐藏指示器", .none),
            ]
            let choices = styles.map { title, style in
                UIAction(title: title, state: pages.indicator == style ? .on : .off) {
                    [weak self] _ in
                    self?.pages.indicator = style
                    self?.updateMenu()
                }
            }
            let pin = UIAction(title: "保留简介按钮", state: pinned ? .on : .off) { [weak self] _ in
                guard let self else { return }
                self.pinned.toggle()
                self.pages.setHeader(self.profile, pinnedHeight: self.pinned ? 52 : 0)
                self.updateMenu()
            }
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                title: "样式", menu: UIMenu(children: choices + [pin]))
        }
    }

    /// 页头测量和展开布局共用同一组尺寸，避免多行简介在折叠时跳动。
    private final class ProfileHeader: UIView {
        let avatar = UIImageView(image: UIImage(systemName: "person.crop.circle.fill"))
        let bio = UILabel()
        let details = UIButton(type: .system)
        private let name = UILabel()

        override init(frame: CGRect) {
            super.init(frame: frame)
            avatar.contentMode = .scaleAspectFit
            name.text = "林知夏"
            name.font = .preferredFont(forTextStyle: .title2)
            name.accessibilityTraits.insert(.header)
            bio.text = "杭州  ·  街头摄影与旅行手记"
            bio.font = .preferredFont(forTextStyle: .subheadline)
            for label in [name, bio] {
                label.textAlignment = .center
                label.adjustsFontForContentSizeCategory = true
                label.numberOfLines = 0
            }
            for child in [avatar, name, bio, details] { addSubview(child) }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func sizeThatFits(_ size: CGSize) -> CGSize {
            CGSize(width: size.width, height: arrange(width: size.width, apply: false))
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            _ = arrange(width: bounds.width, apply: true)
        }

        private func arrange(width: CGFloat, apply: Bool) -> CGFloat {
            let textWidth = max(0, width - 40)
            let side = min(88, width)
            var y: CGFloat = 0
            func place(
                _ child: UIView, width childWidth: CGFloat, height: CGFloat, gap: CGFloat = 6
            ) {
                y += gap
                if apply {
                    child.frame = CGRect(
                        x: (width - childWidth) / 2, y: y, width: childWidth, height: height)
                }
                y += height
            }
            place(avatar, width: side, height: side, gap: 22)
            for label in [name, bio] {
                place(
                    label, width: textWidth,
                    height: GalleryLayout.height(of: label, width: textWidth))
            }
            place(details, width: textWidth, height: 44)
            return y + 8
        }
    }

    /// 同一个圆角短线在翻页中段伸长，回到标题中心时缩短。
    private final class StretchIndicator: UIView, HYListSegmentIndicatorContent {
        private let line = UIView()

        override init(frame: CGRect) {
            super.init(frame: frame)
            line.layer.cornerRadius = 2
            addSubview(line)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        func updateIndicator(_ context: HYListSegmentIndicatorContext) {
            let progress = context.progress
            let stretch = UIAccessibility.isReduceMotionEnabled ? 0 : 4 * progress * (1 - progress)
            let width = min(bounds.width, 22 + 26 * stretch)
            line.backgroundColor = tintColor
            line.frame = CGRect(
                x: bounds.midX - width / 2, y: bounds.maxY - 6, width: width, height: 4)
        }
    }
#endif
