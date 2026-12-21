import UIKit
import HYUIKit

final class ToastGallery: GalleryPage {
    private var toastGroup: ToastGroup = .style
    private var message = "你好，HYUIKit"
    private weak var input: UITextField?
    private weak var toastBar: UIView?
    private weak var toastPreview: UIView?

    override func render() {
        clearToasts()
        nav.configure(title: "HYToast", trailing: [
            .init("clear", symbol: "xmark.circle", label: "清空全部提示") { [weak self] _ in
                self?.view.endEditing(true)
                self?.clearToasts()
            }
        ], scroll: .fixed)
        addThemeControls()
        let toast = design.components.toast
        let summary = hint("默认 \(toast.duration) 秒   ·   最多 \(toast.maxCount) 条   ·   圆角 \(Int(toast.cornerRadius)) pt")
        summary.textAlignment = .center
        column.addArrangedSubview(summary)

        let field = HYInput.make(placeholder: "输入提示文案", design: design)
        field.text = message
        field.accessibilityLabel = "提示文案"
        field.returnKeyType = .done
        field.addAction(UIAction { [weak self, weak field] _ in
            self?.message = field?.text ?? ""
        }, for: .editingChanged)
        field.addAction(UIAction { [weak field] _ in field?.resignFirstResponder() }, for: .editingDidEndOnExit)
        input = field
        let send = HYButton("显示输入内容", design: design) { [weak self] in
            guard let self else { return }
            view.endEditing(true)
            clearToasts()
            notify(message.isEmpty ? "请输入提示文案" : message)
        }
        column.addArrangedSubview(group([field, send], gap: 10))
        addToastSection()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        clearToasts()
    }
}

// MARK: - Toast 手动回归

private extension ToastGallery {
    enum ToastGroup: String, CaseIterable {
        case style = "样式", layout = "布局", queue = "队列", action = "交互", avoidance = "避让"
    }

    func addToastSection() {
        let groups = ToastGroup.allCases
        let picker = UISegmentedControl(items: groups.map(\.rawValue))
        picker.accessibilityLabel = "Toast 测试分类"
        picker.selectedSegmentIndex = groups.firstIndex(of: toastGroup) ?? 0
        let examples = UIStackView()
        examples.axis = .vertical
        examples.spacing = 8
        picker.addAction(UIAction { [weak self, weak picker, weak examples] _ in
            guard let self, let picker, let examples else { return }
            self.view.endEditing(true)
            self.clearToasts()
            self.toastGroup = groups[picker.selectedSegmentIndex]
            self.populateToasts(examples)
        }, for: .valueChanged)
        populateToasts(examples)
        section("Toast 提示", [
            picker,
            row("清空提示和等待队列", icon: "xmark.circle") { [weak self] _ in self?.clearToasts() },
            examples
        ])
    }

    func populateToasts(_ stack: UIStackView) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let rows: [UIView]
        switch toastGroup {
        case .style: rows = toastStyles()
        case .layout: rows = toastLayout()
        case .queue: rows = toastQueue()
        case .action: rows = toastActions()
        case .avoidance: rows = toastAvoidance()
        }
        rows.forEach { stack.addArrangedSubview($0) }
    }

    func clearToasts() {
        HYToast.hide(in: view)
        if let toastPreview { HYToast.hide(in: toastPreview) }
        toastBar?.endEditing(true)
        toastBar?.removeFromSuperview()
    }

    // 每项从空队列开始，只有明确需要操作上一条消息的用例保留现场。
    func demo(_ title: String, _ symbol: String, reset: Bool = true,
              run: @escaping (ToastGallery) throws -> Void) -> UIButton {
        row(title, icon: symbol) { [weak self] _ in
            guard let self else { return }
            if reset { self.clearToasts() }
            do { try run(self) } catch {
                HYToast.error("测试配置加载失败\n\(error)", in: self.view, design: self.design)
            }
        }
    }

    func toastStyles() -> [UIView] {
        [
            hint("每次点选都重新展示。可切换顶部主题和明暗模式，对比颜色与动效。"),
            demo("纯文字", "text.bubble") { $0.notify("已复制") },
            demo("成功", "checkmark.circle") { HYToast.success("保存成功", in: $0.view, design: $0.design) },
            demo("错误", "xmark.octagon") { HYToast.error("网络连接失败", in: $0.view, design: $0.design) },
            demo("警告", "exclamationmark.triangle") { HYToast.warning("还有更改未保存", in: $0.view, design: $0.design) },
            demo("多行长文案与表情", "text.alignleft") {
                HYToast.show("📎 已添加 12 个附件\n当前网络不稳定，未发送的内容会暂存在草稿箱，恢复连接后可继续发送。",
                             in: $0.view, design: $0.design, duration: 5, icon: .warning)
            },
            demo("静态图片 · 收藏", "star") {
                guard let star = UIImage(systemName: "star.fill") else { return }
                HYToast.show("已收藏", in: $0.view, design: $0.design, icon: .image(star))
            },
            demo("本地 Lottie · 静音", "speaker.slash") {
                HYToast.show("已静音", in: $0.view, design: $0.design, icon: .lottie("toast_mute", bundle: .main))
            },
            demo("动画缺失 · 回退到信息图标", "info.circle") {
                HYToast.show("应显示 ⓘ 图标", in: $0.view, design: $0.design, icon: .lottie("HYDebugMissingToast"))
            },
            demo("自定义视图 · 加载指示器", "arrow.triangle.2.circlepath") {
                HYToast.show("正在同步…", in: $0.view, design: $0.design, icon: .custom {
                    let spinner = UIActivityIndicatorView(style: .medium)
                    spinner.color = .white
                    spinner.startAnimating()
                    return spinner
                })
            },
            demo("自定义配色和圆角 · 禁用动效", "paintbrush") {
                let sample = try $0.design.applying(overrides: Data(##"""
                {"colors":{"ToastTint":{"light":"#E01C466E","dark":"#E0443275"},
                           "ToastText":{"light":"#FFF1BC","dark":"#FFF1BC"}},
                 "components":{"toast":{"cornerRadius":8}},"theme":{"material":"blur"},"animation":{"enabled":false}}
                """##.utf8))
                HYToast.show("8 pt 圆角 · 静态终帧", in: $0.view, design: sample, icon: .success)
            }
        ]
    }

    func toastLayout() -> [UIView] {
        let position = UISegmentedControl(items: ["顶部", "居中", "底部"])
        position.selectedSegmentIndex = 2
        let width = UISegmentedControl(items: ["自动", "紧凑", "整行"])
        width.selectedSegmentIndex = 0
        let duration = UISegmentedControl(items: ["默认", "0.5 秒", "5 秒", "30 秒", "常驻"])
        duration.selectedSegmentIndex = 0
        let spacing = UISegmentedControl(items: ["0 pt", "20 pt", "80 pt"])
        spacing.selectedSegmentIndex = 1
        let icon = UISegmentedControl(items: ["纯文字", "带图标"])
        icon.selectedSegmentIndex = 1
        icon.accessibilityLabel = "内容"
        position.accessibilityLabel = "位置"
        width.accessibilityLabel = "宽度"
        duration.accessibilityLabel = "显示时长"
        spacing.accessibilityLabel = "底部间距"
        return [
            hint("使用上方输入框里的文案。修改选项后点「预览」，常驻提示可用「清空」关闭。"),
            icon, position, width, duration, hint("底部间距（仅底部生效）"), spacing,
            demo("预览当前组合", "play.circle") { page in
                let positions: [HYToast.Position] = [.top, .center, .bottom]
                let widths: [HYToast.Width] = [.automatic, .compact, .full]
                let durations: [TimeInterval?] = [nil, 0.5, 5, 30, 0]
                let offsets: [CGFloat] = [0, 20, 80]
                HYToast.show(page.message, in: page.view, design: page.design,
                             duration: durations[duration.selectedSegmentIndex],
                             icon: icon.selectedSegmentIndex == 0 ? nil : .success,
                             position: positions[position.selectedSegmentIndex],
                             bottomSpacing: offsets[spacing.selectedSegmentIndex],
                             width: widths[width.selectedSegmentIndex])
            },
            demo("超出时长上限 · 回退到默认值", "timer") {
                HYToast.show("传入 31 秒，实际 \($0.design.components.toast.duration) 秒",
                             in: $0.view, design: $0.design, duration: 31)
            }
        ]
    }

    func toastQueue() -> [UIView] {
        var serial = 0
        return [
            hint("空间不足或使用辅助功能大字号时会改为纵排。可在提示显示期间旋转屏幕或调整窗口大小。"),
            demo("并排提示", "rectangle.split.2x1") {
                $0.notify("已保存")
                $0.notify("同步完成")
            },
            demo("三条混排 · 依次消失", "rectangle.split.3x1") {
                HYToast.success("完成", in: $0.view, design: $0.design, duration: 1.5)
                HYToast.show("已读", in: $0.view, design: $0.design, duration: 3)
                HYToast.warning("注意", in: $0.view, design: $0.design, duration: 4.5)
            },
            demo("强制整行 · 纵向堆叠", "rectangle.split.1x2") {
                for text in ["第一条", "第二条", "第三条"] {
                    HYToast.show(text, in: $0.view, design: $0.design, width: .full)
                }
            },
            demo("超过显示上限 · 逐条补位", "list.number") { page in
                let limit = page.design.components.toast.maxCount
                for index in 1...(limit + 2) {
                    HYToast.show("消息 \(index)", in: page.view, design: page.design,
                                 duration: 1 + 0.5 * Double(index), width: .full)
                }
            },
            demo("重复入队 · A、A、B、B、C", "doc.on.doc") { page in
                let single = try page.design.applying(overrides: Data(#"{"components":{"toast":{"maxCount":1}}}"#.utf8))
                for text in ["A", "A", "B", "B", "C"] {
                    HYToast.show("只出现一次 · \(text)", in: page.view, design: single, duration: 1.5)
                }
            },
            demo("分批显示 · 顶部 → 居中 → 底部", "arrow.down") { page in
                let steps: [(String, HYToast.Position)] = [("1 · 顶部", .top), ("2 · 居中", .center), ("3 · 底部", .bottom)]
                for (text, position) in steps {
                    HYToast.show(text, in: page.view, design: page.design, duration: 1.5, position: position)
                }
            },
            demo("空白消息 · 不应替换原提示", "text.cursor") {
                $0.notify("原提示保留")
                HYToast.show("  \n\t ", in: $0.view, design: $0.design, policy: .replace)
            },
            hint("连续点「追加」可手动入队。也可以先放入常驻和等待项，再点「替换」或「清空」，确认旧消息不再出现。"),
            demo("连续追加消息", "plus.circle", reset: false) {
                serial += 1
                HYToast.show("追加 \(serial)", in: $0.view, design: $0.design, policy: .enqueue)
            },
            demo("放入常驻和等待项", "pause.circle") {
                HYToast.show("常驻中 · 等待替换", in: $0.view, design: $0.design, duration: 0, position: .top)
                $0.notify("旧队列里的等待项")
            },
            demo("替换全部消息", "arrow.2.squarepath", reset: false) {
                HYToast.show("只保留这条新消息", in: $0.view, design: $0.design, policy: .replace)
            }
        ]
    }

    func toastActions() -> [UIView] {
        var count = 0
        let counter = hint("操作回调 0 次")
        func action(_ title: String, _ feedback: String) -> HYToast.Action {
            HYToast.Action(title) { [weak self] in
                guard let self else { return }
                count += 1
                counter.text = "操作回调 \(count) 次 · \(feedback)"
                HYToast.show(feedback, in: self.view, design: self.design, icon: .success, policy: .replace)
            }
        }
        let undo = action("撤销", "已撤销")
        let retry = action("重试", "模拟重试成功")
        let details = action("查看所有未发送的消息并重新发送", "模拟重发成功")
        return [
            hint("均为模拟操作。连点同一条提示的按钮应只计一次，超时、替换和清空不应计数。"),
            counter,
            demo("限时撤销 · 5 秒", "arrow.uturn.backward") {
                HYToast.show("已移至回收站", in: $0.view, design: $0.design, duration: 5, icon: .success, action: undo)
            },
            demo("常驻错误 · 点击重试", "arrow.clockwise") {
                HYToast.show("发送失败", in: $0.view, design: $0.design, duration: 0, icon: .error, action: retry)
            },
            demo("替换当前提示 · 计数应不变", "arrow.2.squarepath", reset: false) {
                HYToast.show("已替换，未执行操作", in: $0.view, design: $0.design, policy: .replace)
            },
            demo("长按钮 · 换行与大字号", "textformat.size") {
                HYToast.show("当前网络不稳定，部分消息未能送达。请确认网络连接后再试。",
                             in: $0.view, design: $0.design, duration: 0, icon: .warning, action: details)
            },
            demo("并排提示与操作按钮", "hand.tap") {
                HYToast.show("已移除", in: $0.view, design: $0.design, duration: 5, action: undo)
                HYToast.show("已同步", in: $0.view, design: $0.design, duration: 5)
            },
            demo("触摸穿透 · 拖动居中的提示", "hand.draw") {
                HYToast.show("从这条文字上滑动，页面应能滚动", in: $0.view, design: $0.design,
                             duration: 0, position: .center)
            }
        ]
    }

    func toastAvoidance() -> [UIView] {
        let preview = UIView()
        preview.backgroundColor = design.color(.canvas)
        preview.layer.cornerRadius = 12
        preview.heightAnchor.constraint(equalToConstant: 140).isActive = true
        toastPreview = preview
        return [
            hint("弹出键盘后可下拉收起，再点输入框。观察提示是否随键盘或输入栏移动。"),
            demo("键盘避让 · 使用上方输入框", "keyboard") { page in
                if let input = page.input {
                    input.becomeFirstResponder()
                    page.scroll.scrollRectToVisible(input.convert(input.bounds, to: page.scroll).insetBy(dx: 0, dy: -12), animated: true)
                }
                HYToast.show("跟随键盘", in: page.view, design: page.design, duration: 0,
                             action: .init("完成") { [weak page] in page?.view.endEditing(true) })
            },
            demo("底部输入栏 · 上方留出 12 pt", "rectangle.bottomthird.inset.filled") { $0.showToastBar() },
            demo("无效参考线 · 回退到安全区", "exclamationmark.triangle") {
                HYToast.show("应显示在默认底部位置", in: $0.view, design: $0.design, bottomGuide: UILayoutGuide())
            },
            hint("下方区域高度 140 pt，放不下的提示会等待。点「两个容器同时显示」后，页面顶部和局部提示可独立清除。"),
            preview,
            demo("局部区域 · 四条整行消息依次补位", "rectangle.stack") { page in
                for index in 1...4 {
                    HYToast.show("第 \(index) 条", in: preview, design: page.design, duration: 1.5,
                                 position: .center, width: .full)
                }
            },
            demo("两个容器同时显示", "rectangle.on.rectangle") { page in
                HYToast.show("同一条消息", in: page.view, design: page.design, duration: 0, position: .top)
                HYToast.show("同一条消息", in: preview, design: page.design, duration: 0, position: .center)
            },
            demo("只清除页面顶部", "arrow.up.circle", reset: false) { HYToast.hide(in: $0.view) },
            demo("只清除局部提示", "minus.circle", reset: false) { _ in HYToast.hide(in: preview) }
        ]
    }

    func showToastBar() {
        let field = HYInput.make(placeholder: "点这里重新弹出键盘", design: design)
        field.returnKeyType = .done
        field.addAction(UIAction { [weak field] _ in field?.resignFirstResponder() }, for: .editingDidEndOnExit)
        let close = UIButton(type: .system, primaryAction: UIAction(title: "关闭") { [weak self] _ in
            self?.clearToasts()
        })
        close.setContentHuggingPriority(.required, for: .horizontal)
        close.widthAnchor.constraint(greaterThanOrEqualToConstant: 52).isActive = true
        let bar = UIStackView(arrangedSubviews: [field, close])
        bar.backgroundColor = design.color(.background)
        bar.spacing = 8
        bar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bar)
        toastBar = bar
        bar.directionalLayoutMargins = .zero
        bar.insetsLayoutMarginsFromSafeArea = false
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor)
        ])
        HYToast.show("始终在输入栏上方", in: view, design: design, duration: 0,
                     bottomSpacing: 12, bottomGuide: bar.layoutMarginsGuide)
        field.becomeFirstResponder()
    }
}
