import Foundation

/// 一个作用域对应一个存储键。只保存用户选择，主题内容和翻译由当前版本的资源提供。
public struct HYDesignPreferences {
    private let defaults: UserDefaults
    private let key: String
    private let themes: [String: HYDesign]

    /// 为可选主题提供稳定标识。窗口或账号应使用各自的 key。
    public init(defaults: UserDefaults = .standard, key: String = "HYUIKit.design.v1",
                themes: [String: HYDesign] = [:]) {
        self.defaults = defaults
        self.key = key
        self.themes = themes
    }

    /// 删除已保存的选择。要同时刷新正在使用的界面，调用对应 context 的 reset()。
    public func clear() {
        defaults.removeObject(forKey: key)
    }

    func load() -> HYDesignContext.Overrides {
        var result = HYDesignContext.Overrides()
        guard let record = defaults.dictionary(forKey: key) else { return result }
        if let id = record["theme"] as? String { result.theme = themes[id] }
        if let mode = record["appearance"] as? String { result.appearance = HYDesign.Scheme(rawValue: mode) }
        if let scale = record["fontScale"] as? Double, scale.isFinite, (0.75...2).contains(scale) {
            result.fontScale = CGFloat(scale)
        }
        if let language = record["language"] as? String {
            let direction = (record["direction"] as? String).flatMap(HYLocalization.Direction.init(rawValue:))
            result.localization = HYLocalization(language, direction: direction ?? .automatic)
        }
        return result
    }

    func save(_ overrides: HYDesignContext.Overrides) {
        var record: [String: Any] = [:]
        if let theme = overrides.theme {
            // 同一设计包注册了多个别名时，确保每次写入选择相同的标识。
            record["theme"] = themes.keys.sorted().first { themes[$0] == theme }
        }
        record["appearance"] = overrides.appearance?.rawValue
        record["fontScale"] = overrides.fontScale.map(Double.init)
        if let localization = overrides.localization {
            record["language"] = localization.language
            record["direction"] = localization.direction.rawValue
        }
        if record.isEmpty { clear() }
        else { defaults.set(record, forKey: key) }
    }
}
