import UIKit
import HYSwiftSignalKit

/// 宿主提供当前语言的词表。缺少翻译时保留原文，不改写输入值等业务数据。
public struct HYLocalization: Equatable {
    public enum Direction { case automatic, leftToRight, rightToLeft }
    public let language: String
    public let strings: [String: String]
    public let direction: Direction

    public init(_ language: String = "", strings: [String: String] = [:], direction: Direction = .automatic) {
        self.language = language
        self.strings = strings
        self.direction = direction
    }

    public var semantic: UISemanticContentAttribute {
        switch direction {
        case .leftToRight: return .forceLeftToRight
        case .rightToLeft: return .forceRightToLeft
        case .automatic:
            guard !language.isEmpty else { return .unspecified }
            if #available(iOS 16, *) {
                return Locale.Language(identifier: language).characterDirection == .rightToLeft
                    ? .forceRightToLeft : .forceLeftToRight
            }
            return NSLocale.characterDirection(forLanguage: language) == .rightToLeft
                ? .forceRightToLeft : .forceLeftToRight
        }
    }
}

public struct HYDesignChanges: OptionSet {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let theme = Self(rawValue: 1 << 0)
    public static let appearance = Self(rawValue: 1 << 1)
    public static let font = Self(rawValue: 1 << 2)
    public static let language = Self(rawValue: 1 << 3)
    public static let direction = Self(rawValue: 1 << 4)
    public static let layout = Self(rawValue: 1 << 5)
    public static let motion = Self(rawValue: 1 << 6)
    public static let all: Self = [.theme, .appearance, .font, .language, .direction, .layout, .motion]
}

public struct HYDesignSnapshot: Equatable {
    public let design: HYDesign
    public let localization: HYLocalization

    public func text(_ key: String, fallback: String? = nil) -> String {
        localization.strings[key] ?? fallback ?? key
    }

    /// 只设置当前作用域，避免通过 UIAppearance 改变其他窗口。
    @MainActor public func apply(to view: UIView) {
        let mode = design.theme.mode
        view.overrideUserInterfaceStyle = mode == .system ? .unspecified : mode == .dark ? .dark : .light
        view.semanticContentAttribute = localization.semantic
    }

    public func changes(from old: Self) -> HYDesignChanges {
        var result: HYDesignChanges = []
        let previous = old.design
        if design.colors != previous.colors || design.semantic != previous.semantic ||
            design.theme.material != previous.theme.material { result.insert(.theme) }
        if design.theme.mode != previous.theme.mode { result.insert(.appearance) }
        if design.font != previous.font { result.insert(.font) }
        if localization.language != old.localization.language || localization.strings != old.localization.strings {
            result.insert(.language)
        }
        if localization.direction != old.localization.direction || localization.semantic != old.localization.semantic {
            result.insert(.direction)
        }
        if design.metrics != previous.metrics || design.components != previous.components { result.insert(.layout) }
        if design.animation != previous.animation { result.insert(.motion) }
        return result
    }
}

/// 释放或显式取消时停止接收更新。
public final class HYDesignObservation {
    fileprivate var disposable: Disposable?
    public func cancel() { disposable?.dispose(); disposable = nil }
    deinit { cancel() }
}

private final class DesignBindings {
    var observations: [String: HYDesignObservation] = [:]
}

/// 主线程上的配置源。每个子作用域只覆盖自己设置的字段，其余继续跟随父级。
@MainActor
public final class HYDesignContext {
    /// 应用级默认配置。显式的窗口、页面或组件配置优先。
    public static let shared = HYDesignContext()

    public struct Overrides {
        public var theme: HYDesign?
        public var appearance: HYDesign.Scheme?
        public var fontScale: CGFloat?
        public var localization: HYLocalization?
        public init() {}
    }

    private static var bindingsKey: UInt8 = 0
    private let initial: HYDesignSnapshot
    private var parent: HYDesignContext?
    private struct Event: Equatable {
        let snapshot: HYDesignSnapshot
        let changes: HYDesignChanges
    }
    private let values: ValuePromise<Event>
    private var overrides = Overrides()
    private var publishing = false
    private var pending = false
    public private(set) var snapshot: HYDesignSnapshot

    public convenience init(design: HYDesign = .current, localization: HYLocalization = .init()) {
        self.init(initial: .init(design: design, localization: localization), parent: nil)
    }

    private init(initial: HYDesignSnapshot, parent: HYDesignContext?) {
        self.parent = parent
        self.initial = initial
        snapshot = initial
        values = ValuePromise(Event(snapshot: initial, changes: .all))
        if let parent { subscribeToParent(parent) }
    }

    public func child() -> HYDesignContext { HYDesignContext(initial: snapshot, parent: self) }

    // 视图移动时保留已有订阅，只替换上游。避免误把自身或自己的子级作为上游。
    func follow(_ source: HYDesignContext) {
        guard parent !== source else { return }
        var ancestor: HYDesignContext? = source
        while let current = ancestor {
            guard current !== self else { return }
            ancestor = current.parent
        }
        parent = source
        subscribeToParent(source)
    }

    private func subscribeToParent(_ source: HYDesignContext) {
        source.bind(self, key: "HYDesign.parent") { child, _, changes in
            // 同一上游的后续通知可以复用差异。首次订阅和更换上游要和原快照比较。
            child.publish(inheriting: changes == .all ? nil : changes)
        }
    }

    /// 一次事务最多发一份快照。清空字段恢复继承。
    public func update(_ edit: (inout Overrides) -> Void) {
        var next = overrides
        edit(&next)
        if let scale = next.fontScale {
            next.fontScale = scale.isFinite ? min(2, max(0.75, scale)) : overrides.fontScale
        }
        overrides = next
        publish()
    }

    /// 已设置本地偏好时，即使值与父级一致，也会继续保留该选择。
    public var hasOverrides: Bool {
        overrides.theme != nil || overrides.appearance != nil ||
            overrides.fontScale != nil || overrides.localization != nil
    }

    public func reset() { update { $0 = .init() } }

    private func publish(inheriting changes: HYDesignChanges? = nil) {
        pending = true
        guard !publishing else { return }
        publishing = true
        var inherited = changes
        defer { publishing = false }
        // 订阅回调内再次修改配置时，先将当前版本分发完，避免旧值覆盖新值。
        while pending {
            pending = false
            let base = parent?.snapshot ?? initial
            if let changes = inherited, !hasOverrides {
                inherited = nil
                snapshot = base
                values.set(Event(snapshot: base, changes: changes))
                continue
            }
            inherited = nil
            var design = overrides.theme ?? base.design
            if let mode = overrides.appearance { design.theme.mode = mode }
            else if parent != nil { design.theme.mode = base.design.theme.mode }
            if let scale = overrides.fontScale { design.font.scale = scale }
            else if parent != nil { design.font.scale = base.design.font.scale }
            let next = HYDesignSnapshot(design: design, localization: overrides.localization ?? base.localization)
            // 每个版本只比较一次词表和设计包，订阅者共享同一份差异。
            let changes = next.changes(from: snapshot)
            guard !changes.isEmpty else { continue }
            snapshot = next
            values.set(Event(snapshot: next, changes: changes))
        }
    }

    /// 同步发送当前值，首次差异为 all。调用者持有返回的订阅。
    public func observe(_ apply: @escaping (HYDesignSnapshot, HYDesignChanges) -> Void) -> HYDesignObservation {
        let token = HYDesignObservation()
        subscribe(token, apply)
        return token
    }

    private func subscribe(_ token: HYDesignObservation,
                           _ apply: @escaping (HYDesignSnapshot, HYDesignChanges) -> Void) {
        var initial = true
        token.disposable = values.get().start(next: { event in
            let changes: HYDesignChanges = initial ? .all : event.changes
            initial = false
            apply(event.snapshot, changes)
        })
    }

    /// 使用回调的第一个参数访问对象，避免闭包强持有它。同一对象、同一 key 自动替换旧订阅。
    public func bind<Owner: AnyObject>(_ owner: Owner, key: String = "default",
                                       _ apply: @escaping (Owner, HYDesignSnapshot, HYDesignChanges) -> Void) {
        let bag = objc_getAssociatedObject(owner, &Self.bindingsKey) as? DesignBindings ?? DesignBindings()
        objc_setAssociatedObject(owner, &Self.bindingsKey, bag, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        bag.observations[key] = nil
        let token = HYDesignObservation()
        bag.observations[key] = token
        subscribe(token) { [weak owner] snapshot, changes in
            if let owner { apply(owner, snapshot, changes) }
        }
    }

    public static func unbind(_ owner: AnyObject, key: String = "default") {
        (objc_getAssociatedObject(owner, &bindingsKey) as? DesignBindings)?.observations[key] = nil
    }

    /// 常规标签按差异更新，固定字号继续忽略系统和应用内缩放。
    public func label(_ key: String, _ spec: HYFont.Spec, color: HYColor = .textPrimary) -> UILabel {
        let label = snapshot.design.label(snapshot.text(key), spec, color: color)
        bind(label, key: "HYDesign.label") { label, value, changes in
            if !key.isEmpty, changes.contains(.language) { label.text = value.text(key) }
            if changes.contains(.theme) { label.textColor = value.design.color(color) }
            if changes.contains(.font) {
                label.font = value.design.font(spec)
                label.adjustsFontForContentSizeCategory = value.design.fonts.dynamicType && !spec.fixed
            }
            value.apply(to: label)
        }
        return label
    }

    public func attach(to window: UIWindow) {
        window.hyDesignContext = self
    }
}
