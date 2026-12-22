import Foundation

/// 沙盒内的独立存储空间。路径查询不创建业务目录，文件操作在共享的串行执行器上完成。
/// App Group 的磁盘操作还通过系统文件协调器跨进程协调。直接使用返回的 URL 读写时需由调用方协调。
public struct HYStorage: Sendable {
    /// 默认使用 Documents，例如 `.media(.voice)` 对应 Documents/media/voice。
    public static let shared = HYStorage()

    private let root: HYStorageRoot
    private var scope: [String]
    private var groupResolver = HYStorageRoot.systemGroupResolver

    /// 使用系统提供的根目录，不创建任何文件。App Group 在首次获取路径或操作文件时解析授权。
    /// 如需在构造时检查系统是否能解析共享组，请使用 `appGroup(_:subdirectory:)`。
    public init(root: HYStorageRoot = .documents) {
        self.root = root
        if case .appGroup = root {
            scope = ["storage"]
        } else {
            scope = []
        }
    }

    /// 在系统根目录下隔离业务空间。App Group 子目录统一位于 storage 下，可省略开头的 storage/。
    /// 相对路径无效时抛出 `HYStorageError.invalidPath`。
    public init(root: HYStorageRoot = .documents, subdirectory: String) throws {
        self.init(root: root)
        let parts = try HYStoragePath.custom(subdirectory).components()
        // 兼容显式传入 storage 或 storage/子目录，其他相对路径也始终位于 storage 内。
        if case .appGroup = root, parts.first == "storage" {
            scope = parts
        } else {
            scope += parts
        }
    }

    /// 打开 App Group 共享空间。主应用和扩展须使用同一标识及子目录。
    /// - Parameters:
    ///   - identifier: 由宿主配置的 App Group 标识，例如 `group.com.example.shared`。
    ///   - subdirectory: 相对于 storage 的可选子目录，例如 `avatar`。省略时直接使用 storage。
    /// - Throws: 标识无效、系统未返回共享容器或子目录不合法时抛出错误，绝不回退到普通沙盒。
    public static func appGroup(_ identifier: String, subdirectory: String? = nil) throws -> HYStorage {
        try appGroup(identifier, subdirectory: subdirectory, resolver: HYStorageRoot.systemGroupResolver)
    }

    static func appGroup(
        _ identifier: String, subdirectory: String? = nil, resolver: @escaping HYStorageRoot.GroupResolver
    ) throws -> HYStorage {
        let root = HYStorageRoot.appGroup(identifier)
        var storage = try subdirectory.map { try HYStorage(root: root, subdirectory: $0) } ?? HYStorage(root: root)
        storage.groupResolver = resolver
        _ = try storage.rootURL
        return storage
    }

    /// 当前业务空间的根 URL。共享空间的返回值始终位于组容器的 storage 目录下。
    public var rootURL: URL {
        get throws { try location().rootURL }
    }

    /// 计算目标目录 URL，允许目录尚不存在。实际读写时才检查磁盘上的类型和符号链接。
    public func url(for path: HYStoragePath) throws -> URL {
        try location().url(for: path)
    }

    /// 计算单个文件的 URL。多级目录通过 `path` 指定，文件名中不能包含路径分隔符。
    public func fileURL(named name: String, in path: HYStoragePath) throws -> URL {
        try location().fileURL(named: name, in: path)
    }

    /// 依次创建缺失的父目录和目标目录。已有同名目录时可重复调用。
    public func createDirectory(_ path: HYStoragePath) async throws {
        try await access(.write) { location in
            _ = try location.directory(path, create: true)
        }
    }

    /// 仅查询目录。路径缺失返回 false，遇到普通文件或符号链接时抛出错误。
    public func exists(_ path: HYStoragePath) async throws -> Bool {
        try await access(.read) { location in try location.directory(path) != nil }
    }

    /// 判断普通文件是否存在，不创建父目录。
    public func fileExists(named name: String, in path: HYStoragePath) async throws -> Bool {
        try await access(.read) { location in try location.existingFile(name, in: path) != nil }
    }

    /// 返回直接子目录和普通文件，包含隐藏项，按名称排序。目录缺失时返回空数组。
    public func contents(of path: HYStoragePath) async throws -> [URL] {
        try await access(.read) { location in
            guard let folder = try location.directory(path) else { return [] }
            let entries = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            return try entries.filter { url in
                try Task.checkCancellation()
                let type = try location.itemType(at: url)
                return type == .typeDirectory || type == .typeRegular
            }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        }
    }

    /// 原子写入并返回文件 URL。自动创建目录，已有普通文件时替换其内容。
    @discardableResult
    public func save(_ data: Data, named name: String, in path: HYStoragePath) async throws -> URL {
        try await access(.write) { location in
            let url = try location.fileURL(named: name, in: path)
            _ = try location.directory(path, create: true)
            _ = try location.isRegularFile(at: url)
            try Task.checkCancellation()
            try data.write(to: url, options: .atomic)
            return url
        }
    }

    /// 读取完整文件。视频等大文件建议通过 `fileURL(named:in:)` 配合流式读取。
    public func read(named name: String, in path: HYStoragePath) async throws -> Data {
        try await access(.read) { location in
            guard let url = try location.existingFile(name, in: path) else { throw HYStorageError.fileNotFound }
            return try Data(contentsOf: url)
        }
    }

    /// 仅删除指定的普通文件，缺失时无需处理。文件名指向目录时拒绝递归删除。
    public func removeFile(named name: String, in path: HYStoragePath) async throws {
        try await access(.write) { location in
            guard let url = try location.existingFile(name, in: path) else { return }
            try FileManager.default.removeItem(at: url)
        }
    }

    /// 清空目录并保留目录本身。可传入上传中的文件或子目录 URL，其所在的父目录也会保留。
    /// 不存在的目录不会被创建。取消或出错时，已经完成的删除不会回滚。
    public func clear(_ path: HYStoragePath, excluding protectedURLs: [URL] = []) async throws {
        try await access(.write) { location in
            guard let folder = try location.directory(path) else { return }
            try StorageTree.clear(folder, excluding: protectedURLs)
        }
    }

    /// 删除目标目录及其内容。目录不存在时无需处理，不能通过空路径删除整个存储空间。
    public func removeDirectory(_ path: HYStoragePath) async throws {
        try await access(.write) { location in
            guard let folder = try location.directory(path) else { return }
            try StorageTree.clear(folder, excluding: [])
            try Task.checkCancellation()
            try FileManager.default.removeItem(at: folder)
        }
    }

    /// 统计单个普通文件，缺失时抛出 `HYStorageError.fileNotFound`。
    public func fileSize(
        named name: String, in path: HYStoragePath, mode: HYStorageSize.Mode = .logical
    ) async throws -> HYStorageSize {
        try await access(.read) { location in
            guard let url = try location.existingFile(name, in: path) else { throw HYStorageError.fileNotFound }
            return try StorageTree.fileSize(at: url, mode: mode)
        }
    }

    /// 递归统计普通文件。目录缺失时返回零值，遇到访问错误时抛出错误。
    public func size(of path: HYStoragePath, mode: HYStorageSize.Mode = .logical) async throws -> HYStorageSize {
        try await access(.read) { location in try location.measure(path, mode: mode) }
    }

    /// 分别统计五类媒体，缺失的分类也会返回零值。自定义目录请通过 `size(of:mode:)` 单独统计。
    public func mediaSizes(mode: HYStorageSize.Mode = .logical) async throws -> [HYMediaType: HYStorageSize] {
        try await access(.read) { location in
            var sizes: [HYMediaType: HYStorageSize] = [:]
            for type in HYMediaType.allCases {
                sizes[type] = try location.measure(.media(type), mode: mode)
            }
            return sizes
        }
    }
}

// MARK: - 磁盘访问前的逐级检查

private extension HYStorage {
    func location() throws -> StorageLocation {
        let url = try root.resolve(using: groupResolver)
        return StorageLocation(container: url, scope: scope)
    }

    /// 一次操作只解析一次根目录。协调回调内使用系统提供的 URL，避免重复获取或嵌套协调。
    func access<T: Sendable>(
        _ mode: StorageCoordinator.Access, _ operation: @Sendable (StorageLocation) throws -> T
    ) async throws -> T {
        try await StorageIO.shared.run {
            let location = try self.location()
            guard case .appGroup = root else { return try operation(location) }
            return try StorageCoordinator.coordinate(mode, in: location.container) { container in
                try operation(StorageLocation(container: container, scope: scope, isAppGroup: true))
            }
        }
    }
}

/// 单次访问使用的容器与目录范围。路径拼接和磁盘检查共用同一份相对目录。
private struct StorageLocation: Sendable {
    let container: URL
    let scope: [String]
    var isAppGroup = false

    var rootURL: URL {
        scope.reduce(container) { $0.appendingPathComponent($1, isDirectory: true) }
    }

    func url(for path: HYStoragePath) throws -> URL {
        try path.components().reduce(rootURL) { $0.appendingPathComponent($1, isDirectory: true) }
    }

    func fileURL(named name: String, in path: HYStoragePath) throws -> URL {
        try HYStoragePath.validateName(name)
        return try url(for: path).appendingPathComponent(name, isDirectory: false)
    }

    func measure(_ path: HYStoragePath, mode: HYStorageSize.Mode) throws -> HYStorageSize {
        guard let folder = try directory(path) else { return HYStorageSize() }
        return try StorageTree.size(of: folder, mode: mode)
    }

    /// 业务子目录也要检查，避免已有链接把后续读取、写入或删除重定向到其他位置。
    func directory(_ path: HYStoragePath, create: Bool = false) throws -> URL? {
        let components = try scope + path.components()
        var url = container
        for index in 0...components.count {
            try Task.checkCancellation()
            if index > 0 { url.appendPathComponent(components[index - 1], isDirectory: true) }
            let type = try itemType(at: url)
            // 系统负责创建共享容器；组件只允许创建其下的业务目录。
            if isAppGroup, index == 0, type != .typeDirectory { throw HYStorageError.appGroupUnavailable }
            if let type {
                guard type != .typeSymbolicLink else { throw HYStorageError.symbolicLink }
                guard type == .typeDirectory else { throw HYStorageError.notDirectory }
            } else {
                guard create else { return nil }
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            }
        }
        return url
    }

    func existingFile(_ name: String, in path: HYStoragePath) throws -> URL? {
        let url = try fileURL(named: name, in: path)
        guard try directory(path) != nil, try isRegularFile(at: url) else { return nil }
        return url
    }

    func isRegularFile(at url: URL) throws -> Bool {
        guard let type = try itemType(at: url) else { return false }
        guard type != .typeSymbolicLink else { throw HYStorageError.symbolicLink }
        guard type == .typeRegular else { throw HYStorageError.notRegularFile }
        return true
    }

    func itemType(at url: URL) throws -> FileAttributeType? {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            guard let type = attributes[.type] as? FileAttributeType else { throw HYStorageError.notRegularFile }
            return type
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        }
    }
}

/// 在共享 actor 内同步完成单次磁盘操作，避免同一组件内的清理与写入交错。
private actor StorageIO {
    static let shared = StorageIO()

    func run<T: Sendable>(_ operation: @Sendable () throws -> T) throws -> T {
        try Task.checkCancellation()
        return try operation()
    }
}
