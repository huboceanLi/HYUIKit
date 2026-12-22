import Foundation

/// 存储空间的系统根目录。路径由当前应用容器解析，业务持久化时只需保存相对路径。
public enum HYStorageRoot: Sendable {
    /// 用户需要长期保留的文档。默认媒体目录位于 Documents/media。
    case documents
    /// 能重新生成或下载的内容，系统可能清理此目录。
    case caches
    /// 应用运行所需的内部持久化数据。
    case applicationSupport
    /// 短期使用的中间产物，例如上传前的压缩文件。
    case temporary
    /// 应用和扩展共同授权的 App Group。组件只管理容器内的 storage 子目录。
    case appGroup(String)

    /// 仅在模块内部注入系统容器查询，便于测试无签名环境下的成功和失败路径。
    typealias GroupResolver = @Sendable (String) -> URL?

    static let systemGroupResolver: GroupResolver = { identifier in
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }

    func resolve(using resolver: GroupResolver) throws -> URL {
        let directory: FileManager.SearchPathDirectory
        switch self {
        case .documents: directory = .documentDirectory
        case .caches: directory = .cachesDirectory
        case .applicationSupport: directory = .applicationSupportDirectory
        case .temporary: return FileManager.default.temporaryDirectory
        case .appGroup(let identifier):
            let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-")
            guard identifier.hasPrefix("group."), !identifier.hasSuffix("."), !identifier.contains(".."),
                  identifier.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
                throw HYStorageError.invalidAppGroupIdentifier
            }
            // 部分环境可能返回不可用的容器地址。不要尝试自行创建系统容器或改用本地目录。
            var isDirectory: ObjCBool = false
            guard let container = resolver(identifier), container.isFileURL,
                  FileManager.default.fileExists(atPath: container.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else {
                throw HYStorageError.appGroupUnavailable
            }
            return container
        }
        guard let url = FileManager.default.urls(for: directory, in: .userDomainMask).first else {
            throw HYStorageError.rootUnavailable
        }
        return url
    }
}
