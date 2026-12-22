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
        private let profile = UIStackView()
        private let avatar = UIImageView(image: UIImage(systemName: "person.crop.circle.fill"))
        private let bio = UILabel()
        private let details = UIButton(type: .system)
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
            let area = HYContentArea(in: view)
            pages.translatesAutoresizingMaskIntoConstraints = false
            pages.accessibilityIdentifier = "list.profile"
            view.addSubview(pages)
            let width = pages.widthAnchor.constraint(equalTo: area.widthAnchor)
            width.priority = .defaultHigh
            NSLayoutConstraint.activate([
                pages.topAnchor.constraint(equalTo: area.topAnchor),
                pages.bottomAnchor.constraint(equalTo: area.bottomAnchor),
                pages.centerXAnchor.constraint(equalTo: area.centerXAnchor),
                pages.widthAnchor.constraint(lessThanOrEqualToConstant: 760), width,
            ])
            makeProfile()
            pages.headerView = profile
            pages.indicator = .custom(indicator)
            pages.onHeaderProgressChange = { [weak self] progress in
                self?.avatar.alpha = 1 - progress
            }
            pages.onSelectionChange = { [weak self] name in
                self?.title = name == "语音" ? "暂无语音" : "个人主页"
            }
            pages.onReselect = { [weak self] _ in self?.pages.selectedList?.scrollToItem(id: 0) }
            pages.apply(sections)
            updateMenu()
        }

        private func makeProfile() {
            profile.axis = .vertical
            profile.alignment = .center
            profile.spacing = 6
            profile.isLayoutMarginsRelativeArrangement = true
            profile.directionalLayoutMargins = .init(top: 22, leading: 20, bottom: 8, trailing: 20)
            profile.backgroundColor = design.color(.canvas)
            profile.layer.cornerRadius = 20
            profile.layer.cornerCurve = .continuous
            avatar.contentMode = .scaleAspectFit
            avatar.tintColor = design.color(.primary)
            avatar.widthAnchor.constraint(equalToConstant: 88).isActive = true
            avatar.heightAnchor.constraint(equalToConstant: 88).isActive = true
            let name = UILabel()
            name.text = "林知夏"
            name.font = .preferredFont(forTextStyle: .title2)
            name.adjustsFontForContentSizeCategory = true
            name.accessibilityTraits.insert(.header)
            bio.text = "杭州  ·  街头摄影与旅行手记"
            bio.textAlignment = .center
            bio.numberOfLines = 0
            bio.font = .preferredFont(forTextStyle: .subheadline)
            bio.adjustsFontForContentSizeCategory = true
            bio.textColor = design.color(.textSecondary)
            details.setTitle("展开简介", for: .normal)
            details.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            details.addAction(
                UIAction { [weak self] _ in
                    guard let self else { return }
                    self.details.isSelected.toggle()
                    self.details.setTitle(self.details.isSelected ? "收起简介" : "展开简介", for: .normal)
                    self.bio.text =
                        self.details.isSelected
                        ? "杭州  ·  街头摄影与旅行手记\n喜欢沿运河散步，记录旧街巷的晨光。\n点按下方条目可以收藏。"
                        : "杭州  ·  街头摄影与旅行手记"
                    self.pages.invalidateHeaderLayout()
                }, for: .primaryActionTriggered)
            for child in [avatar, name, bio, details] { profile.addArrangedSubview(child) }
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
