import Foundation

/// 仅保存模式或稳定语言标识。展示名称、资源目录和系统匹配结果均不写入偏好。
enum HYLanguageStorage {
    static func save(_ mode: HYLanguageMode, configuration: HYLocalizationConfiguration) {
        let value: String
        switch mode {
        case .system: value = "system"
        case .custom(let language): value = language.identifier
        }
        configuration.userDefaults.set(value, forKey: configuration.storageKey)
    }

    static func restore(_ configuration: HYLocalizationConfiguration) -> HYLanguageMode {
        guard let value = configuration.userDefaults.string(forKey: configuration.storageKey),
            value != "system"
        else { return .system }
        if let language = configuration.supportedLanguages.first(where: {
            HYLanguageMatcher.key($0.identifier) == HYLanguageMatcher.key(value)
        }) {
            return .custom(language)
        }
        // 新版本下架原语言后清理旧选择，防止以后重新上架时意外切回。
        save(.system, configuration: configuration)
        return .system
    }
}
