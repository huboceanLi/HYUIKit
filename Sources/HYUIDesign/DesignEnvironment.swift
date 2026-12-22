import UIKit

@MainActor
private final class DesignEnvironment {
    static var key: UInt8 = 0
    var local: HYDesignContext?
    weak var lastPresentationSource: HYDesignContext?
    var source: HYDesignContext?
    var originalAppearance: (UIUserInterfaceStyle, UISemanticContentAttribute, UIColor?)?
}

/// 原生页面和列表没有组件的生命周期回调。用一个零尺寸、不参与交互的视图跟踪挂载。
private final class DesignWindowObserver: UIView {
    override func didMoveToWindow() {
        super.didMoveToWindow()
        superview?.hyRefreshDesignContext()
    }
    override func tintColorDidChange() {
        super.tintColorDidChange()
        superview?.hyRefreshDesignContext()
    }
}

@MainActor
public extension UIView {
    /// 仅本层的覆盖。设为 nil 后重新继承最近的祖先配置。
    var hyDesignContext: HYDesignContext? {
        get { existingEnvironment?.local }
        set {
            guard hyDesignContext !== newValue else { return }
            let state = designEnvironment()
            state.local = newValue
            HYDesignContext.unbind(self, key: "HYDesign.scope")
            if let newValue {
                if state.originalAppearance == nil {
                    let tint = tintColor == superview?.tintColor ? nil : tintColor
                    state.originalAppearance = (overrideUserInterfaceStyle, semanticContentAttribute, tint)
                }
                newValue.bind(self, key: "HYDesign.scope") { view, snapshot, _ in
                    snapshot.apply(to: view)
                    view.tintColor = snapshot.design.color(.primary)
                }
            } else if let original = state.originalAppearance {
                overrideUserInterfaceStyle = original.0
                semanticContentAttribute = original.1
                tintColor = original.2
                state.originalAppearance = nil
            }
            refreshDesignSubtree()
        }
    }

    /// 系统弹层复用控制器时替换上一次继承的来源，同时保留页面自己指定的配置。
    @discardableResult
    func hyInheritPresentationContext(from source: HYDesignContext, replacingLocal: Bool = false) -> HYDesignContext {
        let state = designEnvironment()
        if !replacingLocal, let local = state.local, local !== state.lastPresentationSource { return local }
        hyDesignContext = source
        state.lastPresentationSource = source
        return source
    }

    /// 当前生效的配置，按视图、祖先、窗口、应用默认的顺序查找。
    var hyResolvedDesignContext: HYDesignContext {
        var node: UIView? = self
        while let current = node {
            if let local = current.hyDesignContext { return local }
            node = current.superview
        }
        return window?.hyDesignContext ?? .shared
    }

    /// 获取随视图层级变化的订阅源。组件自己转发生命周期时无需额外的窗口观察视图。
    func hyDesignSource(tracksHierarchy: Bool = true) -> HYDesignContext {
        let state = designEnvironment()
        if let source = state.source {
            source.follow(hyResolvedDesignContext)
            return source
        }
        let source = hyResolvedDesignContext.child()
        state.source = source
        if tracksHierarchy {
            let observer = DesignWindowObserver(frame: .zero)
            observer.isUserInteractionEnabled = false
            observer.accessibilityElementsHidden = true
            addSubview(observer)
        }
        return source
    }

    /// 自定义组件应在 didMoveToSuperview 和 didMoveToWindow 中调用。
    func hyRefreshDesignContext() {
        existingEnvironment?.source?.follow(hyResolvedDesignContext)
    }

    private var existingEnvironment: DesignEnvironment? {
        objc_getAssociatedObject(self, &DesignEnvironment.key) as? DesignEnvironment
    }

    private func designEnvironment() -> DesignEnvironment {
        if let state = existingEnvironment { return state }
        let state = DesignEnvironment()
        objc_setAssociatedObject(self, &DesignEnvironment.key, state, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return state
    }

    private func refreshDesignSubtree() {
        hyRefreshDesignContext()
        for child in subviews where child.hyDesignContext == nil { child.refreshDesignSubtree() }
    }
}
