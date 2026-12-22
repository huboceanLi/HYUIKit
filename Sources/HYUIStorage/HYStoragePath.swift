import Foundation

/// 相对于当前存储空间的目录。所有变更都必须指向根目录下的子项。
public enum HYStoragePath: Hashable, Sendable {
    /// media 及其所有分类，包含业务自行建立的子目录。
    case mediaRoot
    /// 按媒体类型划分的目录，例如 `.media(.image)` 对应 media/image。
    case media(HYMediaType)
    /// 自定义相对目录，允许多级，例如 `.custom("chat/thumbnail")`。
    case custom(String)

    func components() throws -> [String] {
        switch self {
        case .mediaRoot: return ["media"]
        case .media(let type): return ["media", type.rawValue]
        case .custom(let path):
            guard !path.isEmpty else { throw HYStorageError.invalidPath }
            let parts = path.components(separatedBy: "/")
            for part in parts { try Self.validateName(part) }
            return parts
        }
    }

    /// 文件名只允许单个分量。按 UTF-8 字节检查分隔符，避免组合字符掩盖路径边界。
    static func validateName(_ name: String) throws {
        guard !name.isEmpty, name != ".", name != "..",
              !name.utf8.contains(0), !name.utf8.contains(UInt8(ascii: "/")), !name.utf8.contains(UInt8(ascii: "\\"))
        else { throw HYStorageError.invalidPath }
    }
}
