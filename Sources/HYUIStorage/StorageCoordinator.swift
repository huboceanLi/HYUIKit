import Foundation

/// 所有参与共享的进程以同一个系统容器 URL 为协调点，避免目录清理与子文件写入各自加锁。
/// 只协调访问，组件的实际文件操作仍受 storage 目录边界限制。
enum StorageCoordinator {
    enum Access: Sendable { case read, write }

    /// 调用方在后台串行执行。每次访问独立创建协调器，同步完成整个操作后才退出回调。
    static func coordinate<T>(
        _ access: Access, in container: URL, operation: (URL) throws -> T
    ) throws -> T {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var error: NSError?
        var result: Result<T, Error>?

        func perform(at url: URL) {
            result = Result {
                try Task.checkCancellation()
                return try operation(url)
            }
        }

        switch access {
        case .read:
            coordinator.coordinate(readingItemAt: container, options: .withoutChanges, error: &error) {
                perform(at: $0)
            }
        case .write:
            // 协调的是容器内的变更，容器本身始终保留。
            coordinator.coordinate(writingItemAt: container, options: [], error: &error) {
                perform(at: $0)
            }
        }
        guard error == nil, let result else { throw HYStorageError.coordinationFailed }
        return try result.get()
    }
}
