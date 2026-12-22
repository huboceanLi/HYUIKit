#if canImport(HYUIStorage)
import UIKit
import HYUIStorage

/// 写入和清理仅限示例临时目录。可选的 App Group 入口只读取媒体统计。
final class StorageGallery: GalleryPage {
    private enum Action { case inspect, save, clear }
    private var report = UILabel()
    private var busy = false

    override func render() {
        nav.configure(title: "HYUIStorage")
        report = hint("正在统计示例文件…")
        report.numberOfLines = 0
        section("临时目录 · StorageGallery", [
            report,
            hint("示例只操作自己的临时目录。重复写入会替换同名文件，清空媒体后保留自定义目录。")
        ], gap: 12)
        section("文件操作", [
            row("写入示例文件", icon: "doc.badge.plus") { [weak self] _ in self?.perform(.save) },
            row("重新统计", icon: "arrow.clockwise") { [weak self] _ in self?.perform(.inspect) },
            row("清空示例媒体", icon: "trash") { [weak self] _ in self?.perform(.clear) }
        ])
        if let identifier = ProcessInfo.processInfo.environment["HY_STORAGE_APP_GROUP"], !identifier.isEmpty {
            let summary = hint("点击检查当前应用能否访问共享媒体目录。")
            summary.numberOfLines = 0
            section("App Group", [
                summary,
                row("读取共享媒体统计", icon: "folder.badge.person.crop") { [weak summary] button in
                    button.isEnabled = false
                    Task { @MainActor in
                        defer { button.isEnabled = true }
                        do {
                            let storage = try HYStorage.appGroup(identifier)
                            let size = try await storage.size(of: .mediaRoot)
                            summary?.text = "共享媒体 · \(size.fileCount) 个文件，\(size.formatted)"
                        } catch HYStorageError.invalidAppGroupIdentifier {
                            summary?.text = "请检查共享组标识格式。"
                        } catch HYStorageError.appGroupUnavailable {
                            summary?.text = "无法访问共享容器，请检查 App Groups 和签名授权。"
                        } catch {
                            summary?.text = "共享媒体统计失败，请稍后重试。"
                        }
                    }
                }
            ])
        }
        perform(.inspect)
    }

    private func perform(_ action: Action) {
        guard !busy else { return }
        busy = true
        Task { [weak self] in
            guard let self else { return }
            defer { busy = false }
            do {
                let storage = try HYStorage(root: .temporary, subdirectory: "StorageGallery")
                let notes = HYStoragePath.custom("drafts/notes")
                switch action {
                case .inspect: break
                case .save:
                    try await storage.save(Data(repeating: 1, count: 16_000), named: "sample.bin", in: .media(.file))
                    try await storage.save(Data("示例草稿".utf8), named: "note.txt", in: notes)
                case .clear:
                    try await storage.clear(.mediaRoot)
                }
                let media = try await storage.size(of: .mediaRoot)
                let drafts = try await storage.size(of: notes)
                report.text = "媒体 · \(media.fileCount) 个文件，\(media.formatted)\n草稿 · \(drafts.fileCount) 个文件，\(drafts.formatted)"
            } catch {
                report.text = "无法访问示例文件，请重试。"
            }
        }
    }
}
#endif
