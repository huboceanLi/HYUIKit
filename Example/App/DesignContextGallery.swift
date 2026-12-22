import UIKit
import HYUIKit
#if canImport(HYUIListView)
import HYUIListView
#endif

/// 在同一组视图上验证实时刷新。控制区保留中文，预览区使用宿主提供的三份词表。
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
    private let language = UISegmentedControl(items: ["中文", "English", "العربية"])
    private let direction = UISegmentedControl(items: ["跟随语言", "LTR", "RTL"])
    private let status = UILabel()
    private let scales: [CGFloat] = [0.8, 1, 1.25, 1.6, 2]
    private let directions: [HYLocalization.Direction] = [.automatic, .leftToRight, .rightToLeft]
    private var events = 0

    override func render() {
        let navigation = HYNavigation(self)
        navigation.configure(title: "全局配置", trailing: [
            .init("reset", title: "重置") { [weak self] _ in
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
        status.numberOfLines = 0
        status.font = .preferredFont(forTextStyle: .footnote)
        section("配置范围 · 右上角重置当前范围", [scope] + controls + [status], gap: 10)
        column.addArrangedSubview(hint("选择全局会清除当前窗口的覆盖。仅本页的修改不会影响其他页面。"))

        let input = HYInput.singleLine(title: "姓名", placeholder: "请输入姓名", maximumLength: 24,
                                       helperText: "输入后切换配置，检查光标和内容")
        let notes = HYInput.multiline(title: "备注", placeholder: "多行内容", maximumLength: 120)
        let submit = HYButton("保存") { [weak self] in self?.simulateSubmission() }
        submit.accessibilityIdentifier = "design.submit"
        submitButton = submit
        let sampleTitle = context.label("全局配置", HYFont.f17.bold, color: .primary)
        section("输入与提交 · 保存时切换配置", [sampleTitle, input, notes, submit], gap: 16)
        #if canImport(HYUIListView)
        section("列表 · 滚动后切换字号", [makeList()])
        #endif

        let toast = HYButton("常驻提示") { [weak self] in
            guard let self else { return }
            HYToast.show("已保存", in: view, duration: 0, icon: .success, policy: .replace,
                         action: .init("关闭") { [weak self] in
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
                $0.localization = HYLocalization(["zh-Hans", "en", "ar"][index],
                    strings: Self.translations[index], direction: directions[direction.selectedSegmentIndex])
            }
        }
    }

    private func cycle() {
        theme.selectedSegmentIndex = (theme.selectedSegmentIndex + 1) % 3
        language.selectedSegmentIndex = (language.selectedSegmentIndex + 1) % 3
        mode.selectedSegmentIndex = (mode.selectedSegmentIndex + 1) % 3
        scale.selectedSegmentIndex = (scale.selectedSegmentIndex + 1) % scales.count
        direction.selectedSegmentIndex = 0
        selectConfiguration()
    }

    private func reflect(_ snapshot: HYDesignSnapshot, changes: HYDesignChanges) {
        let design = snapshot.design
        theme.selectedSegmentIndex = settings.designs.firstIndex { $0.colors == design.colors } ?? 0
        mode.selectedSegmentIndex = [HYDesign.Scheme.system, .light, .dark].firstIndex(of: design.theme.mode) ?? 0
        scale.selectedSegmentIndex = scales.firstIndex(of: design.font.appScale) ?? 1
        language.selectedSegmentIndex = ["zh-Hans", "en", "ar"].firstIndex(of: snapshot.localization.language) ?? 0
        direction.selectedSegmentIndex = directions.firstIndex(of: snapshot.localization.direction) ?? 0
        events += 1
        let keys: [(HYDesignChanges, String)] = [(.theme, "主题"), (.appearance, "外观"), (.font, "字号"),
            (.direction, "方向"), (.language, "语言"), (.layout, "布局"), (.motion, "动画")]
        let details = keys.filter { changes.contains($0.0) }.map(\.1).joined(separator: "、")
        status.text = "第 \(events) 次通知 · " + (events == 1 ? "初始快照" : details)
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
            HYAction("取消", role: .cancel),
            HYAction("保存", role: .primary, behavior: .submit { [weak self] in
                try? await Task.sleep(nanoseconds: 500_000_000)
                self?.cycle()
                try? await Task.sleep(nanoseconds: 900_000_000)
                return "请重试"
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
            label.text = value.text("预览行") + "  \(row.id)"
            label.textColor = value.design.color(row.id.isMultiple(of: 2) ? .primary : .textPrimary)
            label.font = value.design.font(HYFont.f17.medium)
            label.textAlignment = value.localization.semantic == .forceRightToLeft ? .right : .left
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

    private static let translations: [[String: String]] = [
        [:],
        ["全局配置": "Appearance", "重置": "Reset", "姓名": "Name", "请输入姓名": "Enter your name",
         "备注": "Notes", "多行内容": "Write a note", "清除": "Clear", "保存": "Save", "预览行": "Row",
         "常驻提示": "Show toast", "已保存": "Saved", "关闭": "Close", "确认弹窗": "Confirm changes",
         "底部面板": "Action sheet", "系统面板": "System sheet", "局部预览": "Local preview",
         "切换配置": "Change settings", "取消": "Cancel", "请重试": "Please try again",
         "同意并继续": "Agree and continue", "保存时自动切换配置": "Saving will change the settings.",
         "输入后切换配置，检查光标和内容": "Change settings while typing and check the cursor."],
        ["全局配置": "المظهر", "重置": "إعادة ضبط", "姓名": "الاسم", "请输入姓名": "أدخل اسمك",
         "备注": "ملاحظات", "多行内容": "اكتب ملاحظة", "清除": "مسح", "保存": "حفظ", "预览行": "صف",
         "常驻提示": "عرض إشعار", "已保存": "تم الحفظ", "关闭": "إغلاق", "确认弹窗": "تأكيد التغييرات",
         "底部面板": "لوحة الإجراءات", "系统面板": "لوحة النظام", "局部预览": "معاينة محلية",
         "切换配置": "تغيير الإعدادات", "取消": "إلغاء", "请重试": "حاول مرة أخرى",
         "同意并继续": "أوافق وأتابع", "保存时自动切换配置": "تتغير الإعدادات عند الحفظ.",
         "输入后切换配置，检查光标和内容": "غيّر الإعدادات أثناء الكتابة وتحقّق من المؤشر."]
    ]
}
