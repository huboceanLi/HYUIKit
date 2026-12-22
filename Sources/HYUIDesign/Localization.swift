import UIKit

/// 空标识跟随系统。按语言定位 .lproj，允许同一进程里的多个窗口使用不同语言。
public struct HYLocalization: Equatable {
    public enum Direction: String { case automatic, leftToRight, rightToLeft }
    public let language: String
    public let resolvedLanguage: String
    public let strings: [String: String]
    public let direction: Direction
    private let catalogs: [Bundle]

    public init(_ language: String = "", strings: [String: String] = [:], direction: Direction = .automatic) {
        self.language = language
        self.strings = strings
        self.direction = direction
        let selected = language.isEmpty ? Self.systemLanguage : language
        resolvedLanguage = selected
        catalogs = Self.catalogs(for: selected)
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

    /// 运行时词表优先。未找到资源时保留调用方传入的原文。
    public func text(_ key: String, fallback: String? = nil) -> String {
        if let value = strings[key] { return value }
        guard !key.isEmpty else { return fallback ?? key }
        return lookup(key)?.value ?? fallback ?? key
    }

    /// 带参数和复数的文案由 Foundation 处理，不把动态词表或用户输入当作格式串执行。
    func formatted(_ key: StaticString, defaultValue: String.LocalizationValue) -> String {
        let bundle = lookup(String(describing: key))?.bundle
        return String(localized: key, defaultValue: defaultValue, bundle: bundle,
                      locale: Locale(identifier: resolvedLanguage))
    }

    private func lookup(_ key: String) -> (bundle: Bundle, value: String)? {
        let missing = "\u{E000}HYUIKit.missing"
        for bundle in catalogs {
            let value = bundle.localizedString(forKey: key, value: missing, table: nil)
            if value != missing { return (bundle, value) }
        }
        return nil
    }

    private static var systemLanguage: String {
        let app = Bundle.main
        if let preferred = app.preferredLocalizations.first, preferred != "Base" { return preferred }
        return Locale.preferredLanguages.first ?? "en"
    }

    // 每次创建语言配置时定位一次资源包，组件刷新时只查询已选中的表。
    private static func catalogs(for language: String) -> [Bundle] {
        let sources = [Bundle.main, ResourceToken.bundle].compactMap { $0 }
        var result: [Bundle] = []
        func append(_ bundle: Bundle, _ identifier: String) {
            let normalized = identifier.replacingOccurrences(of: "_", with: "-").lowercased()
            let base = normalized.split(separator: "-").first
            let matching = bundle.localizations.filter {
                $0.lowercased().split(separator: "-").first == base
            }
            guard !matching.isEmpty else { return }
            let preferred = Bundle.preferredLocalizations(from: matching, forPreferences: [identifier])
            for name in [normalized, base.map(String.init), preferred.first?.lowercased()].compactMap({ $0 }) {
                guard let actual = matching.first(where: { $0.lowercased() == name }),
                      let url = bundle.url(forResource: actual, withExtension: "lproj"),
                      let localized = Bundle(url: url), !result.contains(localized) else { continue }
                result.append(localized)
            }
        }
        for bundle in sources { append(bundle, language) }
        for bundle in sources { append(bundle, bundle.developmentLocalization ?? "en") }
        return result
    }
}
