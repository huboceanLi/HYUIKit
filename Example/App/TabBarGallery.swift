import UIKit
import HYUIKit

/// 使用目录所在的单导航栈。从每个子页面进入详情，返回后保留选中项和滚动位置。
final class TabBarGallery: HYTabBarController {
    private let settings: GallerySettings
    private let scope: HYDesignContext
    private var language = 0
    private var unread = 12

    init(settings: GallerySettings) {
        self.settings = settings
        scope = settings.context.child()
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func setupTabs() {
        view.hyDesignContext = scope
        let settings = self.settings
        func page(_ title: String) -> TabPage {
            TabPage(name: title, settings: settings)
        }
        // 指定动画中参与变色的填充路径，保留其他细节。深色玻璃上使用较亮的紫色。
        let animationColor = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 174 / 255, green: 158 / 255, blue: 1, alpha: 1)
                : UIColor(red: 98 / 255, green: 62 / 255, blue: 216 / 255, alpha: 1)
        }
        var messages = HYTabBarItem(id: "messages", title: "聊天", image: UIImage(systemName: "bubble.left.and.bubble.right"),
            selectedImage: UIImage(systemName: "bubble.left.and.bubble.right.fill"), animation: .named("TabChat"),
            badge: .count(unread)) { page("聊天") }
        messages.style.selectedColor = animationColor
        messages.animationColorKeypaths = ["**.Fill 1.Color"]
        let contacts = HYTabBarItem(id: "contacts", title: "通讯录", image: UIImage(systemName: "person.2"),
            selectedImage: UIImage(systemName: "person.2.fill")) { page("通讯录") }
        var explore = HYTabBarItem(id: "explore", title: "发现", image: UIImage(systemName: "safari"),
            selectedImage: UIImage(systemName: "safari.fill"), animation: .named("TabCompass"),
            badge: .dot) { page("发现") }
        explore.animationColorKeypaths = ["**.Teal.Color"]
        var profile = HYTabBarItem(id: "profile", title: "我的") { page("我的") }
        profile.customView = { ProfileItem() }
        var preferences = HYTabBarItem(id: "settings", title: "设置", image: UIImage(systemName: "gearshape"),
            selectedImage: UIImage(systemName: "gearshape.fill"), animation: .named("TabSettings")) { page("设置") }
        preferences.style.selectedColor = animationColor
        preferences.animationColorKeypaths = ["**.Fill 1.Color"]
        tabBar.configuration.itemStyle.selectedColor = UIColor(red: 0.05, green: 0.57, blue: 0.49, alpha: 1)
        setTabs([messages, contacts, explore, profile, preferences])
    }

    override func didReselect(_ item: HYTabBarItem) {
        guard let page = selectedViewController as? TabPage else { return }
        page.scroll.setContentOffset(CGPoint(x: 0, y: -page.scroll.adjustedContentInset.top), animated: true)
    }

    override func didDoubleTap(_ item: HYTabBarItem) {
        if item.id == "messages" { updateUnread(0) }
        HYToast.show("双击 · " + scope.snapshot.text(item.title), in: view)
    }

    override func didLongPress(_ item: HYTabBarItem) {
        HYToast.show("长按 · " + scope.snapshot.text(item.title), in: view)
    }

    override func didTapAction(_ item: HYTabBarItem) {
        updateUnread(unread + 1)
        HYToast.show("未读消息 +1", in: view)
    }

    private func updateUnread(_ value: Int) {
        unread = value
        setBadge(.count(value), for: "messages")
    }

    private func toggleAction() {
        if items.contains(where: { $0.id == "add" }) {
            removeTab("add")
        } else {
            var action = HYTabBarItem(id: "add", title: "新增", image: UIImage(systemName: "plus.circle"))
            action.isAction = true
            insertTab(action, at: 2)
        }
    }

    private func cycleLanguage() {
        language = (language + 1) % 3
        scope.update { overrides in
            switch language {
            case 1:
                overrides.localization = .init("en", strings: [
                    "聊天": "Chats", "通讯录": "Contacts", "发现": "Explore", "我的": "Me",
                    "设置": "Settings", "新增": "Add"
                ])
            case 2:
                overrides.localization = .init("ar", strings: [
                    "聊天": "الدردشات", "通讯录": "جهات الاتصال", "发现": "اكتشف", "我的": "حسابي",
                    "设置": "الإعدادات", "新增": "إضافة"
                ])
            default: overrides.localization = nil
            }
        }
    }

    /// 滚动区域延伸到屏幕底边，由系统根据子页面安全区补足最后一行的滚动距离。
    private final class TabPage: UIViewController {
        let scroll = UIScrollView()
        private let settings: GallerySettings
        private let name: String
        private let themes = UISegmentedControl(items: ["库默认", "琥珀", "森林"])
        private let appearance = UISegmentedControl(items: ["跟随系统", "浅色", "深色"])
        private let modes: [UIUserInterfaceStyle] = [.unspecified, .light, .dark]
        private var rows: [UIView] = []
        private var tabs: TabBarGallery? { parent as? TabBarGallery }
        private var nav: HYNavigation { HYNavigation(self) }

        init(name: String, settings: GallerySettings) {
            self.name = name
            self.settings = settings
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.addSubview(scroll)
            scroll.alwaysBounceVertical = true
            scroll.contentInsetAdjustmentBehavior = .always
            nav.configure(title: name, trailing: [.init("detail", symbol: "arrow.up.right.square", label: "详情") {
                [weak self] _ in self?.openDetail()
            }])
            section("悬浮玻璃底栏", [
                hint("滚动列表观察底部渐变，沿底栏拖动切换页面。点「设置」再切回「聊天」，查看两段 JSON 动画。「发现」使用指南针动画，「通讯录」使用静态图，「我的」使用自定义视图。重复点击回到顶部，双击「聊天」清零，长按显示当前项。"),
                row("进入详情，观察底栏随页面退出", icon: "rectangle.stack") { [weak self] _ in self?.openDetail() }
            ])
            section("角标与切换", [
                row("聊天未读数 +1", icon: "plus.bubble") { [weak self] _ in
                    guard let tabs = self?.tabs else { return }
                    tabs.updateUnread(tabs.unread + 1)
                },
                row("超过 99 条", icon: "number.circle") { [weak self] _ in self?.tabs?.updateUnread(128) },
                row("切换发现红点", icon: "circle.fill") { [weak self] _ in
                    guard let tabs = self?.tabs, let item = tabs.items.first(where: { $0.id == "explore" }) else { return }
                    tabs.setBadge(item.badge.isVisible ? .none : .dot, for: item.id)
                },
                row("切换我的文字角标", icon: "tag") { [weak self] _ in
                    guard let tabs = self?.tabs, let item = tabs.items.first(where: { $0.id == "profile" }) else { return }
                    tabs.setBadge(item.badge.isVisible ? .none : .text("NEW"), for: item.id)
                }
            ])
            section("运行时更新", [
                row("插入或移除中间操作项", icon: "plus.circle") { [weak self] _ in self?.tabs?.toggleAction() },
                row("切换底栏语言与方向", icon: "globe") { [weak self] _ in self?.tabs?.cycleLanguage() },
                row("开启或关闭左右轻扫切页", icon: "arrow.left.and.right") { [weak self] _ in
                    guard let tabs = self?.tabs else { return }
                    tabs.allowsPageSwipe.toggle()
                    HYToast.show(tabs.allowsPageSwipe ? "可左右轻扫切页" : "轻扫切页已关闭", in: tabs.view)
                },
                row("切换页面淡入效果", icon: "rectangle.on.rectangle") { [weak self] _ in
                    self?.tabs?.tabBar.configuration.animatesPageChanges.toggle()
                }
            ])
            section("主题与外观", [themes, appearance])
            rows.forEach { scroll.addSubview($0) }
            themes.addAction(UIAction { [weak self] _ in
                guard let self else { return }
                settings.theme = themes.selectedSegmentIndex
            }, for: .valueChanged)
            appearance.addAction(UIAction { [weak self] _ in
                guard let self else { return }
                settings.appearance = modes[appearance.selectedSegmentIndex]
            }, for: .valueChanged)
            view.hyDesignSource().bind(self) { page, value, _ in
                page.view.backgroundColor = value.design.color(.canvas)
                page.themes.applyGalleryStyle(value, titles: ["库默认", "琥珀", "森林"])
                page.appearance.applyGalleryStyle(value, titles: ["跟随系统", "浅色", "深色"])
                page.themes.selectedSegmentIndex = page.settings.theme
                page.appearance.selectedSegmentIndex = page.modes.firstIndex(of: page.settings.appearance) ?? 0
                page.view.setNeedsLayout()
            }
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            scroll.frame = view.bounds
            let safe = view.safeAreaInsets
            let available = max(0, view.bounds.width - safe.left - safe.right)
            let width = max(0, min(540, available - 32))
            let x = (available - width) / 2
            var y: CGFloat = 0
            for row in rows {
                if row.accessibilityTraits.contains(.header) { y += 16 }
                let measured = row.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
                let height = max(row is UIButton ? 48 : 0, ceil(measured.height))
                row.frame = CGRect(x: x, y: y, width: width, height: height)
                y += height + 8
            }
            scroll.contentSize = CGSize(width: available, height: y + 16)
        }

        private func section(_ title: String, _ children: [UIView]) {
            let label = view.hyDesignSource().label(title, HYFont.f15.semibold, color: .textSecondary)
            label.accessibilityTraits.insert(.header)
            rows.append(label)
            rows.append(contentsOf: children)
        }

        private func hint(_ text: String) -> UILabel {
            let label = view.hyDesignSource().label(text, HYFont.f13.regular, color: .textSecondary)
            label.numberOfLines = 0
            return label
        }

        private func row(_ title: String, icon: String, action: @escaping (UIButton) -> Void) -> UIButton {
            var style = UIButton.Configuration.tinted()
            style.image = UIImage(systemName: icon)
            style.imagePadding = 12
            style.titleLineBreakMode = .byWordWrapping
            style.cornerStyle = .medium
            let button = UIButton(configuration: style)
            button.contentHorizontalAlignment = .leading
            view.hyDesignSource().bind(button) { button, value, _ in
                button.configuration?.title = value.text(title)
                button.configuration?.baseForegroundColor = value.design.color(.primary)
            }
            button.addAction(UIAction { [weak button] _ in
                if let button { action(button) }
            }, for: .touchUpInside)
            return button
        }

        private func openDetail() {
            let detail = UIViewController()
            detail.view.backgroundColor = settings.context.snapshot.design.color(.canvas)
            HYNavigation(detail).configure(title: "详情")
            nav.push(detail)
        }
    }

    /// 自定义选中态使用带有底色的圆形头像。角标、点击和辅助功能由外层控件处理。
    private final class ProfileItem: UIView, HYTabBarContent {
        private let icon = UIImageView(image: UIImage(systemName: "person.fill"))
        private let title = UILabel()

        override init(frame: CGRect) {
            super.init(frame: frame)
            icon.contentMode = .center
            title.textAlignment = .center
            title.adjustsFontSizeToFitWidth = true
            addSubview(icon)
            addSubview(title)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        func update(_ state: HYTabBarItemState) {
            title.text = state.title
            title.textColor = state.titleColor
            title.font = state.font
            icon.tintColor = state.tintColor
            icon.backgroundColor = state.tintColor.withAlphaComponent(state.isSelected ? 0.2 : 0.07)
            setNeedsLayout()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            title.isHidden = traitCollection.verticalSizeClass == .compact
            let h = title.isHidden ? 0 : min(bounds.height / 2, ceil(title.font.lineHeight))
            let size = max(0, min(25, bounds.height - h - 2))
            icon.frame = CGRect(x: (bounds.width - size) / 2, y: (bounds.height - size - h - 2) / 2,
                                width: size, height: size)
            icon.layer.cornerRadius = size / 2
            title.frame = CGRect(x: 0, y: icon.frame.maxY + 2, width: bounds.width, height: h)
        }
    }
}
