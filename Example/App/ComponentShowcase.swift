import HYUIContextMenu
import HYUIHUD
import HYUIImage
import HYUIKit
import HYUILayout
import HYUIPager
import HYUIProgress
import HYUIRichText
import HYUIRow
import HYUISearchBar
import HYUIStateView
import UIKit

#if canImport(HYUIListView)
    extension Catalog {
        func mixedListPage() -> UIButton {
            let page = row("混合列表与多选", icon: "checklist", subtitle: "类型复用、禁选与数量限制") {
                [weak self] source in
                guard let self else { return }
                nav.push(MixedListGallery(), source: .anchor(source))
            }
            page.accessibilityIdentifier = "gallery.HYListView.mixed"
            return page
        }
    }
#endif

/// 在不同类型的页面之间切换。标题使用稳定 ID，语言改变时保留搜索、展开和进度状态。
final class ComponentShowcase: UIViewController {
    private let pager = HYPager<String>()
    private let settings: GallerySettings
    private let indicator = UIView(frame: CGRect(x: 0, y: 0, width: 28, height: 4))

    init(settings: GallerySettings) {
        self.settings = settings
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(pager)
        view.addSubview(pager.view)
        pager.didMove(toParent: self)
        indicator.layer.cornerRadius = 2
        pager.indicatorView = indicator
        pager.apply([
            .init(
                id: "library", title: "阅读",
                makeController: { [settings] in ReadingGallery(settings: settings) }),
            .init(
                id: "tasks", title: "进度",
                makeController: { [settings] in TaskGallery(settings: settings) }),
            .init(
                id: "saved", title: "收藏",
                makeView: { [weak self] in
                    let empty = HYStateView(
                        title: "暂无收藏", message: "返回阅读页查找内容",
                        image: UIImage(systemName: "bookmark"))
                    empty.setAction("去阅读") { [weak self] in
                        self?.pager.select(id: "library", animated: true)
                    }
                    return empty
                }),
        ])
        view.hyDesignSource().bind(self) { page, snapshot, _ in
            page.title = snapshot.text("组件组合与样式")
            page.view.backgroundColor = snapshot.design.color(.canvas)
            page.indicator.backgroundColor = snapshot.design.color(.primary)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        var layout = HYLayout(in: view, safeArea: true)
        layout.takeTop(6)
        pager.view.frame = layout.remaining
    }
}

/// 演示自定义加载器，使用系统图标模拟本地资源到达，示例无需访问网络。
private struct SymbolLoader: HYImageLoading {
    func image(for request: HYImageRequest) async throws -> UIImage {
        try await Task.sleep(nanoseconds: 350_000_000)
        let name = request.url.lastPathComponent
        guard
            let icon = UIImage(
                systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 24))
        else {
            throw URLError(.cannotDecodeContentData)
        }
        return icon
    }
}

private final class ReadingGallery: GalleryPage {
    override var updatesInPlace: Bool { true }
    private let search = HYSearchBar()
    private let article = HYRichLabel()
    private let missed = HYStateView(
        title: "没有匹配的内容", image: UIImage(systemName: "magnifyingglass"))
    private var rows: [HYRow] = []

    override func render() {
        addThemeControls()
        search.accessibilityIdentifier = "gallery.search"
        search.onSearch = { [weak self] query in self?.filter(query) }
        search.onCancel = { [weak self] in self?.filter("") }
        missed.setAction("清空搜索") { [weak self] in self?.search.cancel() }
        rows = zip(["城市漫步", "山间小径", "海边日落"], ["building.2", "leaf", "sunset"]).map { key, symbol in
            let row = HYRow(title: key, subtitle: "长按或右键打开菜单")
            row.showsSeparator = true
            let image = HYImageView()
            image.loader = SymbolLoader()
            image.imageView.contentMode = .scaleAspectFit
            image.fadeDuration = 0.2
            image.setImage(
                url: URL(fileURLWithPath: "/symbols/" + symbol),
                placeholder: UIImage(systemName: "photo"))
            image.onResult = { [weak row, weak self] _ in
                row?.invalidateContentSize()
                self?.column.invalidateContent()
            }
            row.leadingView = image
            let more = UIButton(type: .system)
            more.setImage(UIImage(systemName: "ellipsis.circle"), for: .normal)
            more.accessibilityIdentifier = "gallery.menu"
            more.hyDesignSource().bind(more, key: "more") { button, snapshot, _ in
                button.accessibilityLabel = snapshot.text("hy.action.more")
                button.tintColor = snapshot.design.color(.primary)
            }
            row.trailingView = more
            let menu = HYContextMenu.attach(
                to: row,
                actions: [
                    .init("查看标题", image: UIImage(systemName: "textformat")) { [weak self] in
                        self?.notify(key)
                    },
                    .init("按标题搜索", image: UIImage(systemName: "magnifyingglass")) { [weak self] in
                        self?.find(key)
                    },
                ])
            menu.preview = {
                let controller = UIViewController()
                controller.view = HYStateView(title: key, image: UIImage(systemName: symbol))
                controller.preferredContentSize = CGSize(width: 280, height: 180)
                return controller
            }
            HYContextMenu.primary(on: more) { [weak self] in
                guard let self else { return nil }
                let text = self.settings.context.snapshot.text("按标题搜索")
                return UIMenu(children: [UIAction(title: text) { [weak self] _ in self?.find(key) }]
                )
            }
            row.addAction(
                UIAction { [weak self] _ in self?.notify(key) }, for: .primaryActionTriggered)
            return row
        }
        section("搜索与操作", [search as UIView] + rows.map { $0 as UIView } + [missed])
        article.maximumNumberOfLines = 3
        article.isExpandable = true
        article.onExpansionChange = { [weak self] _ in self?.column.invalidateContent() }
        article.onTapRange = { [weak self] _, _ in self?.find("城市漫步") }
        section("图文与链接", [article])
        view.hyDesignSource().bind(self, key: "reading") { page, snapshot, changes in
            let expanded = page.article.isExpanded
            let link = snapshot.text("城市漫步")
            let paragraph = snapshot.text("沿着河岸穿过老街，拐进花园，走到桥上看落日。轻点标题搜索，展开后可以选择和复制文字。")
            page.article.text =
                link + "\n" + Array(repeating: paragraph, count: 3).joined(separator: "\n")
            if let url = URL(string: "gallery://city") {
                page.article.setLink(url, range: NSRange(location: 0, length: link.utf16.count))
            }
            page.article.isExpanded = expanded
            page.filter(page.search.text)
        }
    }

    private func find(_ key: String) {
        let title = settings.context.snapshot.text(key)
        search.text = title
        filter(title)
    }

    private func filter(_ query: String) {
        for row in rows {
            let title = settings.context.snapshot.text(row.title)
            row.isHidden = !query.isEmpty && !title.localizedCaseInsensitiveContains(query)
        }
        missed.isHidden = rows.contains { !$0.isHidden }
        column.invalidateContent()
    }
}

private final class TaskGallery: GalleryPage {
    override var updatesInPlace: Bool { true }
    private let linear = HYProgressView()
    private let ring = HYProgressView(style: .circular)
    private let amount = UISlider()
    private let waiting = UISwitch()
    private let wide = UISwitch()

    override func render() {
        addThemeControls()
        amount.value = 0.6
        amount.addTarget(self, action: #selector(change), for: .valueChanged)
        let mode = HYRow(title: "等待状态")
        let thickness = HYRow(title: "加粗轨道")
        mode.trailingView = waiting
        thickness.trailingView = wide
        for control in [waiting, wide] {
            control.addTarget(self, action: #selector(change), for: .valueChanged)
        }
        section("调整进度样式", [ring, linear, amount, mode, thickness], gap: 14)
        section(
            "独立任务",
            [
                row("模拟两个并发任务", icon: "hourglass") { [weak self] _ in self?.simulate() },
                row("快速完成，不闪现", icon: "bolt") { [weak self] _ in
                    guard let self else { return }
                    let job = HYHUD.show(in: self.view, configuration: .init(delay: 0.3))
                    job.dismiss()
                    self.notify("已完成")
                },
            ])
        view.hyDesignSource().bind(self, key: "tasks") { page, snapshot, _ in
            page.amount.accessibilityLabel = snapshot.text("调整进度样式")
            page.amount.tintColor = snapshot.design.color(.primary)
            page.waiting.onTintColor = page.amount.tintColor
            page.wide.onTintColor = page.amount.tintColor
        }
        change()
    }

    @objc private func change() {
        for progress in [ring, linear] {
            progress.thickness = wide.isOn ? 8 : 4
            if waiting.isOn {
                progress.isIndeterminate = true
            } else {
                progress.setProgress(CGFloat(amount.value), animated: !amount.isTracking)
            }
        }
        column.invalidateContent()
    }

    private func simulate() {
        let first = HYHUD.show(
            in: view, message: "A", configuration: .init(blocksInteraction: false))
        let next = HYHUD.show(
            in: view, message: "B",
            configuration: .init(
                delay: 0.6,
                minimumDuration: 1.8, blocksInteraction: false))
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { first.dismiss() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { next.dismiss() }
    }
}


/// 调节预览宽度和字体时保留输入、选择与键盘状态。
final class MixedTextGallery: GalleryPage {
    override var updatesInPlace: Bool { true }
    private let preview = MixedTextPreview()
    private let fontControl = UISegmentedControl(items: ["16 pt", "22 pt", "30 pt"])
    private let widthControl = UISegmentedControl(items: ["", ""])
    private let editor = HYInput.multiline(placeholder: "输入不同语言的文字", minimumHeight: 64)
    private let row = HYRow(title: "សួស្តី · 你好 · Hello 👋", subtitle: "ភ្នំពេញ • Bangkok • กรุงเทพฯ • القاهرة")
    private let sample = """
        今天见！Good morning, Peggy.
        បញ្ជូនសារ · សួស្តីអ្នកទាំងអស់គ្នា
        高棉语 ខ្ញុំស្រឡាញ់ភាសាខ្មែរ 与 English 混排。
        ภาษาไทย น้ำใจ • مَرْحَبًا بالعالَم • Việt Nam 🇻🇳
        """
    private var enabled = true

    override func render() {
        let source = view.hyDesignSource()
        let adaptive = GallerySwitchRow(label: source.label("按内容调整行高", HYFont.f17.regular))
        adaptive.toggle.isOn = enabled
        adaptive.toggle.accessibilityIdentifier = "mixedText.enabled"
        adaptive.toggle.addAction(UIAction { [weak self, weak adaptive] _ in
            guard let self, let adaptive else { return }
            enabled = adaptive.toggle.isOn
            preview.label.adjustsLineHeightForContent = enabled
            preview.rich.adjustsLineHeightForContent = enabled
            editor.adjustsLineHeightForContent = enabled
            row.adjustsLineHeightForContent = enabled
            preview.invalidateContent()
        }, for: .valueChanged)
        fontControl.selectedSegmentIndex = 0
        widthControl.selectedSegmentIndex = 0
        fontControl.accessibilityIdentifier = "mixedText.font"
        widthControl.accessibilityIdentifier = "mixedText.width"
        for control in [fontControl, widthControl] {
            control.addAction(UIAction { [weak self] _ in self?.updatePreview() }, for: .valueChanged)
        }
        editor.setText(sample)
        editor.onTextChange = { [weak self] _ in self?.updatePreview() }
        editor.onStateChange = { [weak self] _ in self?.column.invalidateContent() }
        preview.rich.onExpansionChange = { [weak self] _ in self?.preview.invalidateContent() }
        section("预览设置", [adaptive, fontControl, widthControl,
            hint("原行高为 20 pt。切换开关，对比普通标签和可展开富文本。")])
        column.addSubview(preview)
        section("编辑混排文本", [editor, row])
        let toast = HYButton("预览提示") { [weak self] in
            guard let self else { return }
            view.endEditing(true)
            HYToast.show(editor.text.isEmpty ? sample : editor.text, in: view,
                         adjustsLineHeightForContent: enabled)
        }
        column.addSubview(toast)
        source.bind(self, key: "mixedText") { page, snapshot, _ in
            page.nav.configure(title: snapshot.text("多语言混排"), scroll: .fixed)
            adaptive.toggle.accessibilityLabel = snapshot.text("按内容调整行高")
            adaptive.toggle.onTintColor = snapshot.design.color(.primary)
            page.fontControl.applyGalleryStyle(snapshot, titles: ["16 pt", "22 pt", "30 pt"])
            page.widthControl.applyGalleryStyle(snapshot, titles: ["可用宽度", "窄栏"])
            page.preview.backgroundColor = snapshot.design.color(.background)
            page.preview.layer.cornerRadius = snapshot.design.metrics.radius
            page.updatePreview()
        }
    }

    private func updatePreview() {
        let sizes: [CGFloat] = [16, 22, 30]
        let font = design.font(HYFont.size(sizes[max(0, fontControl.selectedSegmentIndex)]).regular)
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = 20
        paragraph.maximumLineHeight = 20
        let value = NSAttributedString(string: editor.text, attributes: [
            .font: font, .foregroundColor: design.color(.textPrimary), .paragraphStyle: paragraph
        ])
        preview.narrow = widthControl.selectedSegmentIndex == 1
        preview.label.font = font
        preview.label.attributedText = value
        if !preview.rich.attributedText.isEqual(to: value) { preview.rich.attributedText = value }
        preview.invalidateContent()
    }
}

/// 两种渲染路径使用同一份富文本和同一列宽，便于检查换行位置和末行留白。
private final class MixedTextPreview: UIView {
    let label = HYAdaptiveLabel()
    let rich = HYRichLabel()
    var narrow = false
    private let content = GalleryColumn(spacing: 10)

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.numberOfLines = 0
        label.accessibilityIdentifier = "mixedText.label"
        rich.maximumNumberOfLines = 3
        rich.isExpandable = true
        rich.accessibilityIdentifier = "mixedText.rich"
        addSubview(content)
        for (key, child) in [("HYAdaptiveLabel", label as UIView), ("HYRichLabel", rich as UIView)] {
            let title = hyDesignSource().label(key, HYFont.f13.semibold, color: .textSecondary)
            title.accessibilityTraits.insert(.header)
            content.addSubview(title)
            content.addSubview(child)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func invalidateContent() { content.invalidateContent() }

    private func columnWidth(_ width: CGFloat) -> CGFloat {
        min(max(0, width - 32), narrow ? 220 : width)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let height = GalleryLayout.height(of: content, width: columnWidth(size.width))
        return CGSize(width: size.width, height: height + 32)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = columnWidth(bounds.width)
        content.frame = CGRect(x: (bounds.width - width) / 2, y: 16, width: width, height: max(0, bounds.height - 32))
    }
}
