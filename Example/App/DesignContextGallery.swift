import UIKit
import HYUIKit
#if canImport(HYUIListView)
import HYUIListView
#endif

/// 同一组视图实时切换。配置区和业务文案由 Gallery 提供，通用操作使用组件库资源。
final class DesignContextGallery: GalleryPage {
    override var updatesInPlace: Bool { true }
    private var context: HYDesignContext { view.hyDesignSource() }
    private lazy var pageContext = settings.context.child()
    private let scope = UISegmentedControl(items: ["全局", "当前窗口", "仅本页"])
    private let preview = UIStackView()
    private var target: HYDesignContext {
        switch scope.selectedSegmentIndex {
        case 1: return settings.context
        case 2: return pageContext
        default: return .shared
        }
    }
    private lazy var local = context.child()
    private let theme = UISegmentedControl(items: ["默认", "琥珀", "森林"])
    private let mode = UISegmentedControl(items: ["跟随系统", "浅色", "深色"])
    private let scale = UISegmentedControl(items: ["80%", "100%", "125%", "160%", "200%"])
    private let language = UISegmentedControl(items: ["系统", "中文", "English", "العربية"])
    private let languages = ["", "zh-Hans", "en", "ar"]
    private let persistence = UILabel()
    private let direction = UISegmentedControl(items: ["跟随语言", "LTR", "RTL"])
    private let status = UILabel()
    private let scales: [CGFloat] = [0.8, 1, 1.25, 1.6, 2]
    private let directions: [HYLocalization.Direction] = [.automatic, .leftToRight, .rightToLeft]
    private var events = 0

    override func render() {
        let navigation = HYNavigation(self)
        navigation.configure(title: "全局配置", trailing: [
            .init("reset", title: "hy.action.reset") { [weak self] _ in
                guard let self else { return }
                preview.hyDesignContext = nil
                local.reset()
                target.reset()
            }
        ], scroll: .fixed)
        scope.selectedSegmentIndex = settings.context.hasOverrides ? 1 : 0
        scope.accessibilityIdentifier = "design.scope"
        scope.accessibilityLabel = "配置范围"
        scope.semanticContentAttribute = .forceLeftToRight
        scope.addAction(UIAction { [weak self] _ in self?.selectScope() }, for: .valueChanged)
        let controls = [theme, mode, scale, language, direction]
        for (control, name) in zip(controls, ["主题", "外观", "字号", "语言", "方向"]) {
            control.accessibilityLabel = name
            control.accessibilityIdentifier = "design." + name
            control.semanticContentAttribute = .forceLeftToRight
            control.addAction(UIAction { [weak self, weak control] _ in self?.selectConfiguration(control) }, for: .valueChanged)
        }
        for label in [status, persistence] {
            label.numberOfLines = 0
            label.font = .preferredFont(forTextStyle: .footnote)
            label.adjustsFontForContentSizeCategory = true
        }
        persistence.accessibilityIdentifier = "design.persistence"
        section("配置范围 · 右上角重置当前范围", [scope] + controls + [persistence, status], gap: 10)
        column.addArrangedSubview(hint("选择全局会清除当前窗口的覆盖。仅本页的修改不会影响其他页面。"))

        let input = HYInput.singleLine(title: "姓名", placeholder: "请输入姓名", maximumLength: 24,
                                       helperText: "输入后切换配置，检查光标和内容")
        let notes = HYInput.multiline(title: "备注", placeholder: "多行内容", maximumLength: 120)
        let submit = HYButton("hy.action.save") { [weak self] in self?.simulateSubmission() }
        submit.accessibilityIdentifier = "design.submit"
        submitButton = submit
        let sampleTitle = context.label("全局配置", HYFont.f17.bold, color: .primary)
        section("输入与提交 · 保存时切换配置", [sampleTitle, input, notes, submit], gap: 16)
        #if canImport(HYUIListView)
        section("列表 · 滚动后切换字号", [makeList()])
        #endif

        let toast = HYButton("常驻提示") { [weak self] in
            guard let self else { return }
            HYToast.show("hy.status.saved", in: view, duration: 0, icon: .success, policy: .replace,
                         action: .init("hy.action.close") { [weak self] in
                             if let view = self?.view { HYToast.hide(in: view) }
                         })
        }
        let alert = HYButton("确认弹窗", role: .secondary) { [weak self] in self?.showCard(bottom: false) }
        let sheet = HYButton("底部面板", role: .secondary) { [weak self] in self?.showCard(bottom: true) }
        let system = HYButton("系统面板", role: .secondary) { [weak self] in
            guard let self else { return }
            HYSheet.show(from: self, content: makePanel())
        }
        section("弹层 · 展示中切换", [toast, alert, sheet, system])
        let sample = HYButton("局部预览") { [weak self] in self?.toggleOverride() }
        preview.axis = .vertical
        preview.spacing = 12
        preview.addArrangedSubview(sample)
        preview.addArrangedSubview(HYInput.make(placeholder: "请输入姓名"))
        section("点击局部预览 · 整组切换森林主题和 125% 字号", [preview])
        context.bind(self) { page, snapshot, changes in page.reflect(snapshot, changes: changes) }
    }

    private weak var submitButton: HYButton?

    private func simulateSubmission() {
        submitButton?.loading = true
        HYNavigation(self).setLoading(true, for: "reset")
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self else { return }
            submitButton?.loading = false
            HYNavigation(self).setLoading(false, for: "reset")
        }
    }

    private func selectScope() {
        if scope.selectedSegmentIndex == 0 { settings.context.reset() }
        view.hyDesignContext = scope.selectedSegmentIndex == 2 ? pageContext : nil
        reflectPersistence(context.snapshot)
    }

    private func toggleOverride() {
        if preview.hyDesignContext == nil {
            local.update { $0.theme = settings.designs[2]; $0.fontScale = 1.25 }
            preview.hyDesignContext = local
        } else {
            preview.hyDesignContext = nil
        }
    }

    private func selectConfiguration(_ changed: UISegmentedControl? = nil) {
        let index = language.selectedSegmentIndex
        target.update {
            if changed == nil || changed === theme { $0.theme = settings.designs[theme.selectedSegmentIndex] }
            if changed == nil || changed === mode {
                $0.appearance = [HYDesign.Scheme.system, .light, .dark][mode.selectedSegmentIndex]
            }
            if changed == nil || changed === scale { $0.fontScale = scales[scale.selectedSegmentIndex] }
            if changed == nil || changed === language || changed === direction {
                $0.localization = HYLocalization(languages[index], direction: directions[direction.selectedSegmentIndex])
            }
        }
    }

    private func cycle() {
        theme.selectedSegmentIndex = (theme.selectedSegmentIndex + 1) % 3
        language.selectedSegmentIndex = (language.selectedSegmentIndex + 1) % languages.count
        mode.selectedSegmentIndex = (mode.selectedSegmentIndex + 1) % 3
        scale.selectedSegmentIndex = (scale.selectedSegmentIndex + 1) % scales.count
        direction.selectedSegmentIndex = 0
        selectConfiguration()
    }

    private func reflectPersistence(_ snapshot: HYDesignSnapshot) {
        let key = ["全局设置自动保存", "仅保存到当前窗口", "本页设置不保存"][scope.selectedSegmentIndex]
        persistence.text = snapshot.text(key) + " · " + snapshot.localization.resolvedLanguage
        persistence.textColor = snapshot.design.color(.textSecondary)
    }

    private func reflect(_ snapshot: HYDesignSnapshot, changes: HYDesignChanges) {
        let design = snapshot.design
        theme.selectedSegmentIndex = settings.designs.firstIndex { $0.colors == design.colors } ?? 0
        mode.selectedSegmentIndex = [HYDesign.Scheme.system, .light, .dark].firstIndex(of: design.theme.mode) ?? 0
        scale.selectedSegmentIndex = scales.firstIndex(of: design.font.appScale) ?? 1
        language.selectedSegmentIndex = languages.firstIndex(of: snapshot.localization.language) ?? 0
        direction.selectedSegmentIndex = directions.firstIndex(of: snapshot.localization.direction) ?? 0
        reflectPersistence(snapshot)
        if changes.contains(.language) {
            let controls: [(UISegmentedControl, String, [String])] = [
                (scope, "配置范围", ["全局", "当前窗口", "仅本页"]),
                (theme, "主题", ["默认", "琥珀", "森林"]),
                (mode, "外观", ["跟随系统", "浅色", "深色"]),
                (scale, "字号", []), (language, "语言", ["系统"]),
                (direction, "方向", ["跟随语言", "LTR", "RTL"])
            ]
            for (control, name, keys) in controls {
                control.accessibilityLabel = snapshot.text(name)
                for (index, key) in keys.enumerated() {
                    control.setTitle(snapshot.text(key), forSegmentAt: index)
                }
            }
        }
        events += 1
        let keys: [(HYDesignChanges, String)] = [(.theme, "主题"), (.appearance, "外观"), (.font, "字号"),
            (.direction, "方向"), (.language, "语言"), (.layout, "布局"), (.motion, "动画")]
        let details = keys.filter { changes.contains($0.0) }.map { snapshot.text($0.1) }.joined(separator: " · ")
        let count = snapshot.formatted("gallery.updates", defaultValue: "\(events) 次通知")
        status.text = count + " · " + (events == 1 ? snapshot.text("初始快照") : details)
        status.textColor = design.color(.textSecondary)
        snapshot.apply(to: view)
        for control in [scope, theme, mode, scale, language, direction] {
            control.selectedSegmentTintColor = design.color(.primary)
            control.setTitleTextAttributes([.foregroundColor: design.color(.onPrimary)], for: .selected)
        }
    }

    private func makePanel() -> UIView {
        let input = HYInput.multiline(title: "备注", placeholder: "多行内容")
        let change = HYButton("切换配置") { [weak self] in self?.cycle() }
        let stack = UIStackView(arrangedSubviews: [input, change])
        stack.axis = .vertical
        stack.spacing = 16
        return stack
    }

    private func showCard(bottom: Bool) {
        let actions = [
            HYAction("hy.action.cancel", role: .cancel),
            HYAction("hy.action.save", role: .primary, behavior: .submit { [weak self] in
                try? await Task.sleep(nanoseconds: 500_000_000)
                self?.cycle()
                try? await Task.sleep(nanoseconds: 900_000_000)
                return "hy.error.retry"
            })
        ]
        if bottom {
            HYSheet.actions(from: self, title: "底部面板", content: makePanel(), actions: actions)
        } else {
            let checkbox = HYAlertCheckbox("同意并继续")
            let change = HYButton("切换配置", role: .secondary) { [weak self] in self?.cycle() }
            let stack = UIStackView(arrangedSubviews: [checkbox, change])
            stack.axis = .vertical
            stack.spacing = 12
            let handle = HYAlert.show(from: self, title: "确认弹窗", message: "保存时自动切换配置",
                                      content: stack, actions: actions)
            checkbox.bind(to: handle, actionAt: 1)
        }
    }

    #if canImport(HYUIListView)
    private struct Row: Identifiable, Equatable { let id: Int }

    private func makeList() -> UIView {
        let list = HYListView<Row, UILabel>(height: { [context] _, _ in
            max(44, ceil(context.snapshot.design.font(HYFont.f17.medium).lineHeight) + 18)
        }, makeView: { UILabel() }, configure: { [context] label, row in
            let value = context.snapshot
            label.text = value.formatted("gallery.row", defaultValue: "预览行 \(row.id)")
            label.textColor = value.design.color(row.id.isMultiple(of: 2) ? .primary : .textPrimary)
            label.font = value.design.font(HYFont.f17.medium)
            label.textAlignment = .natural
        })
        list.heightAnchor.constraint(equalToConstant: 178).isActive = true
        list.apply((1...60).map(Row.init))
        context.bind(list) { list, snapshot, _ in
            snapshot.apply(to: list)
            list.invalidatePresentation()
        }
        return list
    }
    #endif
}
