import HYUIDesign
import UIKit

/// 保留系统搜索框的清除、粘贴和搜索令牌能力，统一处理输入法、取消与防抖。
public final class HYSearchBar: UIView {
    /// 默认按当前文字的实际笔画增高。关闭后恢复原生行高。
    public var adjustsLineHeightForContent = true {
        didSet {
            guard oldValue != adjustsLineHeightForContent else { return }
            invalidateIntrinsicContentSize()
            setNeedsLayout()
        }
    }

    /// 可设置 tokens、键盘类型和输入辅助视图。程序赋值请使用 text，便于取消旧的防抖任务。
    public let textField = UISearchTextField()
    /// 文案按当前主题环境本地化；nil 使用默认搜索提示。
    public var placeholder: String? { didSet { applyText() } }
    /// 程序回填不发起搜索，用户输入或主动 submit 才触发。
    public var text: String {
        get { textField.text ?? "" }
        set {
            cancelPending()
            suspended = false
            textField.text = newValue
            invalidateIntrinsicContentSize()
            confirmed = newValue
        }
    }
    /// 已确认输入立即回调。拼音组词期间不回调。
    public var onTextChange: ((String) -> Void)?
    /// 仅在防抖完成或按下搜索键时触发。空串也会通知，便于宿主清空结果。
    public var onSearch: ((String) -> Void)?
    /// 取消会清空输入、结束编辑并调用此回调，不额外触发搜索。
    public var onCancel: (() -> Void)?
    /// 输入停止后等待的秒数。零或负值立即搜索。
    public var debounceInterval: TimeInterval = 0.3
    /// 强制展示取消按钮。为 false 时使用 showsCancelWhileEditing 策略。
    public var showsCancelButton = false { didSet { updateAccessories() } }
    /// 默认在编辑期间显示取消按钮。
    public var showsCancelWhileEditing = true { didSet { updateAccessories() } }
    /// 可放入筛选按钮等内容。由视图自身的 sizeThatFits 提供宽度。
    public var trailingView: UIView? {
        didSet {
            guard oldValue !== trailingView else { return }
            if let trailingView, isDescendant(of: trailingView) || trailingView === textField {
                self.trailingView = oldValue
                return
            }
            if oldValue?.superview === self { oldValue?.removeFromSuperview() }
            if let trailingView { addSubview(trailingView) }
            setNeedsLayout()
        }
    }
    /// 加载时显示系统指示器，保留筛选按钮。
    public var isLoading = false { didSet { updateAccessories() } }

    private let cancelButton = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .medium)
    private lazy var source = hyDesignSource()
    private var confirmed = ""
    private var revision = 0
    private var suspended = false
    private var pending: Task<Void, Never>?

    public init(placeholder: String? = nil) {
        self.placeholder = placeholder
        super.init(frame: .zero)
        for view in [textField, spinner, cancelButton] as [UIView] { addSubview(view) }
        textField.returnKeyType = .search
        textField.enablesReturnKeyAutomatically = false
        textField.adjustsFontForContentSizeCategory = true
        textField.addTarget(self, action: #selector(inputChanged), for: .editingChanged)
        textField.addTarget(self, action: #selector(submit), for: .editingDidEndOnExit)
        textField.addTarget(
            self, action: #selector(updateAccessories), for: [.editingDidBegin, .editingDidEnd])
        cancelButton.addTarget(self, action: #selector(cancel), for: .primaryActionTriggered)
        cancelButton.titleLabel?.adjustsFontForContentSizeCategory = true
        source.bind(self, key: "HYSearchBar") { view, snapshot, _ in
            let design = snapshot.design
            view.textField.font = design.font(HYFont.f17.regular)
            view.textField.textColor = design.color(.textPrimary)
            view.tintColor = design.color(.primary)
            view.spinner.color = design.color(.primary)
            view.cancelButton.titleLabel?.font = design.font(HYFont.size(16).regular)
            view.applyText()
            view.setNeedsLayout()
        }
        updateAccessories()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
    deinit { pending?.cancel() }

    private func applyText() {
        invalidateIntrinsicContentSize()
        let snapshot = source.snapshot
        textField.placeholder = snapshot.text(placeholder ?? "hy.search.placeholder")
        cancelButton.setTitle(snapshot.text("hy.action.cancel"), for: .normal)
        spinner.accessibilityLabel = snapshot.text("hy.status.loading")
    }

    @objc private func updateAccessories() {
        invalidateIntrinsicContentSize()
        cancelButton.isHidden =
            !showsCancelButton && !(showsCancelWhileEditing && textField.isEditing)
        if isLoading { spinner.startAnimating() } else { spinner.stopAnimating() }
        setNeedsLayout()
    }

    @objc private func inputChanged() {
        invalidateIntrinsicContentSize()
        if textField.markedTextRange != nil {
            suspended = suspended || pending != nil
            cancelPending()
            return
        }
        let query = text
        guard query != confirmed || suspended else { return }
        suspended = false
        cancelPending()
        let version = revision
        let changed = query != confirmed
        confirmed = query
        if changed { onTextChange?(query) }
        // 回调内可能立即提交、取消，甚至回填另一段文本。
        guard version == revision, text == query else { return }
        guard debounceInterval.isFinite, debounceInterval > 0 else {
            onSearch?(query)
            return
        }
        let delay = UInt64(min(86_400, debounceInterval) * 1_000_000_000)
        pending = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: delay) } catch { return }
            guard let self, !Task.isCancelled, self.textField.markedTextRange == nil,
                self.text == query
            else { return }
            self.pending = nil
            self.onSearch?(query)
        }
    }

    private func cancelPending() {
        revision &+= 1
        pending?.cancel()
        pending = nil
    }

    /// 立即提交已确认的文本，取消尚未触发的搜索。
    @objc public func submit() {
        guard textField.markedTextRange == nil else { return }
        cancelPending()
        suspended = false
        onSearch?(text)
    }

    /// 主动取消本次编辑。业务网络任务由 onCancel 的接收者取消。
    @objc public func cancel() {
        text = ""
        textField.resignFirstResponder()
        onCancel?()
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { cancelPending() }
    }

    public override var intrinsicContentSize: CGSize {
        var height = max(44, ceil(textField.font?.lineHeight ?? 0) + 18)
        if adjustsLineHeightForContent, let font = textField.font {
            let value = text.isEmpty ? (textField.placeholder ?? "") : text
            height = HYTextLineMetrics.height(for: value, font: font, minimum: height)
            if !cancelButton.isHidden {
                height = HYTextLineMetrics.height(for: cancelButton, minimum: height, enabled: true)
            }
        }
        return CGSize(width: UIView.noIntrinsicMetric, height: height)
    }

    public override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: max(0, size.width), height: intrinsicContentSize.height)
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        var area = bounds
        // 极窄窗口始终给文本编辑保留一部分宽度。
        let reserve = min(80, bounds.width * 0.5)
        var accessories: [UIView] = [cancelButton]
        if let trailingView { accessories.append(trailingView) }
        accessories.append(spinner)
        for accessory in accessories where !accessory.isHidden {
            let available = max(0, area.width - reserve)
            let fit = accessory.sizeThatFits(area.size)
            let width = min(available, max(accessory is UIControl ? 44 : 0, fit.width))
            let height = min(area.height, max(accessory is UIControl ? 44 : 0, fit.height))
            accessory.frame = CGRect(
                x: rtl ? area.minX : area.maxX - width,
                y: area.midY - height / 2, width: width, height: height)
            let used = min(available, width + 8)
            if rtl { area.origin.x += used }
            area.size.width -= used
        }
        textField.frame = area
    }
}
