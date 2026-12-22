import Foundation

/// 业务可接入自己的语言包缓存。查询同步执行，请在调用前完成下载和解析，并保证并发读取安全。
public protocol HYLocalizationProvider {
    /// 缺失时返回 nil 以继续兜底。空字符串和与 key 相同的翻译均视为有效结果。
    func localizedString(forKey key: String, language: HYLanguage) -> String?
}

/// 从业务提供的内存词表查询。外层键为 resourceIdentifier，内层键为文案 key。
public struct HYDictionaryLocalizationProvider: HYLocalizationProvider {
    private let translations: [String: [String: String]]

    public init(translations: [String: [String: String]]) {
        self.translations = translations
    }

    public func localizedString(forKey key: String, language: HYLanguage) -> String? {
        translations[language.resourceIdentifier]?[key]
    }
}

/// 读取宿主或资源包内的「语言.lproj/表名.strings」。不会更改主 Bundle 的语言设置。
public struct HYBundleLocalizationProvider: HYLocalizationProvider {
    private let bundle: Bundle
    private let tableName: String
    private let missing = UUID().uuidString

    /// tableName 不含 .strings 后缀，默认使用系统的 Localizable 表。
    public init(bundle: Bundle = .main, tableName: String = "Localizable") {
        self.bundle = bundle
        self.tableName = tableName
    }

    public func localizedString(forKey key: String, language: HYLanguage) -> String? {
        let name = language.resourceIdentifier
        // 直接进入目标语言目录，避免系统先替业务选用其他语言的同名表。
        guard !name.isEmpty, !name.contains("/"),
            let url = bundle.resourceURL?.appendingPathComponent(name + ".lproj", isDirectory: true),
            let localizedBundle = Bundle(url: url)
        else { return nil }
        let value = localizedBundle.localizedString(forKey: key, value: missing, table: tableName)
        return value == missing ? nil : value
    }
}
