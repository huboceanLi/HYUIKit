import UIKit
import HYUIKit

final class NavigationGallery: GalleryPage {
    override var updatesInPlace: Bool { true }
    private var titleMode = 0
    private var actionMode = 0
    private var taps = 0
    private weak var counter: UILabel?

    override func render() {
        navigationItem.backButtonDisplayMode = .minimal
        configureBar()
        addThemeControls()

        let titles = UISegmentedControl(items: ["默认标题", "长标题", "自定义标题"])
        titles.selectedSegmentIndex = titleMode
        titles.addAction(UIAction { [weak self, weak titles] _ in
            guard let self, let titles else { return }
            titleMode = titles.selectedSegmentIndex
            configureBar()
        }, for: .valueChanged)
        let actions = UISegmentedControl(items: ["双图标", "图标和文字", "仅文字"])
        actions.selectedSegmentIndex = actionMode
        actions.accessibilityLabel = "导航操作布局"
        actions.addAction(UIAction { [weak self, weak actions] _ in
            guard let self, let actions else { return }
            actionMode = actions.selectedSegmentIndex
            configureBar()
        }, for: .valueChanged)
        section("系统导航栏与 Duo 侧栏", [
            titles, actions,
            hint("在 Duo 上切换外屏、内屏和横竖屏。观察返回、详情和更多的排列，再切到长标题，检查菜单和详情能否点按。")
        ], gap: 12)

        section("编辑与保存", [
            row("图标操作", icon: "checkmark.circle", subtitle: "返回与完成 · 入栈编辑") { [weak self] _ in
                guard let self else { return }
                nav.push(Editor(settings: settings))
            },
            row("文字操作", icon: "rectangle.portrait.and.arrow.forward", subtitle: "关闭与保存 · 全屏编辑") { [weak self] _ in
                guard let self else { return }
                let editor = Editor(settings: settings)
                editor.modal = true
                let stack = HYNavigationController(rootViewController: editor)
                stack.modalPresentationStyle = .fullScreen
                present(stack, animated: true)
            }
        ])

        let count = hint("已响应 \(taps) 次")
        counter = count
        section("连续点击", [
            row("切换导航栏为计数按钮", icon: "hand.tap", subtitle: "连续点击计数，0.5 秒内只响应一次") { [weak self] _ in
                self?.showCounter()
            },
            count,
            row("恢复所选导航操作", icon: "arrow.counterclockwise") { [weak self] _ in self?.configureBar() }
        ])

        section("页面导航", [
            row("从页面按钮进入", icon: "arrow.right.circle") { [weak self] in self?.open(.anchor($0)) },
            row("使用默认转场进入", icon: "rectangle.stack") { [weak self] _ in self?.open(nil) },
            hint("也可点导航栏的详情操作进入，再从屏幕边缘滑动返回。")
        ])
    }

    private func configureBar() {
        let menu = UIMenu(children: ["默认标题", "长标题", "自定义标题"].enumerated().map { index, name in
            UIAction(title: name, state: titleMode == index ? .on : .off) { [weak self] _ in
                self?.titleMode = index
                self?.refresh()
            }
        })
        let title = titleMode == 1 ? "长标题在窄窗口中应当截断并为操作按钮留出空间" : "HYNavigation"
        let custom = titleMode == 2 ? view.hyDesignSource().label("● 在线", HYFont.f15.medium, color: .primary) : nil
        let openDetail: (HYPresentationSource) -> Void = { [weak self] in self?.open($0) }
        let detail = actionMode == 0
            ? HYNavigation.Item("detail", symbol: "rectangle.stack", label: "查看详情", handler: openDetail)
            : HYNavigation.Item("detail", title: "详情", handler: openDetail)
        let more = HYNavigation.Item("more", symbol: "ellipsis", label: "更多", menu: menu)
        nav.configure(title: title, titleView: custom,
                      trailing: actionMode == 2 ? [detail] : [more, detail], scroll: .fixed)
    }

    private func showCounter() {
        nav.configure(title: "连续点击", trailing: [
            .init("count", title: "计数") { [weak self] _ in
                guard let self else { return }
                taps += 1
                counter?.text = "已响应 \(taps) 次"
                view.setNeedsLayout()
                notify("第 \(taps) 次")
            }
        ], scroll: .fixed)
    }

    private func open(_ source: HYPresentationSource?) {
        nav.push(Detail(settings: settings), source: source)
    }

    private final class Detail: GalleryPage {
        override func render() {
            nav.configure(title: "二级页面")
            section("系统返回", [
                row("切换本页导航栏显隐", icon: "rectangle.topthird.inset.filled") { [weak self] _ in
                    guard let self, let stack = navigationController else { return }
                    nav.setHidden(!stack.isNavigationBarHidden, animated: true)
                },
                hint("隐藏导航栏后从屏幕边缘滑动。取消返回时本页保持隐藏，完成返回后上一页恢复导航栏。"),
                HYButton("返回上一页") { [weak self] in self?.nav.back() }
            ])
        }
    }

    private final class Editor: GalleryPage {
        var modal = false
        private var attempts = 0

        override func render() {
            let close = HYNavigation.Item("leave", icon: .close, label: "关闭") {
                [weak self] _ in self?.nav.back()
            }
            let submit: (HYPresentationSource) -> Void = { [weak self] _ in self?.save() }
            var save = modal ? HYNavigation.Item("save", title: "保存", handler: submit)
                             : HYNavigation.Item("save", icon: .done, label: "完成", handler: submit)
            save.prominent = true
            nav.configure(title: "编辑资料", leading: modal ? [close] : nil, trailing: [save], scroll: .fixed)

            let toggle = UISwitch()
            toggle.isOn = true
            toggle.accessibilityLabel = "允许保存"
            toggle.addAction(UIAction { [weak self, weak toggle] _ in
                self?.nav.item("save")?.isEnabled = toggle?.isOn == true
            }, for: .valueChanged)
            let line = GalleryPair(
                design.label("允许保存", HYFont.f17.regular), trailing: toggle, spacing: 8)
            let name = HYInput.make(placeholder: "昵称")
            name.text = "林一"
            section("本地演示", [
                name, line,
                hint("点导航栏的完成或保存。首次模拟失败，第二次成功。加载时关闭「允许保存」，圆环消失后应保持禁用。"),
                hint(modal ? "点关闭退出整个编辑页。" : "点系统返回按钮或从屏幕边缘滑动返回。")
            ], gap: 12)
        }

        private func save() {
            view.endEditing(true)
            attempts += 1
            nav.setLoading(true, for: "save")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self else { return }
                nav.setLoading(false, for: "save")
                guard viewIfLoaded?.window != nil else { return }
                notify(attempts == 1 ? "模拟保存失败，请重试" : "已保存")
            }
        }
    }
}
