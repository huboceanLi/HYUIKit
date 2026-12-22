import Foundation

/// 业务支持的一种语言。identifier 用于系统匹配和持久化，资源名可以独立于它。
public struct HYLanguage: Hashable {
    /// BCP 47 语言标识，例如 zh-Hans、en、ja。请勿使用展示名称作为标识。
    public let identifier: String
    /// 设置页面展示的名称，由业务决定是否使用该语言的原生写法。
    public let name: String
    /// 字典中的语言键或 .lproj 目录名（不含后缀），默认与 identifier 一致。
    public let resourceIdentifier: String

    public init(identifier: String, name: String, resourceIdentifier: String? = nil) {
        self.identifier = identifier
        self.name = name
        self.resourceIdentifier = resourceIdentifier ?? identifier
    }
}

/// 用户选择的模式。跟随系统时只持久化模式，每次启动重新匹配设备语言。
public enum HYLanguageMode: Equatable {
    case system
    case custom(HYLanguage)
}

/// 宿主提供的语言列表、兜底语言、文案来源及持久化位置。
public struct HYLocalizationConfiguration {
    public let supportedLanguages: [HYLanguage]
    public let fallbackLanguage: HYLanguage
    public let provider: HYLocalizationProvider
    public let userDefaults: UserDefaults
    public let storageKey: String

    /// 语言标识须唯一，兜底语言须包含在列表中。共享偏好可传入同一个 App Group 的 UserDefaults。
    public init(
        supportedLanguages: [HYLanguage], fallbackLanguage: HYLanguage,
        provider: HYLocalizationProvider, userDefaults: UserDefaults = .standard,
        storageKey: String = "HYUILocalization.languageMode"
    ) {
        self.supportedLanguages = supportedLanguages
        self.fallbackLanguage = fallbackLanguage
        self.provider = provider
        self.userDefaults = userDefaults
        self.storageKey = storageKey
    }
}
