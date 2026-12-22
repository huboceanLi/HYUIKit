import Foundation

/// 单个文件或一组普通文件的统计结果。目录本身和符号链接不计入。
public struct HYStorageSize: Equatable, Sendable {
    /// 统计口径。磁盘分配量可能受压缩、共享数据块等影响，不能直接视为删除后释放的空间。
    public enum Mode: Sendable {
        /// 文件内容的逻辑字节数。
        case logical
        /// 文件系统报告的分配字节数，优先包含元数据。
        case allocated
    }

    /// 按所选口径累加的字节数。
    public internal(set) var bytes: Int64 = 0
    /// 普通文件数量，包含空文件。
    public internal(set) var fileCount: Int = 0
    /// 十进制 KB，1 KB 为 1000 字节。
    public var kilobytes: Double { Double(bytes) / 1_000 }
    /// 十进制 MB。
    public var megabytes: Double { Double(bytes) / 1_000_000 }
    /// 十进制 GB。
    public var gigabytes: Double { Double(bytes) / 1_000_000_000 }
    /// 使用系统本地化格式自动选择显示单位。
    public var formatted: String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .decimal) }
}
