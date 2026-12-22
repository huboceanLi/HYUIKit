import Foundation

/// 目录遍历只在 StorageIO 中执行。遍历包含隐藏项，遇到链接不进入其目标。
enum StorageTree {
    static func fileSize(at url: URL, mode: HYStorageSize.Mode) throws -> HYStorageSize {
        let count: Int?
        switch mode {
        case .logical:
            count = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        case .allocated:
            let values = try url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey])
            count = values.totalFileAllocatedSize ?? values.fileAllocatedSize
        }
        guard let count else { throw HYStorageError.sizeUnavailable }
        return HYStorageSize(bytes: Int64(count), fileCount: 1)
    }

    static func size(of folder: URL, mode: HYStorageSize.Mode) throws -> HYStorageSize {
        var total = HYStorageSize()
        var pending = [folder]
        while let current = pending.popLast() {
            try Task.checkCancellation()
            for url in try children(of: current) {
                try Task.checkCancellation()
                let values = try url.resourceValues(forKeys: typeKeys)
                if values.isSymbolicLink == true { continue }
                if values.isDirectory == true {
                    pending.append(url)
                } else if values.isRegularFile == true {
                    let file = try fileSize(at: url, mode: mode)
                    let (bytes, overflow) = total.bytes.addingReportingOverflow(file.bytes)
                    guard !overflow else { throw HYStorageError.sizeUnavailable }
                    total.bytes = bytes
                    total.fileCount += 1
                }
            }
        }
        return total
    }

    static func clear(_ folder: URL, excluding urls: [URL]) throws {
        // 整个受保护目录跳过遍历。单个受保护文件只保留通往它的目录，兄弟项仍可清理。
        let protected = try Set(urls.map { url -> String in
            guard url.isFileURL else { throw HYStorageError.invalidPath }
            return comparisonPath(url)
        })
        if !protected.isEmpty {
            let target = comparisonPath(folder)
            if protected.contains(where: { $0 == "/" || target == $0 || target.hasPrefix($0 + "/") }) { return }
        }
        _ = try clearChildren(of: folder, protected: protected)
    }

    /// 后序删除。返回 true 表示目录中仍有受保护的项目，父级不能直接递归删除它。
    private static func clearChildren(of folder: URL, protected: Set<String>) throws -> Bool {
        try Task.checkCancellation()
        var retained = false
        for url in try children(of: folder) {
            try Task.checkCancellation()
            if !protected.isEmpty, protected.contains(comparisonPath(url)) {
                retained = true
                continue
            }
            let values = try url.resourceValues(forKeys: typeKeys)
            if values.isSymbolicLink != true, values.isDirectory == true,
               try clearChildren(of: url, protected: protected) {
                retained = true
                continue
            }
            // 链接只删除链接自身。先清理子目录，使每个项目之间都能响应取消。
            try Task.checkCancellation()
            try FileManager.default.removeItem(at: url)
        }
        return retained
    }

    private static let typeKeys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey]

    private static func children(of folder: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(typeKeys))
    }

    /// 只用于排除项比较，统一系统路径别名，并保守地保护大小写不同的同名项。
    private static func comparisonPath(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path.lowercased()
    }
}
