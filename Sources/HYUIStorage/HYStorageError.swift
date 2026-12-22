/// 存储组件的路径和类型错误。底层读写错误保留 Foundation 的错误信息，取消时抛出 CancellationError。
public enum HYStorageError: Error, Equatable, Sendable {
    /// 系统未提供指定根目录。
    case rootUnavailable
    /// 共享组标识格式无效，例如缺少 group. 前缀或包含空分段。
    case invalidAppGroupIdentifier
    /// 系统没有提供可用的共享容器，请核对当前 Target 的 App Groups 和签名授权。
    case appGroupUnavailable
    /// 系统未授予本次文件协调访问。已进入协调区的业务错误会原样抛出。
    case coordinationFailed
    /// 路径包含空分量、绝对路径、上级目录或不合法的文件名。
    case invalidPath
    /// 显式指定的路径经过符号链接。
    case symbolicLink
    /// 读取或统计的文件不存在。
    case fileNotFound
    /// 指定位置已经存在其他类型的项目。
    case notDirectory
    /// 目标不是普通文件。
    case notRegularFile
    /// 文件系统没有提供所需的大小信息。
    case sizeUnavailable
}
