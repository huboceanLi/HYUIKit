import Foundation

#if canImport(UIKit)
import UIKit
#endif

/// 管理语言偏好、系统匹配和资源查询。默认使用 shared，也可以为独立业务创建不同实例和存储键。
public final class HYLanguageManager: NSObject {
    public static let shared = HYLanguageManager()

    private struct State {
        let configuration: HYLocalizationConfiguration
        let mode: HYLanguageMode
        let systemLanguage: HYLanguage

        var currentLanguage: HYLanguage {
            switch mode {
            case .system: return systemLanguage
            case .custom(let language): return language
            }
        }
    }

    // 状态只在主线程发布。后台同步查词时一次读取完整快照，调用业务 Provider 和通知时不持锁。
    private let lock = NSLock()
    private var state: State?
    private let preferences: () -> [String]

    private var snapshot: State? {
        lock.lock()
        defer { lock.unlock() }
        return state
    }

    /// 独立实例拥有自己的配置和通知来源，持久化隔离由配置中的 storageKey 决定。
    public override convenience init() {
        self.init(preferences: { Locale.preferredLanguages })
    }

    /// 延迟读取偏好，便于在系统区域变化或应用恢复活跃时重新匹配。
    internal init(preferences: @escaping () -> [String]) {
        self.preferences = preferences
        super.init()
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(environmentChanged(_:)),
            name: NSLocale.currentLocaleDidChangeNotification, object: nil)
        #if canImport(UIKit)
        center.addObserver(
            self, selector: #selector(environmentChanged(_:)),
            name: UIApplication.didBecomeActiveNotification, object: nil)
        #endif
    }

    /// 配置完成前语言列表为空，当前语言和兜底语言为 nil，查词仍可使用默认文案。
    public var supportedLanguages: [HYLanguage] { snapshot?.configuration.supportedLanguages ?? [] }
    public var fallbackLanguage: HYLanguage? { snapshot?.configuration.fallbackLanguage }
    public var currentLanguage: HYLanguage? { snapshot?.currentLanguage }
    /// 根据系统偏好匹配到的支持语言，即使用户已手动选定语言也可查询。
    public var systemLanguage: HYLanguage? { snapshot?.systemLanguage }
    public var mode: HYLanguageMode { snapshot?.mode ?? .system }
    public var isFollowingSystem: Bool { mode == .system }

    /// 安装业务配置并恢复用户选择。标识重复、缺少兜底语言或存储键为空时返回 false，保留原配置。
    @MainActor @discardableResult
    public func configure(_ configuration: HYLocalizationConfiguration) -> Bool {
        let languages = configuration.supportedLanguages
        let keys = languages.map { HYLanguageMatcher.key($0.identifier) }
        let whitespace = CharacterSet.whitespacesAndNewlines
        guard !configuration.storageKey.trimmingCharacters(in: whitespace).isEmpty,
            languages.contains(configuration.fallbackLanguage),
            keys.allSatisfy({ !$0.isEmpty && $0 != "system" && $0.rangeOfCharacter(from: whitespace) == nil }),
            Set(keys).count == keys.count,
            languages.allSatisfy({ !$0.resourceIdentifier.trimmingCharacters(in: whitespace).isEmpty })
        else { return false }
        restore(configuration)
        return true
    }

    /// 仅接受业务已注册的语言。重选同一模式不重复发通知，切回系统模式时立即重新匹配。
    @MainActor @discardableResult
    public func setLanguage(_ mode: HYLanguageMode) -> Bool {
        guard let configuration = snapshot?.configuration else { return false }
        if case .custom(let language) = mode,
            !configuration.supportedLanguages.contains(language)
        {
            return false
        }
        HYLanguageStorage.save(mode, configuration: configuration)
        apply(configuration, mode: mode, force: false)
        return true
    }

    /// 自定义语言包内容更新或其他进程写入共享偏好后调用。即使语言不变，也会通知页面重新查词。
    @MainActor public func reload() {
        guard let configuration = snapshot?.configuration else { return }
        restore(configuration)
    }

    /// 宿主也可以主动核对系统偏好。手动模式保留用户选择，不因设备语言改变而切换文案。
    @MainActor public func refreshSystemLanguage() {
        guard let current = snapshot else { return }
        apply(current.configuration, mode: current.mode, force: false)
    }

    @objc private func environmentChanged(_ notification: Notification) {
        Task { @MainActor [weak self] in self?.refreshSystemLanguage() }
    }

    @MainActor private func restore(_ configuration: HYLocalizationConfiguration) {
        let mode = HYLanguageStorage.restore(configuration)
        apply(configuration, mode: mode, force: true)
    }

    @MainActor private func apply(_ configuration: HYLocalizationConfiguration, mode: HYLanguageMode, force: Bool) {
        let system =
            HYLanguageMatcher.match(preferences(), in: configuration.supportedLanguages)
            ?? configuration.fallbackLanguage
        let next = State(configuration: configuration, mode: mode, systemLanguage: system)
        lock.lock()
        let previous = state
        state = next
        lock.unlock()
        guard force || previous?.currentLanguage != next.currentLanguage || previous?.mode != mode else { return }
        NotificationCenter.default.post(name: .languageDidChange, object: self)
    }

    /// 指定语言只影响本次查询。依次使用目标语言、兜底语言、默认文案和原始 key。
    public func localized(_ key: String, language: HYLanguage? = nil, defaultValue: String? = nil) -> String {
        guard let current = snapshot else { return defaultValue ?? key }
        let configuration = current.configuration
        let target = language ?? current.currentLanguage
        let provider = configuration.provider
        if let text = provider.localizedString(forKey: key, language: target) { return text }
        if target != configuration.fallbackLanguage,
            let text = provider.localizedString(forKey: key, language: configuration.fallbackLanguage)
        {
            return text
        }
        return defaultValue ?? key
    }

    /// 在主线程订阅后续变化。保留返回的令牌，释放或调用 cancel() 即可停止监听。
    @MainActor public func observe(_ handler: @escaping (HYLanguage) -> Void) -> HYLocalizationObserver {
        HYLocalizationObserver(manager: self, handler: handler)
    }
}
