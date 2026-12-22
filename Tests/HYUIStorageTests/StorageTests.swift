import Foundation
@testable import HYUIStorage
import XCTest

final class StorageTests: XCTestCase {
    /// 每个用例独享一个临时空间，绝不清空系统临时目录。
    private func makeStorage() throws -> HYStorage {
        let storage = try HYStorage(root: .temporary, subdirectory: "StorageTests-" + UUID().uuidString)
        let folder = try storage.rootURL
        addTeardownBlock {
            if FileManager.default.fileExists(atPath: folder.path) {
                try FileManager.default.removeItem(at: folder)
            }
        }
        return storage
    }

    func testRootAndMediaPathsDoNotCreateDirectories() throws {
        let documents = try XCTUnwrap(FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first)
        XCTAssertEqual(try HYStorage.shared.rootURL.path, documents.path)
        let storage = try makeStorage()
        let root = try storage.rootURL
        for type in HYMediaType.allCases {
            let folder = try storage.url(for: .media(type))
            XCTAssertEqual(folder.path, root.appendingPathComponent("media/" + type.rawValue).path)
        }
        let url = try storage.fileURL(named: "预览 #1.txt", in: .custom("chat/preview"))
        XCTAssertEqual(url.lastPathComponent, "预览 #1.txt")
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }

    func testInvalidPathsCannotTargetRootOrParent() throws {
        let storage = try makeStorage()
        for path in ["", ".", "..", "/media", "a/../b", "a//b", "a/", "a/./b", "a\\b", "a\0b"] {
            XCTAssertThrowsError(try storage.url(for: .custom(path))) {
                XCTAssertEqual($0 as? HYStorageError, .invalidPath)
            }
            XCTAssertThrowsError(try HYStorage(root: .temporary, subdirectory: path))
        }
        for name in ["", ".", "..", "a/b", "../file", "/file"] {
            XCTAssertThrowsError(try storage.fileURL(named: name, in: .media(.file)))
        }
    }

    func testSaveReplaceReadAndRemove() async throws {
        let storage = try makeStorage()
        let path = HYStoragePath.custom("chat/preview")
        let url = try await storage.save(Data([1, 2, 3]), named: "preview.bin", in: path)
        XCTAssertEqual(url, try storage.fileURL(named: "preview.bin", in: path))
        try await storage.save(Data([4]), named: "preview.bin", in: path)
        let data = try await storage.read(named: "preview.bin", in: path)
        XCTAssertEqual(data, Data([4]))
        let size = try await storage.fileSize(named: "preview.bin", in: path)
        XCTAssertEqual(size.bytes, 1)
        XCTAssertEqual(size.fileCount, 1)
        try await storage.removeFile(named: "preview.bin", in: path)
        try await storage.removeFile(named: "preview.bin", in: path)
        let exists = try await storage.fileExists(named: "preview.bin", in: path)
        XCTAssertFalse(exists)
        do {
            _ = try await storage.read(named: "preview.bin", in: path)
            XCTFail("读取已删除的文件应失败")
        } catch HYStorageError.fileNotFound {}
    }

    func testMissingDirectoriesStayMissing() async throws {
        let storage = try makeStorage()
        let size = try await storage.size(of: .mediaRoot)
        let items = try await storage.contents(of: .mediaRoot)
        XCTAssertEqual(size.bytes, 0)
        XCTAssertEqual(size.fileCount, 0)
        XCTAssertTrue(items.isEmpty)
        try await storage.clear(.mediaRoot)
        try await storage.removeDirectory(.mediaRoot)
        XCTAssertFalse(FileManager.default.fileExists(atPath: try storage.rootURL.path))
    }

    func testMediaBreakdownIncludesNestedAndHiddenFiles() async throws {
        let storage = try makeStorage()
        try await storage.save(Data(repeating: 1, count: 1_000), named: "clip", in: .media(.voice))
        let url = try await storage.save(Data([2, 3]), named: ".preview", in: .custom("media/image/small"))
        try await storage.save(Data(), named: "empty", in: .media(.image))
        try await storage.save(Data([0]), named: "extra", in: .custom("media/custom"))
        let sizes = try await storage.mediaSizes()
        XCTAssertEqual(sizes.count, 5)
        XCTAssertEqual(sizes[.image]?.bytes, 2)
        XCTAssertEqual(sizes[.image]?.fileCount, 2)
        XCTAssertEqual(sizes[.voice]?.kilobytes, 1)
        XCTAssertEqual(sizes[.video]?.bytes, 0)
        let total = try await storage.size(of: .mediaRoot)
        XCTAssertEqual(total.bytes, 1_003)
        XCTAssertEqual(total.fileCount, 4)
        XCTAssertFalse(total.formatted.isEmpty)
        let values = try url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey])
        let expected = try XCTUnwrap(values.totalFileAllocatedSize ?? values.fileAllocatedSize)
        let allocated = try await storage.size(of: .custom("media/image/small"), mode: .allocated)
        XCTAssertEqual(allocated.bytes, Int64(expected))
    }

    func testClearPreservesExcludedFilesDirectoriesAndSiblingsOutsideTarget() async throws {
        let storage = try makeStorage()
        try await storage.createDirectory(.media(.image))
        try await storage.createDirectory(.media(.image))
        let kept = try await storage.save(Data([1]), named: "active", in: .media(.image))
        let pending = try storage.url(for: .media(.video))
        try await storage.save(Data([2]), named: "other", in: .media(.image))
        try await storage.save(Data([3]), named: "upload", in: .media(.video))
        try await storage.save(Data([4]), named: "done", in: .media(.voice))
        try await storage.save(Data([5]), named: "export", in: .custom("exports"))
        try await storage.clear(.mediaRoot, excluding: [kept, pending])
        let items = try await storage.contents(of: .mediaRoot)
        XCTAssertEqual(items.map(\.lastPathComponent), ["image", "video"])
        let remaining = try await storage.size(of: .mediaRoot)
        XCTAssertEqual(remaining.bytes, 2)
        let data = try await storage.read(named: "active", in: .media(.image))
        XCTAssertEqual(data, Data([1]))
        try await storage.clear(.mediaRoot)
        let retained = try await storage.exists(.mediaRoot)
        XCTAssertTrue(retained)
        try await storage.removeDirectory(.mediaRoot)
        let removed = try await storage.exists(.mediaRoot)
        XCTAssertFalse(removed)
        let sibling = try await storage.fileExists(named: "export", in: .custom("exports"))
        XCTAssertTrue(sibling)
    }

    func testFileAndDirectoryOperationsCannotReplaceEachOther() async throws {
        let storage = try makeStorage()
        try await storage.createDirectory(.media(.file))
        do {
            try await storage.removeFile(named: "file", in: .mediaRoot)
            XCTFail("删除文件不能删除同名目录")
        } catch HYStorageError.notRegularFile {}
        try await storage.save(Data([1]), named: "sample", in: .media(.file))
        do {
            try await storage.createDirectory(.custom("media/file/sample/subfolder"))
            XCTFail("不能在普通文件中创建子目录")
        } catch HYStorageError.notDirectory {}
    }

    func testCancelledCleanupLeavesFilesUntouched() async throws {
        let storage = try makeStorage()
        try await storage.save(Data([1]), named: "pending", in: .media(.file))
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await storage.clear(.mediaRoot)
        }
        do {
            try await task.value
            XCTFail("已取消的任务不应开始清理")
        } catch is CancellationError {}
        let exists = try await storage.fileExists(named: "pending", in: .media(.file))
        XCTAssertTrue(exists)
    }

    func testWorkspaceIsolationAndConcurrentWrites() async throws {
        let parent = try makeStorage()
        let name = try parent.rootURL.lastPathComponent
        let first = try HYStorage(root: .temporary, subdirectory: name + "/first")
        let second = try HYStorage(root: .temporary, subdirectory: name + "/second")
        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0..<10 {
                group.addTask {
                    _ = try await first.save(Data([1]), named: "file-\(index)", in: .media(.file))
                }
            }
            try await group.waitForAll()
        }
        try await second.save(Data([2]), named: "file-0", in: .media(.file))
        let count = try await first.size(of: .mediaRoot)
        XCTAssertEqual(count.fileCount, 10)
        try await first.removeDirectory(.mediaRoot)
        let data = try await second.read(named: "file-0", in: .media(.file))
        XCTAssertEqual(data, Data([2]))
    }

    func testSymbolicLinkCannotRedirectWritesOrCleanup() async throws {
        let storage = try makeStorage()
        try await storage.createDirectory(.mediaRoot)
        try await storage.save(Data([42]), named: "source", in: .custom("outside"))
        let target = try storage.url(for: .custom("outside"))
        let link = try storage.fileURL(named: "alias", in: .mediaRoot)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        do {
            try await storage.save(Data(), named: "source", in: .custom("media/alias"))
            XCTFail("不应通过符号链接写入")
        } catch HYStorageError.symbolicLink {}
        do {
            try await storage.removeDirectory(.custom("media/alias"))
            XCTFail("显式删除目录时应拒绝符号链接")
        } catch HYStorageError.symbolicLink {}
        let size = try await storage.size(of: .mediaRoot)
        XCTAssertEqual(size.fileCount, 0)
        try await storage.clear(.mediaRoot)
        let original = try await storage.read(named: "source", in: .custom("outside"))
        XCTAssertEqual(original, Data([42]))
    }
}

// MARK: - App Group

extension StorageTests {
    /// 仅替换系统的容器查询。目录协调、逐级校验和文件操作仍走正式实现。
    private func makeGroupContainer() throws -> URL {
        let folder = try makeStorage().rootURL
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    func testGroupRejectsInvalidIdentifiersAndUnavailableContainers() throws {
        for identifier in ["", "shared", "group.", "group..invalid", "group.test/other", "group.test "] {
            XCTAssertThrowsError(try HYStorage.appGroup(identifier)) {
                XCTAssertEqual($0 as? HYStorageError, .invalidAppGroupIdentifier)
            }
            XCTAssertThrowsError(try HYStorage(root: .appGroup(identifier)).rootURL) {
                XCTAssertEqual($0 as? HYStorageError, .invalidAppGroupIdentifier)
            }
        }
        XCTAssertThrowsError(try HYStorage.appGroup("group.example.shared", resolver: { _ in nil })) {
            XCTAssertEqual($0 as? HYStorageError, .appGroupUnavailable)
        }
        let missing = try makeStorage().rootURL
        XCTAssertThrowsError(try HYStorage.appGroup("group.example.shared", resolver: { _ in missing })) {
            XCTAssertEqual($0 as? HYStorageError, .appGroupUnavailable)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: missing.path))
        XCTAssertThrowsError(try HYStorage(root: .appGroup("group.example.shared"), subdirectory: "../Library")) {
            XCTAssertEqual($0 as? HYStorageError, .invalidPath)
        }
    }

    func testGroupURLUsesDedicatedDirectoryWithoutCreatingIt() async throws {
        let container = try makeGroupContainer()
        let group = try HYStorage.appGroup("group.example.shared") { _ in container }
        let scoped = try HYStorage.appGroup("group.example.shared", subdirectory: "workspace/demo") { _ in container }
        let explicit = try HYStorage.appGroup("group.example.shared", subdirectory: "storage/workspace/demo") { _ in container }
        XCTAssertEqual(try group.rootURL.path, container.appendingPathComponent("storage").path)
        XCTAssertEqual(try scoped.rootURL, try explicit.rootURL)
        XCTAssertEqual(try scoped.url(for: .media(.voice)).path,
                       container.appendingPathComponent("storage/workspace/demo/media/voice").path)
        let size = try await group.size(of: .mediaRoot)
        XCTAssertEqual(size.fileCount, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: try group.rootURL.path))
    }

    func testGroupSharesFilesAndKeepsOtherDirectoriesIntact() async throws {
        let container = try makeGroupContainer()
        let app = try HYStorage.appGroup("group.example.shared") { _ in container }
        let service = try HYStorage.appGroup("group.example.shared", subdirectory: "storage") { _ in container }
        let sibling = container.appendingPathComponent("outside.bin")
        try Data([7]).write(to: sibling)
        let kept = try await app.save(Data([1, 2]), named: "preview", in: .media(.image))
        try await service.save(Data([3]), named: "draft", in: .media(.file))
        let data = try await service.read(named: "preview", in: .media(.image))
        XCTAssertEqual(data, Data([1, 2]))
        let sizes = try await app.mediaSizes()
        XCTAssertEqual(sizes[.image]?.bytes, 2)
        XCTAssertEqual(sizes[.file]?.bytes, 1)
        try await service.clear(.mediaRoot, excluding: [kept])
        let remaining = try await app.size(of: .mediaRoot)
        XCTAssertEqual(remaining.fileCount, 1)
        try await app.removeDirectory(.mediaRoot)
        let exists = try await service.exists(.mediaRoot)
        XCTAssertFalse(exists)
        XCTAssertEqual(try Data(contentsOf: sibling), Data([7]))
        XCTAssertTrue(FileManager.default.fileExists(atPath: try app.rootURL.path))
    }

    func testGroupRefusesRedirectedStorageAndForwardsFileErrors() async throws {
        let container = try makeGroupContainer()
        let group = try HYStorage.appGroup("group.example.shared") { _ in container }
        do {
            _ = try await group.read(named: "missing", in: .media(.file))
            XCTFail("协调成功后应保留文件缺失错误")
        } catch HYStorageError.fileNotFound {}

        let outside = container.appendingPathComponent("outside", isDirectory: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: group.rootURL, withDestinationURL: outside)
        do {
            try await group.createDirectory(.mediaRoot)
            XCTFail("共享目录不能通过符号链接写入其他位置")
        } catch HYStorageError.symbolicLink {}
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: outside.path).isEmpty)
    }
}
