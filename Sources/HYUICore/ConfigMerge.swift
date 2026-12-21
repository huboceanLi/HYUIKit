import Foundation

/// 对象按字段合并。调用方声明哪些路径允许增加动态键，其余路径严格校验。
public enum HYConfigMerge {
    /// 记录检测到的非法配置路径，方便宿主定位 JSON 错误。
    public struct Invalid: Error, CustomStringConvertible {
        /// 以点分隔的字段路径，例如 `components.toast.duration`。
        public let description: String

        /// 保存校验失败的位置。
        public init(_ path: String) { description = path }
    }

    /// 将项目或页面提供的差异叠加到已有值，保留未指定的字段。
    ///
    /// - Parameters:
    ///   - patch: 仅包含需要覆盖的字段。字典按层合并，数组和标量整体替换。
    ///   - base: 本次合并的基准，原始字典保持不变。
    ///   - allowsNewKey: 收到从根到新增键的完整路径，返回是否允许扩展该键。
    /// - Throws: 键为空、值为 `null` 或新增键未获允许时抛出 `Invalid`。
    /// - Returns: 合并后的字典。模型类型、数值范围和引用关系由上层继续校验。
    public static func apply(_ patch: [String: Any], to base: [String: Any],
                             allowsNewKey: ([String]) -> Bool) throws -> [String: Any] {
        func merge(_ existing: [String: Any], _ changes: [String: Any], _ path: [String]) throws -> [String: Any] {
            var result = existing
            for (key, value) in changes {
                let next = path + [key]
                guard !key.isEmpty, !(value is NSNull), existing[key] != nil || allowsNewKey(next) else {
                    throw Invalid(next.joined(separator: "."))
                }
                if let object = value as? [String: Any] {
                    // 新增字典也从空对象逐层校验，避免子字段绕过路径检查。
                    result[key] = try merge(existing[key] as? [String: Any] ?? [:], object, next)
                } else {
                    result[key] = value
                }
            }
            return result
        }
        return try merge(base, patch, [])
    }
}
