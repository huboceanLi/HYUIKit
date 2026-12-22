#if canImport(HYUIListView)
    import HYUIKit
    import HYUIListView
    import UIKit

    /// 切换多个频道，观察列表实例上限、阅读位置恢复和单频道刷新。
    final class SegmentedListGallery: UIViewController {
        private struct Channel: Identifiable, Equatable {
            let id: String
        }

        private struct Story: Identifiable, Equatable {
            let id: Int
            let channel: String
            let title: String
            var saved = false
        }

        private let design: HYDesign
        private let summary = UILabel()
        private var created = 0
        private let channels = [
            "推荐", "城市", "设计", "自然观察", "旅行", "影像", "建筑", "音乐", "阅读", "运动", "生活方式", "艺术",
        ]
        private var stories: [String: [Story]] = [:]
        private var showsAll = true
        private var reversed = false
        private lazy var segments: HYListSegmentedView<Channel, Story, UIButton> = .init(
            title: { $0.id },
            items: { [weak self] channel in self?.stories[channel.id] ?? [] },
            makeList: { [weak self] in
                self?.created += 1
                self?.updateSummary()
                return HYListView(
                    height: { [weak self] _, _ in
                        let font = UIFont.preferredFont(
                            forTextStyle: .body, compatibleWith: self?.traitCollection)
                        return max(64, ceil(font.lineHeight) * 2 + 20)
                    },
                    makeView: { UIButton(type: .system) },
                    configure: { [weak self] button, story in
                        self?.configure(button, with: story)
                    })
            })

        init(design: HYDesign) {
            self.design = design
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func viewDidLoad() {
            super.viewDidLoad()
            title = "分段列表"
            view.backgroundColor = design.color(.background)
            view.tintColor = design.color(.primary)
            summary.font = .preferredFont(forTextStyle: .footnote)
            summary.adjustsFontForContentSizeCategory = true
            summary.textColor = design.color(.textSecondary)
            summary.numberOfLines = 0
            segments.accessibilityIdentifier = "list.segments"
            let area = HYContentArea(in: view)
            for child in [summary, segments] {
                child.translatesAutoresizingMaskIntoConstraints = false
                view.addSubview(child)
            }
            let width = segments.widthAnchor.constraint(equalTo: area.widthAnchor)
            width.priority = .defaultHigh
            NSLayoutConstraint.activate([
                segments.centerXAnchor.constraint(equalTo: area.centerXAnchor),
                width, segments.widthAnchor.constraint(lessThanOrEqualToConstant: 760),
                segments.topAnchor.constraint(equalTo: area.topAnchor),
                summary.topAnchor.constraint(equalTo: segments.bottomAnchor, constant: 8),
                summary.leadingAnchor.constraint(equalTo: segments.leadingAnchor, constant: 16),
                summary.trailingAnchor.constraint(equalTo: segments.trailingAnchor, constant: -16),
                summary.bottomAnchor.constraint(equalTo: area.bottomAnchor, constant: -8),
            ])
            let topics = ["穿过清晨的街巷", "收集日落的颜色", "窗边的一小时", "在路上听见的声音", "沿河漫步"]
            for name in channels {
                stories[name] = (0..<100).map {
                    Story(id: $0, channel: name, title: topics[$0 % topics.count])
                }
            }
            segments.onReselect = { [weak self] _ in
                self?.segments.selectedList?.scrollToItem(id: 0)
            }
            segments.onSelectionChange = { [weak self] _ in self?.updateSummary() }
            applyChannels()
            updateMenu()
        }

        private func applyChannels() {
            var names = Array(channels.prefix(showsAll ? channels.count : 3))
            if reversed { names.reverse() }
            segments.apply(names.map { Channel(id: $0) })
            updateSummary()
        }

        private func updateSummary() {
            let name = segments.selectedID ?? ""
            summary.text = "\(name) · 累计创建 \(created) 个列表\n点按文章收藏，再点当前分类回到顶部"
        }

        private func configure(_ button: UIButton, with story: Story) {
            var config = UIButton.Configuration.plain()
            config.title = "\(story.id + 1)    \(story.title)"
            config.subtitle = story.channel + (story.saved ? "  ·  已收藏" : "")
            config.titleLineBreakMode = .byTruncatingTail
            config.image = UIImage(systemName: story.saved ? "bookmark.fill" : "bookmark")
            config.imagePadding = 14
            config.baseForegroundColor = design.color(story.saved ? .primary : .textPrimary)
            button.configuration = config
            button.contentHorizontalAlignment = .leading
            button.isPointerInteractionEnabled = true
            button.accessibilityHint = story.saved ? "取消收藏" : "收藏"
            let action = UIAction(identifier: UIAction.Identifier("story.save")) { [weak self] _ in
                self?.stories[story.channel]?[story.id].saved.toggle()
                self?.segments.reload(id: story.channel)
            }
            button.addAction(action, for: .primaryActionTriggered)
        }

        private func updateMenu() {
            let menu = UIMenu(children: [
                UIAction(title: "胶囊指示器", state: segments.indicator == .capsule ? .on : .off) {
                    [weak self] _ in
                    guard let self else { return }
                    self.segments.indicator =
                        self.segments.indicator == .capsule ? .underline : .capsule
                    self.updateMenu()
                },
                UIAction(title: "允许左右翻页", state: segments.isPagingEnabled ? .on : .off) {
                    [weak self] _ in
                    self?.segments.isPagingEnabled.toggle()
                    self?.updateMenu()
                },
                UIAction(title: "显示全部频道", state: showsAll ? .on : .off) { [weak self] _ in
                    self?.showsAll.toggle()
                    self?.applyChannels()
                    self?.updateMenu()
                },
                UIAction(title: "反转频道顺序") { [weak self] _ in
                    self?.reversed.toggle()
                    self?.applyChannels()
                },
                UIAction(title: "跳到设计频道") { [weak self] _ in
                    self?.segments.select(id: "设计")
                },
            ])
            navigationItem.rightBarButtonItem = UIBarButtonItem(title: "样式", menu: menu)
        }
    }
#endif
