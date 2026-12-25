# HYListView

[阅读清单](../Example/App/ListViewGallery.swift) 和 [样式控制器](../Example/App/ListStyleController.swift) 展示了两种行视图。前者使用自定义按钮展示文章，后者直接配置系统按钮。标准、紧凑、卡片等样式由示例持有，组件接受任意 UIView 子类。

## 本地接入

列表通过 CocoaPods 提供，最低支持 iOS 15。将 HYUIKit 与宿主工程放在同级目录，在 Podfile 中引入脚本。每个 target 只调用一次 `hyui_pods`。

```ruby
require_relative '../HYUIKit/Scripts/local_pods'

target 'Reader' do
  use_frameworks!
  hyui_pods 'HYUIKit/ListView'
end
```

- 同时需要默认组件时使用 `hyui_pods 'HYUIKit', 'HYUIKit/ListView'`，Swift 文件中使用 `import HYUIKit`。
- 单独接入实现模块可使用 `hyui_pods 'HYUIListView'`，对应 `import HYUIListView`。
- 单装列表会引入 HYUIScrollCore、HYAsyncDisplayKit、HYSwiftSignalKit 和 HYUIKitRuntimeUtils。默认总库通过 HYUIDesign 共用 HYSwiftSignalKit。Core 保持独立。

## 创建列表

在主线程创建列表，像使用普通 UIView 一样添加到容器并设置尺寸。以下代码可以放在控制器的 `viewDidLoad()` 中，文件顶部导入 UIKit 和 HYUIKit。

```swift
struct Entry: Identifiable, Equatable {
    let id: Int
    let title: String
}

let list = HYListView<Entry, UILabel>(
    makeView: { UILabel() },
    configure: { label, entry in label.text = entry.title }
)
list.frame = view.bounds
list.autoresizingMask = [.flexibleWidth, .flexibleHeight]
view.addSubview(list)
list.apply([Entry(id: 1, title: "第一篇"), Entry(id: 2, title: "第二篇")])
```

- 默认行高为 52 点。需要按内容测量时传入 `height: { entry, width in ... }`。宽度来自列表当前容器，非正值及非有限行高回退到默认值。
- `makeView` 只在行进入加载范围时创建视图，适合安装子视图和事件。`configure` 可能多次执行，需覆盖所有可变状态。列表会持有闭包，回调宿主时按需使用弱引用。
- `apply(_:animated:)` 接收完整快照。同一轮布局前只提交最后一份有效数据。ID 必须稳定且唯一，重复时返回 false 并保留原快照。推荐值类型，等值比较应覆盖影响显示及高度的字段，包括样式。
- `items` 是最近接受的快照。调用 `scrollToItem(id:animated:)` 时可直接提供刚插入的 ID。目标在布局前被筛掉时忽略请求。若已开启减弱动态效果，列表跳过增删和定位动画。

## 异构行与复用

一种内容视图仍使用上面的构造方法。多种视图可以分别注册，配置闭包直接使用具体的视图类型。

```swift
let text = HYListRow<Entry>(
    makeView: { UILabel() },
    configure: { label, entry in label.text = entry.title }
)
let icon = HYListRow<Entry>(
    height: { _, _ in 72 },
    makeView: { UIImageView() },
    prepareForReuse: { imageView in imageView.image = nil },
    configure: { imageView, entry in
        imageView.image = UIImage(systemName: "photo")
        imageView.accessibilityLabel = entry.title
    }
)
let mixed = HYListView<Entry, UIView>(row: { $0.id.isMultiple(of: 2) ? icon : text })
mixed.apply([Entry(id: 1, title: "文章"), Entry(id: 2, title: "插图")])
```

- 每种样式创建一次注册，`row` 只选择已有注册。列表按注册对象隔离，不同注册即使使用相同视图类型也不会混用。复用池只属于当前列表，`reuseLimit` 默认 16，总量限制在 0...64，设为 0 禁用空闲视图缓存。
- 影响行类型的字段需要参与模型等值比较。相同 ID 切换类型会更换内容视图，位置及选择仍按 ID 跟踪。外部状态改变类型时调用 `reconfigure(ids:)`。
- `configure` 每次覆盖可变状态，异步结果仍需核对 ID 和资源版本。`prepareForReuse` 在普通行退出节点后、视图重新可用之前调用。吸顶组头由组头节点单独持有。需要在离屏时立即暂停播放或取消请求的内容应使用展示回调。

## 单选、多选与编辑

```swift
list.selection = .single
list.onSelectionChange = { ids in print(ids) }

var multiple = HYListSelection<Entry>.multiple(maximumCount: 5)
multiple.canSelect = { $0.id != 2 }
multiple.accessibilityLabel = { $0.title }
multiple.onlyWhileEditing = true
list.selection = multiple
list.setSelectedIDs([2])  // 允许业务预选并锁定不可取消的行
list.isEditing = true
```

- 默认 `nil` 不增加控件。选择 `.multiple` 不限数量。开启选择后，非吸顶行在阅读方向起始侧预留最多 44 点，传给行高闭包的是实际内容宽度。可通过 `indicator` 返回自定义图标。
- 普通模式保留内容控件的点击操作，选择按钮和未被控件占用的正文可触发切换。编辑模式整行响应选择。设置 `onlyWhileEditing` 后退出编辑会隐藏选择控件，保留选中项。
- `toggleSelection(id:)` 适用于自定义按钮或键盘命令，遵循用户禁选和数量规则。再次选择同一行取消选择。调用 `setSelectedIDs` 可批量回填、清空或设置禁用项，按传入顺序去重，跳过组头和超限项。仅在有序 ID 数组变化时回调。勾选只更新选择控件，业务内容需要联动时可调用 `reconfigure(ids:)`。
- 默认移除快照中不存在的选择。筛选时设置 `keepsMissingIDs = true` 可保留隐藏项，仍计入数量上限。分段列表跨分类复用时重置选择，业务可在 `onPageBind` 中按分类回填。

## 行可见性与资源预取

[索引通讯录](../Example/App/IndexedListGallery.swift) 展示了可见行计数、头像预取、取消和局部刷新。以下例子沿用上面的 `Entry` 和 `list`。所有回调都在主线程执行，列表会持有闭包，业务访问控制器时应弱引用。

```swift
list.onWillDisplay = { label, entry in
    // 视图已经绑定。开始播放动画，或接管这个 ID 的可见资源请求。
}
list.onDidEndDisplaying = { label, entry in
    // 停止播放，释放可见行持有的资源。
}
list.prefetch = .init(rows: 6, start: { entries in
    // 按 ID 启动异步预取，避免在此同步解码或读文件。
}, cancel: { entries in
    // 只取消预取任务，保留可见行仍在使用的请求。
})
```

- `configure` 可以在屏外执行。生命周期以挂入窗口的列表视口为准，行与视口有正面积交集才开始展示。吸顶组头按实际组头视图通知，内部页头占位不通知。同一 ID 和同一个视图重新绑定不会重复开始展示。
- 预取默认关闭。配置后在上下两侧各取指定数量的行位置，跳过吸顶组头和页头占位。只预取已提交的模型。下一页数据使用 `loadMorePreloadDistance`。
- 变为可见时先通知展示，再撤销对应预取。移出预取范围、同一 ID 的模型变化、替换配置或设为 `nil` 都会撤销旧任务。业务应按 ID 和资源版本核对异步结果，避免晚回调覆盖已复用的视图。
- 列表隐藏、离窗及分段页滚出横向视口时结束展示并取消预取。返回可见区域时重新计算。需要按分类配置时使用 `onPageBind`，跨分类复用会恢复 `makeList` 的公共配置。

## 按 ID 局部刷新

```swift
list.reconfigure(ids: [1, 3])
```

头像到达、收藏状态或外部行高变化后可按 ID 重测及绑定。普通行直接查找位置，不构建全量差异。尚未加载的行等进入加载范围时再绑定。同一轮布局内重复 ID 合并，已删除或未知 ID 被忽略。更新吸顶组头时同时替换该组共享的组头描述。拖动排序期间收到的局部更新会等拖动结束后再定位。模型本身发生变化时仍用 `apply` 更新快照。

## 字母索引栏

```swift
list.sectionIndex = [.init("A", id: 1), .init("B", id: 20), .init("#", id: 80)]
list.indexHapticsEnabled = true
```

每个标题指向稳定的业务行 ID，可以指向吸顶组头。顺序由调用方决定，空标题和已失效的目标会跳过。设为空数组关闭。索引覆盖安全区尾侧最多 32 点，业务应给尾侧按钮留出空间。支持点击、连续拖动和 VoiceOver 调整，RTL 时移到左侧。键盘聚焦后用上下方向键切换，回车或空格定位当前项。高度不足时会减少显示的标题，拖动仍可定位全部条目。触觉反馈默认关闭。

## 阅读位置锚定

```swift
let bookmark = list.captureAnchor()
list.apply(updatedEntries, preserving: .top)
// 也可在另一轮更新或重新创建列表后恢复。
if let bookmark {
    list.restoreAnchor(bookmark, animated: true)
}
```

- `preserving: .top` 适合顶部插入历史记录，`.bottom` 保留末个可见行的下边缘。锚点行被删除时，从同侧寻找下一条仍在新快照中的可见行。没有可保留的行时采用普通快照更新。
- `HYListAnchor` 保存行 ID、边缘和相对该边缘的点数，向下为正。保留部分露出的行，跳过页头占位及被吸顶组头完全挡住的行。显式恢复时目标 ID 不存在返回 `false`，内容不足以对齐时由列表限制位置。

## 原生滚动事件

```swift
list.onScroll = { event in
    switch event {
    case .didScroll(_, let deltaY):
        // 用 deltaY 驱动工具栏等联动，避免在每帧进行重计算。
        print(deltaY)
    case .didEndDragging(let decelerate):
        if !decelerate { print("已停止") }
    case .didEndDecelerating, .didEndScrollingAnimation:
        print("已停止")
    default:
        break
    }
}
```

`onScroll` 还提供 `willBeginDragging`、`willEndDragging` 和 `willBeginDecelerating`。松手事件包含速度与最终回弹目标，观察者无需替换内部滚动代理。原生滚动的 `contentOffset` 在长列表中可能重新定基，跨快照保存位置请用锚点。列表定位动画由节点执行，可收到结束事件，不保证逐帧产生原生滚动回调。

## 首屏骨架

配置一次 `skeleton`，首屏请求开始时调用 `showSkeleton()`。列表接受 `apply` 后自动结束占位，真实行安装后骨架淡出，空结果直接切换到 `emptyView`。示例沿用上面的 `Entry` 类型，`fetchEntries` 由业务提供。

```swift
list.skeleton = .avatarAndText(rowHeight: 76, avatarSize: 48, lines: 2)

@MainActor
func loadFirstPage() async throws {
    list.showSkeleton()
    defer { list.hideSkeleton() }
    let entries = try await fetchEntries()
    try Task.checkCancellation()
    list.apply(entries)
}
```

- 默认未配置骨架。已有业务行、正在上下拉加载或已显示骨架时，`showSkeleton()` 不做任何操作。显示期间仍可拖动折叠页头，手势和代码触发的刷新、分页均暂停。正常刷新保留已有内容。
- `isShowingSkeleton` 反映当前显示请求。接受快照时立即变为 `false`，重复 ID 被拒绝时保持原状。请求失败或取消时调用 `hideSkeleton()` 恢复原有空页面，尚未提交快照则恢复空白。设 `skeleton = nil` 同时清除配置。
- 首屏请求由业务管理，`cancelLoading()` 只取消列表的上下拉请求。请求可能并发时应只让当前请求更新页面。分段列表在 `makeList` 中配置公共模板，在 `onPageBind` 中按分类开启。跨分类复用会移除旧骨架并恢复公共配置。异步结果按分类 ID 保存，再调用 `pages.reload(id:)`，避免写入已复用的实例。
- 骨架跟随上下拉移动，避开折叠页头，不占用行号、不创建业务视图。移出窗口时停止动画，开启「减弱动态效果」时显示静态图形。内置模板自动适配阅读方向，省略行高时按动态字号缩放。固定行高单位为点，最小 1 点，非正或非有限值回退到模板默认行高。

### 模板和动画

| 模板 | 默认行高（标准字号） | 默认内容 |
| --- | --- | --- |
| `.avatarAndText()` | 76 点 | 48 点圆形头像、两行文字 |
| `.text()` | 56 点 | 两行文字 |
| `.thumbnailAndText()` | 88 点 | 64 点圆角缩略图、三行文字 |

所有形状共享一次动画。默认斜向扫光，周期 1.5 秒。可选 `.horizontal`、`.vertical`、`.diagonal` 三种方向，或将动画设置为 `.pulse()`、`.none`。

```swift
list.skeleton = .text(rowHeight: 52, lines: 1)
list.skeleton?.animation = .shimmer(direction: .horizontal, duration: 1.3)
list.skeleton?.fillColor = .secondarySystemFill
list.skeleton?.highlightColor = .white.withAlphaComponent(0.35)
```

### 自定义行

闭包为当前可见区域内的每一行返回形状，最后一行由列表裁切。坐标相对于行左上角，可以直接复用业务行的 Frame 计算逻辑。闭包由列表持有，引用控制器时使用弱引用。外部布局参数变化后调用 `list.invalidatePresentation()`。

```swift
list.skeleton = .custom(rowHeight: 52) { row in
    let inset = min(16, row.size.width / 4)
    let fraction: CGFloat = row.index.isMultiple(of: 2) ? 0.7 : 0.5
    let width = (row.size.width - 2 * inset) * fraction
    let x = row.layoutDirection == .rightToLeft ? row.size.width - inset - width : inset
    let rect = CGRect(x: x, y: 20, width: width, height: 12)
    return [.roundedRect(rect, cornerRadius: 6)]
}
```

进入[上下拉加载示例](../Example/App/RefreshListGallery.swift)可预览首屏骨架。在菜单中选择「模拟首屏加载」可重播。打开「下一次失败」后再模拟，或在加载期间选择「取消加载」，应恢复带刷新按钮的空页面。

## 空页面

首次调用 `apply([])` 后，列表自动显示居中的托盘图标。提交非空数据后，空页面从视图层级移除，再次清空时复用。首次提交数据前不显示，避免首屏请求期间短暂出现空页面。折叠页头的内部占位不计入业务数据。

```swift
let message = UILabel()
message.text = "还没有收藏"
message.textAlignment = .center
message.numberOfLines = 0
list.emptyView = message
list.emptyViewFollowsPull = false
list.apply([])
```

- `emptyView` 可替换为任意独立的 `UIView`，包括带图片、动画和重试按钮的自定义页面。列表负责分配页头下方的可用区域，业务负责内部排版。设为 `nil` 关闭。列表持有空页面，按钮闭包中应弱引用宿主。
- `emptyViewFollowsPull` 默认为 `true`，空页面跟随上下拉、加载停留和回弹移动。设为 `false` 时空页面固定在列表底层，加载指示器仍显示在上方。两种模式均复用列表原有手势，空页面不占用行号，也不会自行触发分页。
- 分段列表在 `makeList` 中设置公共空页面，在 `onPageBind` 中按分类覆盖。跨分类复用前会恢复公共配置。不同列表应各自创建视图实例。

在[上下拉加载示例](../Example/App/RefreshListGallery.swift)的菜单中选择「空列表」，切换「空页面跟随上下拉」，分别上下拉并松手。打开「下一次失败」后点空页面上的刷新按钮，失败时页面保留，重试成功后显示列表。

## 下拉刷新和上拉分页

两个方向独立开启，默认都关闭。以下代码沿用上面的列表，示意宿主如何对接异步接口。示例中的 `fetchPage` 返回带有 `rows` 和 `nextCursor` 的一页数据，宿主持有游标。

```swift
list.pullToRefresh = .init { [weak self] request in
    self?.load(request, firstPage: true)
}
list.loadMore = .init { [weak self] request in
    self?.load(request, firstPage: false)
}
```

把**所有与返回结果相关的写入**放进 `finish`。列表只接受当前请求的首次结果，过期时整个闭包都不会执行。网络回调若来自后台线程，请先切回主线程。

```swift
@MainActor
private func load(_ request: HYListRefreshRequest, firstPage: Bool) {
    let cursor = firstPage ? nil : nextCursor
    let task = Task { [weak self, service] in
        do {
            let page = try await service.fetchPage(after: cursor)
            guard let self else { return }
            let result: HYListRefreshResult = page.nextCursor == nil ? .noMoreData : .success
            request.finish(result) {
                let rows = firstPage ? page.rows : self.list.items + page.rows
                self.list.apply(rows)
                self.nextCursor = page.nextCursor
            }
        } catch {
            request.finish(.failure)
        }
    }
    request.onCancel { task.cancel() }
}
```

示例假定服务返回的行 ID 唯一。接口可能返回重叠页时，先按稳定 ID 合并并验证数据，再决定成功或失败。`finish` 的返回值表示请求是否仍有效，`apply` 的返回值表示行 ID 是否有效。先在外面改数组再调用 `finish` 无法撤销过期写入。

### 触发和失效规则

- 默认实际越界 60 点后松手触发，回拉到阈值以内或手势取消均不触发。空列表和短列表也能主动拉动。设置 `list.loadMorePreloadDistance = 160` 可在长列表向下浏览、末行已进入引擎预加载范围且距底部不超过 160 点时提前请求。拖动和随后减速合计最多一次，不会因首次布局、回弹、补页后仍未满屏而循环请求。
- 手动下拉或上拉触发后，列表回弹到能完整露出指示器的位置，直到请求结束。触发距离由 `threshold` 决定，停留高度由 `height` 决定。短列表优先使用末行下方的空白。加载期间可以滚走，回到边缘仍能看到指示器。请求完成、取消或超时会恢复原有边界，不会把已滚走的列表拉回去。
- 提前分页会为底部指示器留出滚动空间，继续向下浏览即可看到。按钮、键盘或辅助功能可调用 `beginRefreshing()` 和 `beginLoadingMore()`，返回是否启动了请求。这些入口均不主动移动阅读位置。重复触发会被忽略。刷新可取代分页，分页不能打断刷新。列表在提交结果的闭包内拒绝再次发起加载。
- `.failure` 保留分页状态，可重试。`.noMoreData` 锁住分页，直到下拉成功、调用 `resetLoadMore()` 或重设分页配置。可通过 `isRefreshing`、`isLoadingMore`、`hasNoMoreData` 更新业务按钮。
- 列表离窗、换绑分类、重设对应方向配置、在请求外提交不同快照或调用 `cancelLoading()` 均会使相关请求失效。即使行内容相同，切换账号、筛选条件等数据源时也应先调用 `cancelLoading()` 和 `resetLoadMore()`。单个任务也可用 `request.cancel()` 放弃。
- 默认 30 秒超时，按失败处理并调用已注册的取消操作。设置 `timeout: nil` 关闭超时。不可取消的接口也可以安全地晚到，保持所有提交都经过 `request.finish` 即可。
- 分段列表可在首次布局前设置 `pages.onPageBind = { segment, list in … }`，在闭包里按分类 ID 配置上下拉。复用时会清空上个分类的加载配置。数据和游标按分类保存在宿主中，缓存页切回时不重复绑定。

### 自定义上下拉视图

`pullToRefresh` 和 `loadMore` 均可指定 `threshold`、`height`、`timeout` 和 `makeIndicator`。让业务视图继承 `UIView` 并实现 `HYListRefreshIndicator.update(_:)`。工厂按方向懒创建独立视图，后续手势复用。列表负责指示器的位置和裁切，不插入业务行，也不会拦截触控。

```swift
list.loadMore = .init(
    threshold: 48,
    height: 48,
    makeIndicator: { PageProgressView() },
    action: { [weak self] request in self?.load(request, firstPage: false) }
)
```

在 `.pulling(progress:)` 中驱动进度，在 `.ready` 提示松手，在 `.loading` 播放动画，在 `.finished` 展示结果，在 `.idle` 停止动画。自定义视图内可嵌入业务自己的动画库。具体实现见 [上下拉加载示例](../Example/App/RefreshListGallery.swift)。

## 实时更新字号和主题

同时使用 HYUIDesign 时，让 `height` 和 `configure` 闭包从页面的 `view.hyDesignSource().snapshot` 读取最新字体和颜色。订阅后，即使模型内容相同，列表也会在下一次布局重算行高并重新绑定可见行和组头。无需清空模型或重建列表。完整示例见[全局配置测试中心](../Example/App/DesignContextGallery.swift)。

```swift
list.hyDesignSource().bind(list, key: "reading") { list, snapshot, _ in
    snapshot.apply(to: list)
    list.invalidatePresentation()
}
```

## 分组列表

在 Gallery 首页选择「列表组件 → 分组列表」，也可以在阅读清单中选择「样式 → 分组列表」。120 篇文章按期号分成 24 辑。点按组头可收起或展开这一辑，点按文章切换已读状态。

分组示例默认开启「组头吸顶」。向上滚动时，当前辑的组头停在列表顶部，下一辑到达时将它推出。吸顶时仍能点击组头折叠。打开「样式」，关闭底部的「组头吸顶」开关即可让组头随内容滚动。切换到其他布局后开关隐藏，切回分组时保留原选择，重置样式会恢复默认值。

[示例控制器](../Example/App/ListViewGallery.swift) 先筛选文章，再把每一辑的组头和展开的文章按顺序提交给同一个 HYListView。组头与文章使用独立的 ID，折叠时只移除该组的文章行。每次筛选后重新计算篇数和首末行圆角，空组自动隐藏。

组件默认不吸顶。在初始化时传入 `isPinnedHeader: { $0.isPinnedHeader }` 标记每组的起始行。标记行和后续行共享一个组头，直到下一个标记行。组头沿用原行的高度和绑定闭包，背景应不透明。切换开关后重新提交快照即可，调用 `scrollToItem` 定位到组内时会为吸顶组头留出空间。

## 独立异构分页 HYPager

需要多种不同的视图或控制器时，单独安装 `HYUIKit/Pager` 或 `HYUIPager`。它与列表无相互依赖。共享同一套列表配置、需要连续滚动页头时，使用下文的 `HYListSegmentedView`。

```swift
let pager = HYPager<String>()
addChild(pager)
view.addSubview(pager.view)
pager.didMove(toParent: self)
pager.apply([
    .init(id: "text", title: "文章", makeView: { UILabel() }),
    .init(id: "media", title: "媒体", makeController: { UIViewController() })
])
// 宿主在 viewDidLayoutSubviews 中设置 pager.view.frame，也可以由宿主约束其外框。
pager.select(id: "media", animated: false)
```

- 工厂在页面第一次进入视口时调用，返回未被其他容器持有的独立实例。相同 ID 更新标题、调换位置可保留页面。要替换页面实现请更换 ID。重复 ID 或指定无效选中项会拒绝整个快照。
- `cacheLimit` 默认保留 3 页，最少 1 页。滑动过程中同时可见的两页会暂时保留。缓存淘汰后会重新调用工厂，长期状态由页面外部持有。
- `configureTitle` 可按选中状态修改按钮，`indicatorView` 接受自定义视图，设回 nil 恢复默认下划线。`onProgress` 按逻辑页坐标报告进度，RTL 下第一页仍为 0。
- `onWillDisplay` 和 `onDidEndDisplaying` 跟随实际可见页，短暂预览也会通知。用户翻页停稳后才提交选择。点击标题与代码选择直接提交。跨多页跳转和减弱动态效果走无动画路径。

## 分段列表

在 Gallery 首页选择「列表组件 → 分段列表」。横向拖动内容时，选中标记和文字颜色跟随手指。标题能放下时等宽排列，窄窗下按标题宽度滚动，特别长的单个标题会截断。[分段列表示例](../Example/App/SegmentedListGallery.swift) 演示了 12 个频道、收藏、重排和样式切换。

`HYListSegmentedView` 随 ListView 提供，不需要安装 JXSegmentedView。每个分类共用一套列表创建方式。下面沿用前面的 `Entry`，在控制器里把分段列表作为普通 UIView 布局。

```swift
struct Channel: Identifiable, Equatable {
    let id: Int
    let title: String
    let articles: [Entry]
}

let channels = HYListSegmentedView<Channel, Entry, UILabel>(
    title: { $0.title },
    items: { $0.articles },
    makeList: {
        HYListView(
            makeView: { UILabel() },
            configure: { label, article in label.text = article.title })
    })
channels.frame = view.bounds
channels.autoresizingMask = [.flexibleWidth, .flexibleHeight]
view.addSubview(channels)
channels.apply([
    Channel(id: 1, title: "推荐", articles: [Entry(id: 1, title: "窗边的一小时")]),
    Channel(id: 2, title: "收藏", articles: []),
])
```

### 选择与更新

- 默认选中首项。用 `apply(_:selectedID:)` 指定首屏，后续提交按 ID 保留选择。选中项删除后选取原位置的下一项或末项。重复分类 ID 或无效的指定 ID 会使提交返回 false。
- `select(id:animated:)` 用于代码切换。相邻页可以平滑翻页，跨多页直接定位。选择改变后通过 `onSelectionChange` 返回分类 ID。手势翻页在停稳后通知，提交快照不会触发通知。再次点按当前标题触发 `onReselect`。
- 默认使用下划线，可设 `channels.indicator = .capsule` 并通过 `tintColor` 设置强调色。关闭 `isPagingEnabled` 可保留标题点击和代码切换。手势翻页开启时，行已配置的侧滑方向优先用于行操作。
- 分类模型的等值比较需覆盖标题和内容变化。大数据量时可把行数据存在宿主，用 `items` 按分类 ID 读取。异步请求完成后先更新宿主数据，再调用 `reload(id:)`。未加载页会在进入视口时取最新数据，不会因为收到请求结果提前创建。

### 复用与阅读位置

- `makeList` 每次返回一个新列表，可直接使用组头、侧滑和自定义行高。首屏只请求选中页，翻页时按需加载，最多同时持有 3 个列表实例。连续切换时复用最久未访问且已离开视口的列表。标题也复用可见单元。
- 回收前保存首个可见行的 ID 和相对顶部的位置。返回时优先恢复该行，行已删除则从顶部开始。删除分类会清理它的阅读位置。
- 同一分类内行 ID 必须唯一，重复时该页显示为空。不同分类可使用相同的行 ID。如果标题、图标或点击行为取决于分类，行模型必须包含相应字段并参与等值比较。请勿长期持有 `selectedList`，实例复用后它可能已显示另一个分类。

## 连续滚动的资料头

普通 `HYListView` 和 `HYListSegmentedView` 都接受业务提供的 `UIView`。普通列表直接设置 `list.headerView = profile`。分段列表把同一个页头放在所有分类上方，只需给外层分段列表配置一次。

```swift
// 默认使用内容高度，完全折叠后分段栏吸顶。
channels.headerView = profile

// 也可指定总高度和保留高度，收起后保留视图底部的 52 点。
channels.setHeader(profile, height: 240, pinnedHeight: 52)
channels.onHeaderProgressChange = { [weak avatar] progress in
    avatar?.alpha = 1 - progress
}
```

- 不传高度时按当前宽度进行 Auto Layout 测量，必要时使用 `sizeThatFits` 或已有高度。窗口尺寸和动态字号变化时自动重新测量。内容变化后调用 `invalidateHeaderLayout()`。设 `headerView = nil` 移除页头。
- `pinnedHeight` 默认 0。与总高度相同时整个页头固定。窗口过矮时会尽量为列表保留 44 点。折叠进度从 0 到 1，固定页头的进度为 0。
- 页头的可折叠部分占用列表的一段滚动距离。列表使用同一条纵向手势和系统减速曲线跨过吸顶位置。上滑超过折叠距离后继续移动正文，反向先回到正文顶部再展开资料。短列表和空列表也保留完整折叠行程。
- 分段栏和资料头不随分类横移。半展开时切换，目标页优先对齐共享页头。吸顶时切换，各分类可保留各自的阅读位置。只有当前页能更新共享页头。滚动期间不重新测量资料头，也不提交分类快照。

## 自定义指示器

默认使用 `.underline`。可直接选 `.capsule` 或 `.none`，也可以只修改需要调整的参数。

```swift
channels.indicator = .underline(width: 24, height: 4, cornerRadius: 2, bottomInset: 3)
channels.indicator = .capsule(
    color: .systemTeal.withAlphaComponent(0.16),
    insets: .init(top: 6, left: 4, bottom: 6, right: 4))
channels.indicator = .custom(MyIndicatorView())
```

普通自定义视图自动占满当前标题区域，位于文字下方。每个分段栏持有一个指示器实例，切换样式不重建分类列表。要根据翻页进度改变形状，实现 `HYListSegmentIndicatorContent`。

```swift
final class MyIndicatorView: UIView, HYListSegmentIndicatorContent {
    private let line = UIView()

    func updateIndicator(_ context: HYListSegmentIndicatorContext) {
        if line.superview == nil { addSubview(line) }
        let p = context.progress
        let width = min(bounds.width, 24 + 80 * p * (1 - p))
        line.backgroundColor = tintColor
        line.frame = CGRect(x: bounds.midX - width / 2, y: bounds.maxY - 5, width: width, height: 3)
    }
}
```

`fromIndex` 和 `toIndex` 对应数据顺序，`fromFrame` 和 `toFrame` 使用分段栏的可见坐标。反向拖回时进度倒退，停稳后两端索引相同且进度归零。业务动画只更新现有视图，避免在回调中创建资源。完整示例见[个人主页](../Example/App/ProfileListGallery.swift)。

## 左右侧滑

默认不开启。为普通行提供 `swipeActions` 即可启用，返回 `nil` 或空的 `HYListSwipeActions()` 可禁用某一行。吸顶组头不参与侧滑。下面沿用前面的 `Entry`，在控制器里按 ID 处理操作。

```swift
let list = HYListView<Entry, UILabel>(
    swipeActions: { [weak self] entry in
        let read = HYListSwipeAction(title: "已读") { [weak self] in
            self?.markRead(id: entry.id)
        }
        let remove = HYListSwipeAction(title: "删除", backgroundColor: .systemRed) { [weak self] in
            self?.remove(id: entry.id)
        }
        return HYListSwipeActions(leading: [read], trailing: [remove])
    },
    makeView: { UILabel() },
    configure: { label, entry in label.text = entry.title }
)
```

- 在从左到右的界面里，右滑显示 `leading`，左滑显示 `trailing`。从右到左时自动镜像。只传一侧就只允许这一侧起滑。
- 每侧按从外向内的顺序排列。默认需要点按按钮。开启 `allowsFullSwipe` 后，滑过行宽的 75% 且超出操作区至少 32 点，松手可执行该侧首个操作。建议把可逆操作放在首位。
- 操作触发后，业务更新自己的数据并调用 `apply`。模型的等值比较要覆盖影响操作的字段。行重新绑定时会移除旧回调和列表追加的 VoiceOver 辅助操作。
- 点按正文、纵向滚动、改变列表尺寸或调用 `list.closeSwipeActions()` 都能收起操作区。手势取消不会执行操作。

### 自定义操作内容

系统按钮可直接设置图标、前景色、背景色和宽度。提供 `makeContentView` 可以完全替换按钮内容。工厂仅在用户滑出对应一侧时调用，每次返回独立视图。外层按钮负责点击和读屏名称。业务若要接入 Lottie，在应用中导入它并返回动画视图即可，单装 ListView 不会引入该依赖。

```swift
let mute = HYListSwipeAction(
    title: "静音", backgroundColor: .systemOrange, width: 96,
    makeContentView: {
        let icon = LottieAnimationView(name: "toast_mute")
        icon.contentMode = .scaleAspectFit
        if UIAccessibility.isReduceMotionEnabled {
            icon.currentProgress = 1
        } else {
            icon.play()
        }
        return icon
    },
    handler: { [weak self] in self?.mute(id: entry.id) }
)
```

普通视图无需遵守协议。要让动画跟随手指，像 [Gallery 的 MuteContent](../Example/App/ListViewGallery.swift) 一样实现 `HYListSwipeActionContent.updateRevealProgress(_:)`，将 0 到 1 的展开进度赋给动画视图的 `currentProgress`。收起时进度回到 0。建议提前缓存动画数据，开启「减弱动态效果」时显示静态图标。

### 多指规则

默认只允许单指操作一行，展开下一行时收起上一行。两项限制可以独立更改，改变规则会收起当前操作区。

```swift
list.swipeTouchPolicy = HYListSwipeTouchPolicy(
    touchesPerRow: 1...2,
    allowsSimultaneousRows: true
)
```

`touchesPerRow` 限制同一行的触点数量。传入 `2...2` 可要求双指起滑。超过上限会取消本次侧滑。`allowsSimultaneousRows` 控制不同行能否同时拖动和保持展开。仅需多行单指操作时，保留默认的 `1...1` 即可。

## 拖动排序

排序默认关闭。给列表设置 `reordering` 后，长按普通行即可上下拖动。列表会先更新 `items`，再把新顺序交给业务保存。松手时位置未变或取消手势时不回调。

```swift
list.reordering = .init { [weak self] order in
    self?.entries = order
}
```

需要固定部分行时，按稳定 ID 或模型字段判断。下例固定 ID 为 2 的行，并关闭触觉反馈。

```swift
list.reordering = .init(canMove: { $0.id != 2 }, hapticsEnabled: false) { [weak self] order in
    self?.entries = order
}
```

- 普通排序下，锁定行和吸顶组头保持原位，其余行在各自的连续区间内排序。普通分组标题可在 `canMove` 中锁定。该闭包会在拖动中多次调用，应快速返回且无副作用。
- 长按提起，越过相邻行中线时让位，靠近上下边缘自动滚动。预览会停在列表内，继续将手指移向边缘能加速，移回中间会停止滚动。默认在提起和换位时提供系统触觉反馈。侧滑操作区展开时先将其收起再拖动。
- 设置 `list.reordering = nil` 关闭排序。提交有效快照、改变排序配置或调整列表尺寸都会取消当前拖动。业务数据变化仍通过 `apply` 提交。
- 布局完成后，可用 `list.moveItem(from: 1, to: 0)` 响应辅助功能或键盘命令。两个下标都从 0 开始，包含模型中的组头，不含额外的折叠页头。该方法使用相同的移动限制和回调。完整示例见[播放队列](../Example/App/ReorderListGallery.swift)。

### 跨组拖动

业务可以保留二维数组。将每组的组头和行按显示顺序传给 `apply`，组头和普通行都要有全局唯一、跨组移动后不变的 ID。每组保留一个组头，空组也能接收行。可使用普通组头，或在创建列表时同时通过 `isPinnedHeader` 开启吸顶。

```swift
list.reordering = .grouped(
    isHeader: { $0.isHeader },
    onMove: { [weak self] source, destination in
        guard let self else { return }
        let stop = days[source.section].remove(at: source.row)
        days[destination.section].insert(stop, at: destination.row)
    })
```

`source` 与 `destination` 都是从 0 开始的 `IndexPath`，行号不含组头和页头。目标行号按移除源行后的数组计算，同组向下移动也无需手动减 1。组头只让位，不能被提起。普通行仍可通过 `canMove` 锁定，拖动无法跨过锁定行。

布局后调用以下方法可将第 2 组首行移到第 1 组首位，经过相同的规则校验，并触发同一回调。

```swift
list.moveItem(from: IndexPath(row: 0, section: 1), to: IndexPath(row: 0, section: 0))
```

## 节点与事务

需要异步测量、倒置列表或多层浮动头部时，直接使用 [HYListViewNode](../Sources/HYUIListView/ListView/ListViewNode.swift) 与 [HYListViewItem](../Sources/HYUIListView/Item/ListViewItem.swift)。节点模式下由宿主提交尺寸、留白和更新事务，删除使用旧索引，插入使用新索引，更新同时提供两个索引。具体测量与绑定时机可参考 [HostedListItem](../Sources/HYUIListView/Item/HostedListItem.swift)。

## Gallery 验收路径

在 [HYGallery.xcworkspace](../Example/HYGallery.xcworkspace) 中选择 HYGallery，打开「列表组件 → HYListView」。

1. 切到「未读」，点击文章。该行应从未读清单移除，并出现在已读清单中。滚动中从按钮区域起拖不应误切换状态。
2. 打开「样式」，在标准、紧凑、卡片和分组间切换。卡片模式隐藏分隔线选项，返回标准模式时恢复原偏好。点「重置」恢复默认样式。
3. 从右上角菜单插入文章、跳到末尾、移除已读或恢复数据。移除所有已读后在「已读」页应显示空状态。
4. 在 iPhone 横竖屏、iPad 分屏以及 Mac Catalyst 窗口中改变可用宽度，确认内容宽度和行高更新且阅读状态保留。用指针、键盘和 VoiceOver 激活按钮，每次只触发一次操作。
5. 恢复示例数据后，在分组模式下切到「已读」。第一辑只剩第 4 期，应显示完整圆角。点按该行后第一辑应消失。收起第二辑，切到「全部」，第二辑应保持收起并显示 5 篇。
6. 滚动到第三辑中间，在「样式」里关闭再开启「组头吸顶」。确认开关不会将列表滚回第一辑，顶部只有一个可点击的组头，继续滚动时第四辑自然顶替第三辑。
7. 从首页进入「左右侧滑」，右滑切换已读，左滑查看跟手的静音动画和删除按钮。开启「全滑执行首个操作」后，向左全滑只切换静音。切换到分组布局后，组头仍能折叠和吸顶。
8. 在支持多点触控的设备上，先单独开启「同一行允许双指」，再单独开启「允许多行同时侧滑」，最后同时开启。分别验证同一行和不同文章的拖动，确认手势取消或收起时没有触发操作。
9. 进入「分段列表」，向下滚动推荐频道，连续访问至少 4 个其他频道，再回到推荐。确认阅读位置恢复，未增删频道时累计创建的列表不超过 3 个。再次点按当前标题可回到顶部。
10. 在「样式」中切换胶囊标记、关闭左右翻页、反转频道顺序，再切换到 3 个频道。确认保留的频道仍显示原有收藏，标题点击可用。改变 iPad 或 Mac Catalyst 的窗口宽度，选中标题和内容应始终对应。
11. 从「列表组件 → 个人主页」进入。在头像、分段标题和正文上分别快速上滑，一次甩动应跨过吸顶点继续滚动内容。反向滑回时不松手也能展开资料头。
12. 半收起时横向切换到「文件」和「语音」，检查短列表与空列表能继续展开或收起。吸顶后切换至少四个分类并返回，核对原来的阅读位置。展开简介、调整窗口宽度，再切换「保留简介按钮」和指示器样式。
13. 进入「拖动排序」，在「部分可拖」下长按第 2 首拖过第 5 首，落点应停在锁定曲目前。切到「全部可拖」，拖至底部停留后反向拖回，检查边缘滚动和让位。关闭触觉反馈后重复操作，顺序仍能改变。关闭排序后应能正常滚动。
14. 在「拖动排序」中开启全部可拖，分别把手指停在上下边缘，预览应完整可见且列表连续滚动，反向移动手指后能继续换位。
15. 在「分组拖动排序」中，把第 2 天的「植物园」拖到第 1 天末尾，再拖入空的第 3 天。确认顶部提示显示正确的起止位置，组头保持先后顺序，空组可以再次接收行。
16. 进入「上下拉加载」，先试回拉再松手，再连续下拉和上拉。松手后首行应停在转圈下方，分页时末行应停在加载文案上方。请求结束前主动滚走，确认回调不会将列表拉回原边缘。打开「提前加载」，快速甩到底，每次手势最多新增一页。到末页后确认「加载更多」禁用，刷新成功后恢复。
17. 选择「模拟旧分页晚到」，等两秒后确认只有 16 条新版本数据。再试「下一次失败」、取消加载、空列表和短列表。切换分屏宽度时指示器仍应居中，手势和按钮触发次数相同。
18. 进入「混合列表与多选」，连续选择并达到上限后应可取消，标为不可选的内容无法选中。选中首个可见行并切换其类型，内容高度应变化且选择仍保留。切换单选、多选和编辑开关，验证首个选择保留、关闭编辑恢复整行宽度。
