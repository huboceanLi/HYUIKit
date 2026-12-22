# HYUIStorage 沙盒存储

独立安装 `HYUIStorage` 后导入同名模块。通过总库选装 `HYUIKit/Storage` 时导入 `HYUIKit`。最低支持 iOS 15 和对应的 Mac Catalyst，仅依赖 Foundation。

## 选择存储空间

| 初始化方式 | 用途 |
|---|---|
| `HYStorage.shared` 或 `HYStorage()` | Documents，长期保留的用户文档 |
| `HYStorage(root: .caches)` | 可重新下载或生成的缓存 |
| `HYStorage(root: .applicationSupport)` | 应用内部持久化文件 |
| `HYStorage(root: .temporary)` | 临时文件和中间产物 |
| `try HYStorage.appGroup(groupID)` | App Group 共享容器中的 storage 目录 |

```swift
let storage = try HYStorage(root: .caches, subdirectory: "workspace/default")
let root = try storage.rootURL
let directory = try storage.url(for: .media(.voice))
let recording = try storage.fileURL(named: "clip.m4a", in: .media(.voice))
```

录音路径相对于 Caches 为 `workspace/default/media/voice/clip.m4a`。建议只持久化相对路径。计算 URL 会检查名称，不会创建目录或验证磁盘上的文件。直接把 URL 交给外部读写工具时，由调用方负责校验实际目标和协调并发。

| 路径 | 相对于当前空间的位置 |
|---|---|
| `.mediaRoot` | `media` |
| `.media(.voice)` | `media/voice` |
| `.media(.image)` | `media/image` |
| `.media(.video)` | `media/video` |
| `.media(.file)` | `media/file` |
| `.media(.other)` | `media/other` |
| `.custom("chat/preview")` | `chat/preview` |

## App Group 共享文件

1. 在主应用和需要共享文件的每个扩展 Target 中打开 Signing & Capabilities，添加 App Groups，勾选同一组，并确保签名配置包含该组授权。
2. 各 Target 均接入存储模块。扩展建议单独安装 `HYUIStorage`，该 Pod 在 Debug 和 Release 均启用 `APPLICATION_EXTENSION_API_ONLY`。
3. 由宿主向各 Target 提供相同的组标识和子目录。下面的组标识为示例值，需替换为实际获授权的配置。

```swift
import Foundation
import HYUIStorage

let groupID = "group.com.example.shared"

// 主应用写入 storage/avatar/preview.png
func saveAvatar(_ data: Data) async throws {
    let storage = try HYStorage.appGroup(groupID)
    try await storage.save(data, named: "preview.png", in: .custom("avatar"))
}

// 通知扩展读取同一个文件
func readAvatar() async throws -> Data {
    let storage = try HYStorage.appGroup(groupID)
    return try await storage.read(named: "preview.png", in: .custom("avatar"))
}
```

`HYStorage.appGroup(_:subdirectory:)` 在构造时检查共享容器是否可用。也可以通过 `HYStorage(root: .appGroup(groupID))` 延后到首次取路径或操作文件时检查。标识格式错误抛出 `invalidAppGroupIdentifier`，无法取得可用容器时抛出 `appGroupUnavailable`。失败时不会转存 Documents。`HYStorage.shared` 仍指向应用自身的 Documents。

| 用法 | 相对于共享容器的目录 |
|---|---|
| `try HYStorage.appGroup(groupID)` | `storage/` |
| `try HYStorage.appGroup(groupID, subdirectory: "workspace/demo")` | `storage/workspace/demo/` |
| `try HYStorage(root: .appGroup(groupID), subdirectory: "storage/workspace/demo")` | `storage/workspace/demo/` |

媒体分类、文件操作和清理排除项与普通沙盒一致。即使使用自定义路径，组件也只管理 `storage/` 下的内容。容器根、同级 Library 和其他业务目录不在清理范围内。

**并发约定**　主应用和扩展拥有各自的 actor。每次共享磁盘操作还会通过 `NSFileCoordinator` 协调同一个组容器 URL，使不同子目录上的写入、递归清理和读取使用相同的协调点。协调失败抛出 `coordinationFailed`，进入协调区后的读写错误保持原样。一次调用只协调本次操作，多次调用之间不提供事务保证。直接使用 URL 的其他代码也应使用相同的协调点，或统一通过本组件访问。耗时统计可能让同组写入等待，建议在主应用中进行。

**验证**　示例默认不绑定任何组。配置 HYGallery 的 App Groups 后，在 Scheme 的 Run 环境变量中设置 `HY_STORAGE_APP_GROUP`，打开「文件存储」并点击「读取共享媒体统计」。该操作不会写入或清空共享数据。单元测试借用独立临时目录验证文件协调和目录隔离，真实跨进程共享还需要在已授权的主应用和扩展中分别写入、读取同一文件。

## 文件和目录

以下片段放在 `async throws` 函数中使用。目录和文件名分别提供，目录允许多级。绝对路径、空分量、点号目录、反斜杠、空字符以及包含分隔符的文件名都会抛出 `HYStorageError.invalidPath`。

```swift
let storage = HYStorage(root: .temporary)
let path = HYStoragePath.custom("drafts/notes")
try await storage.createDirectory(path)
let url = try await storage.save(Data("示例".utf8), named: "note.txt", in: path)
let data = try await storage.read(named: "note.txt", in: path)
let items = try await storage.contents(of: path)
let exists = try await storage.fileExists(named: "note.txt", in: path)
let folderExists = try await storage.exists(path)
```

- `save` 会创建缺失的父目录并原子替换同名普通文件。`read` 读入全部数据，大文件可通过 URL 交给播放器或流式读写工具。
- `contents` 返回按文件名排序的直接子项，包含隐藏文件，跳过符号链接。读取或统计不存在的单个文件会抛出 `HYStorageError.fileNotFound`。
- 缺失的目录返回空列表或零统计，查询和删除都不会创建目录。类型不符、显式路径经过符号链接时抛出对应错误。底层磁盘错误会传给调用方。

## 空间统计与清理

```swift
let cache = try HYStorage(root: .caches, subdirectory: "gallery")
let file = try await cache.save(Data([1, 2]), named: "preview.bin", in: .media(.file))
let single = try await cache.fileSize(named: "preview.bin", in: .media(.file))
let categories = try await cache.mediaSizes()
let total = try await cache.size(of: .mediaRoot, mode: .allocated)
print(total.formatted, total.fileCount)

// 保护正在使用的文件。传入目录 URL 时保留整棵子树。
try await cache.clear(.mediaRoot, excluding: [file])
try await cache.removeFile(named: "preview.bin", in: .media(.file))
try await cache.removeDirectory(.media(.file))
```

统计递归遍历普通文件，包含隐藏文件和空文件。默认 `.logical` 累加内容字节数，`.allocated` 优先读取包含元数据的磁盘分配量，缺失时读取文件分配量。两者均不可用时抛出 `sizeUnavailable`。每条文件路径各计一次，实际释放空间可能受共享数据块等因素影响。KB、MB、GB 使用十进制换算。

`mediaSizes()` 始终返回五种分类的结果。直接放在 `media` 下的自定义目录计入 `size(of: .mediaRoot)`，不会单独出现在五种分类中。

`clear` 保留目标目录，`removeDirectory` 连同目录一起删除。两者遇到内部符号链接只移除链接自身。组件不允许直接清空系统根目录或当前业务空间根目录。需要保护的传输任务由业务层提供排除 URL，清理期间避免从组件外替换目录或写入新文件。

组件内的磁盘操作在同一 actor 上串行执行。遍历期间检查任务取消，取消或出错前已完成的操作不会回滚。示例见 [StorageGallery](../Example/App/StorageGallery.swift)，边界行为见 [StorageTests](../Tests/HYUIStorageTests/StorageTests.swift)。
