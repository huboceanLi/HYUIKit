import Foundation
import HYUICore

// 通过本模块的类型定位框架或宿主 Bundle，再查找 Design 独立资源包。
final class ResourceToken {
    static let bundle: Bundle? = [Bundle(for: ResourceToken.self), Bundle.main].compactMap {
        $0.url(forResource: "HYUIDesignResources", withExtension: "bundle").flatMap(Bundle.init(url:))
    }.first
}

public extension HYDesign {
    /// 不传 design 的组件使用主 Bundle 的可选增量配置。只读快照在首次使用时初始化。
    ///
    /// 项目配置有误时记录原因并回到库默认值。库资源也无法读取时使用最小安全样式。
    /// 需要向开发者展示具体错误时，显式调用 `try HYDesign.load()`。
    static let current: HYDesign = {
        do { return try load() }
        catch {
            NSLog("HYUIDesign: %@，使用默认样式", String(describing: error))
            return (try? defaults()) ?? emergency
        }
    }()

    /// 仅加载组件库资源，不读取宿主配置。
    /// - Throws: 默认资源缺失、格式错误或校验失败。
    static func defaults() throws -> Self { try base.get().design }

    /// 显式路径可指向 JSON 文件或其所在目录。只有自动发现模式允许宿主不提供文件。
    ///
    /// - Parameter url: 传入 `nil` 时查找主 Bundle。传入目录时读取其下的 `HYUIConfig.json`。
    /// - Returns: 库默认值与宿主差异合并后的快照。此方法不会替换 `current`。
    /// - Throws: 指定路径不可读、JSON 无效或合并后的字段不符合约束。
    static func load(from url: URL? = nil) throws -> Self {
        guard let url else { return try load(bundle: .main) }
        let file = try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
            ? url.appendingPathComponent("HYUIConfig.json") : url
        return try load(overrides: Data(contentsOf: file))
    }

    /// 在指定资源包内查找宿主增量文件。没有该文件时使用库默认值，有文件但内容非法时抛错。
    static func load(bundle: Bundle) throws -> Self {
        guard let url = bundle.url(forResource: "HYUIConfig", withExtension: "json") else {
            return try defaults()
        }
        return try load(from: url)
    }

    /// 将一份 JSON 数据直接叠加到库默认值。需要继承当前项目设置时，使用实例方法 `applying(overrides:)`。
    static func load(overrides data: Data) throws -> Self {
        try merge(data, into: base.get().raw)
    }

    /// 叠加页面或窗口配置，继承当前项目全部已生效的字段，不改变原快照。
    ///
    /// 例如只把当前页面的按钮圆角改为 24 pt，并保留项目品牌色。
    /// ```swift
    /// let patch = Data(#"{"components":{"button":{"cornerRadius":24}}}"#.utf8)
    /// let page = try HYDesign.current.applying(overrides: patch)
    /// ```
    func applying(overrides data: Data) throws -> Self {
        try Self.merge(data, into: Self.object(JSONEncoder().encode(self)))
    }
}

private extension HYDesign {
    typealias Invalid = HYConfigMerge.Invalid
    typealias Object = [String: Any]

    // 固定字段由默认文件定义。仅颜色、语义映射、字体族等字典允许项目扩充键名。
    static func merge(_ data: Data, into source: Object) throws -> Self {
        let patch = try object(data)
        let raw = try HYConfigMerge.apply(patch, to: source) { path in
            switch path.first {
            case "colors":
                return path.count == 2 || (path.count == 3 && ["light", "dark"].contains(path[2]))
            case "semantic":
                return path.count == 2
            case "font":
                guard path.starts(with: ["font", "families"]) else { return false }
                return path.count == 3 || (path.count == 4 && ["regular", "medium", "semibold", "bold"].contains(path[3]))
            default: return false
            }
        }
        return try decode(raw)
    }

    // 缓存默认字典和已校验的快照，后续增量合并和默认读取都无需重新访问文件。
    static let base: Result<(raw: Object, design: HYDesign), Error> = Result {
        // 静态链接时资源通常位于 App，框架接入时也可能在框架内部。只在命名资源包中读取库默认值。
        guard let bundle = ResourceToken.bundle else { throw Invalid("HYUIDesignResources.bundle") }
        guard let file = bundle.url(forResource: "HYUIConfig", withExtension: "json") else {
            throw Invalid("HYUIDesignResources/HYUIConfig.json")
        }
        let raw = try object(Data(contentsOf: file))
        return (raw, try decode(raw))
    }

    static func object(_ data: Data) throws -> Object {
        guard let result = try JSONSerialization.jsonObject(with: data) as? Object else {
            throw Invalid("HYUIConfig.json")
        }
        return result
    }

    // 先完成合并，再统一解码和校验。新语义角色可以引用同一份增量文件刚添加的色值。
    static func decode(_ raw: Object) throws -> Self {
        let data = try JSONSerialization.data(withJSONObject: raw)
        let value = try JSONDecoder().decode(Self.self, from: data)
        try value.validate()
        return value
    }

    // 结构由 Codable 校验，这里补充版本、引用和取值范围等约束。
    func validate() throws {
        func check(_ condition: Bool, _ path: String) throws {
            if !condition { throw Invalid(path) }
        }
        try check(schemaVersion == 1, "schemaVersion")
        for (key, pair) in colors {
            for (mode, hex) in [("light", pair.light), ("dark", pair.dark)] {
                try check(hex.hasPrefix("#") && [7, 9].contains(hex.count) &&
                          hex.dropFirst().allSatisfy { $0.isHexDigit } && UInt32(hex.dropFirst(), radix: 16) != nil,
                          "colors.\(key).\(mode)")
            }
        }
        for (role, key) in semantic {
            try check(colors[key] != nil, "semantic." + role)
        }
        try check((0.75...2).contains(font.appScale), "font.scale")
        try check(font.defaultFamily == "system" || font.families[font.defaultFamily] != nil, "font.defaultFamily")
        for (name, weights) in font.families {
            try check(!weights.isEmpty && weights.values.allSatisfy { !$0.isEmpty }, "font.families." + name)
        }
        try check((0...3).contains(animation.duration), "animation.duration")
        try check((0...48).contains(metrics.margin), "metrics.margin")
        try check((0...64).contains(metrics.radius), "metrics.radius")
        try check((0...40).contains(metrics.spacing), "metrics.spacing")
        let a = components.alert, s = components.sheet, t = components.toast, b = components.button
        try check((0.3...1).contains(a.maxHeightRatio), "components.alert.maxHeightRatio")
        try check((200...900).contains(a.maxWidth), "components.alert.maxWidth")
        try check((44...96).contains(a.actions.height), "components.alert.actions.height")
        try check((0...40).contains(a.actions.spacing), "components.alert.actions.spacing")
        try check((200...1200).contains(s.maxWidth), "components.sheet.maxWidth")
        try check(s.cornerRadius == -1 || (0...64).contains(s.cornerRadius), "components.sheet.cornerRadius")
        try check((0...64).contains(s.panelCornerRadius), "components.sheet.panelCornerRadius")
        try check((44...96).contains(s.actions.height), "components.sheet.actions.height")
        try check((0...40).contains(s.actions.spacing), "components.sheet.actions.spacing")
        try check((1...6).contains(t.maxCount), "components.toast.maxCount")
        try check((0.5...30).contains(t.duration), "components.toast.duration")
        try check((44...96).contains(b.height), "components.button.height")
        try check(palette[b.backgroundColor] != nil, "components.button.backgroundColor")
        try check((44...96).contains(components.input.height), "components.input.height")
        for (name, radius) in [("alert", a.cornerRadius), ("toast", t.cornerRadius), ("button", b.cornerRadius)] {
            try check((0...64).contains(radius), "components.\(name).cornerRadius")
        }
    }
}
