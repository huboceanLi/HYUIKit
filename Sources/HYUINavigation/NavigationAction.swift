import UIKit
import HYUIDesign
import HYUIPresentation

/// 普通状态使用系统栏按钮。只为标识、点击间隔和加载状态保留页面内的状态。
final class NavigationAction: UIBarButtonItem {
    private weak var owner: UIViewController?
    private var handler: ((HYPresentationSource) -> Void)?
    private var allowsRapidTaps = false
    private var lastTap: TimeInterval?
    private var requestedEnabled = true

    override var isEnabled: Bool {
        get { super.isEnabled }
        set {
            requestedEnabled = newValue
            super.isEnabled = newValue && !loading
        }
    }

    var loading = false {
        didSet {
            guard loading != oldValue else { return }
            if loading {
                let spinner = UIActivityIndicatorView(style: .medium)
                spinner.accessibilityLabel = accessibilityLabel
                spinner.isAccessibilityElement = true
                spinner.isUserInteractionEnabled = false
                spinner.startAnimating()
                customView = spinner
            } else {
                (customView as? UIActivityIndicatorView)?.stopAnimating()
                customView = nil
            }
            super.isEnabled = requestedEnabled && !loading
        }
    }

    func update(_ spec: HYNavigation.Item, owner: UIViewController, design: HYDesign) {
        self.owner = owner
        accessibilityIdentifier = spec.id
        accessibilityLabel = spec.label
        customView?.accessibilityLabel = spec.label
        allowsRapidTaps = spec.allowsRapidTaps
        handler = spec.handler
        // 菜单项不设置点击动作，轻点就能展开。复用同一个标识时同步清理旧动作。
        target = handler == nil ? nil : self
        action = handler == nil ? nil : #selector(activate)
        menu = spec.menu

        let icon: UIImage?
        switch spec.content {
        case .title: icon = nil
        case let .symbol(name): icon = UIImage(systemName: name)
        case let .image(image): icon = image
        case let .icon(asset):
            icon = asset.image(scale: owner.traitCollection.displayScale)?.withRenderingMode(.alwaysTemplate)
        }
        image = icon
        title = icon == nil ? spec.label : nil
        tintColor = design.color(spec.prominent ? .primary : .textPrimary)
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            style = spec.prominent ? .prominent : .plain
        } else {
            style = spec.prominent ? .done : .plain
        }
        #else
        style = spec.prominent ? .done : .plain
        #endif
        #if compiler(>=6.4.1) && !targetEnvironment(macCatalyst)
        if #available(iOS 27.1, *) {
            // 图标可进侧栏。文字交给 UIKit 判断，避免仅有侧栏时被 horizontalOnly 排除。
            axisBehavior = icon == nil ? .automatic : .verticalPreferred
        }
        #endif
    }

    /// 切换子页面后，即使新页面沿用相同的按钮标识，也不能接收原页面的事件或转场。
    private static func currentItem(_ id: String, owner: UIViewController) -> UIBarButtonItem? {
        guard let host = HYNavigation.activeHost(for: owner),
              let item = HYNavigation.find(id, in: owner.navigationItem) else { return nil }
        if host !== owner, HYNavigation.find(id, in: host.navigationItem) !== item { return nil }
        return item
    }

    @objc private func activate() {
        guard isEnabled, !loading, let owner, let handler, let id = accessibilityIdentifier,
              Self.currentItem(id, owner: owner) === self else { return }
        let now = CACurrentMediaTime()
        if !allowsRapidTaps, let lastTap, now - lastTap < 0.5 { return }
        lastTap = now
        handler(.item { [weak owner] in
            guard let owner, owner.viewIfLoaded?.window != nil else { return nil }
            return Self.currentItem(id, owner: owner)
        })
    }
}
