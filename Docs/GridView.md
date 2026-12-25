# HYGridView

[网格示例](../Example/App/GridGallery.swift)提供自适应列宽、三列竖卡片、四列正方形、表情、吸顶分组和上下加载。点导航栏的列表图标可以在同一数据源上切换 HYListView 和 HYGridView。两种容器各自管理节点，页面只传递选择策略、已选 ID 和滚动锚点。

## 安装与最小用法

iOS 和 Mac Catalyst 的部署下限均为 15。参考 [Example/Podfile](../Example/Podfile)，在同一个 target 内选择以下任一方式，宿主的 post_install 需要调用 `hyui_configure_pods(installer)`。

```ruby
hyui_pods 'HYUIKit/GridView'  # import HYUIKit
# hyui_pods 'HYUIGridView'    # import HYUIGridView
```

```swift
import HYUIKit
import UIKit

struct Photo: Identifiable, Equatable {
    let id: Int
    let title: String
}

let grid = HYGridView<Photo, UILabel>(
    columns: 3,
    makeView: { UILabel() },
    configure: { label, photo in
        label.text = photo.title
    })
grid.apply([Photo(id: 1, title: "湖畔")])
```

在主线程添加到宿主视图，在 `viewDidLayoutSubviews()` 中按当前可用区域设置 `grid.frame`。宿主也可用外部约束决定位置和尺寸，网格不会修改自己的外框或约束设置。安全区由宿主统一处理。内容视图由网格分配外框，视图内部布局归创建者管理。

## 布局和数据

- 默认三列正方形。`.columns(3, aspectRatio: 0.75)` 使用宽高比 3:4，`.fixed(columns: 4, height: 64)` 适合工具面板，`.adaptive(minimumWidth: 96)` 根据容器宽度和间距选择列数。用 `itemSpacing`、`lineSpacing` 和方向性的 `contentInsets` 局部调整。
- 分组时调用 `apply(sections:)`。传入的 `HYGridSection` 可以分别设置 `header` 和 `footer`。例如 `HYGridSupplementary(height: 40) { UILabel() }`。进入视口时创建组头或尾注，滚出后释放。设置 `pinsSectionHeaders = true` 开启吸顶。
- `apply` 要求全部分组内的 ID 唯一。重复 ID 返回 false 并保留原快照。展示回调中提交新快照，当前轮结束后只处理最后一份有效数据。模型等值比较包含影响展示的所有字段。`animated: true` 对新进入的节点淡入，对保留的节点移动，减少动态效果时跳过。
- `apply(items, preserving: .top)` 尽量保持顶部可见项的位置。目标删除时优先使用该侧仍然存在的可见项。手动保存与恢复使用 `captureAnchor(at:)` 和 `restoreAnchor(_:animated:)`。网格按整行定位，换列或从列表切换后，同一行前面可能出现其他 ID。首尾位置受可滚动范围限制。
- `reconfigure(ids:)` 重新读取指定项的注册和配置。主题、字体等外部状态改变时调用 `invalidatePresentation()`。自定义内容和分组视图从宿主获取设计快照，默认选中图使用系统动态色和宿主 tintColor。

## 复用、生命周期与加载

单一内容使用 `makeView` 和 `configure`。异构内容先为每种样式建立一份 `HYGridItem<Model>`，再通过 `HYGridView<Model, UIView>(item:)` 按模型选择已有注册。重复创建注册会失去复用机会。闲置池按注册隔离，所有类型合计默认最多 64 个节点，设置 `reuseLimit: 0` 可关闭。一次视口更新内先回收再分配，最后裁掉超额闲置节点。

- `onWillDisplay` 启动展示任务。`onDidEndDisplaying` 先于 `prepareForReuse`，适合停止播放、取消请求。相同 ID 更新内容可以直接重新绑定，`configure` 要覆盖上次的可变状态。异步回调在主线程使用 `grid.isDisplaying(photo, in: view)` 检查模型版本和视图身份，同版本多次请求的先后顺序由业务请求凭据判定。
- `prefetch = .init(rows: 2, start: …, cancel: …)` 按行数乘当前列数设置视口两侧的预取数量。模型变化、可见、离开范围、隐藏或离窗都会撤销对应的预取。预取请求与可见内容的请求需要独立管理。
- `onTap` 处理普通激活。`selection = .single` 或 `.multiple(maximumCount: 9)` 开启选择，支持 `canSelect`、自定义指示器、预选和编辑模式。普通模式下内容里的控件优先响应，编辑选择时整格响应。未开启点击和选择的纯展示内容不会额外创建按钮。
- `pullToRefresh`、`loadMore` 和 `loadMorePreloadDistance` 与 [ListView](ListView.md) 共用加载状态机。刷新会取代分页，连续触发、超时和晚到结果由请求管理。数据、游标和界面变更都应放在 `request.finish { … }` 内。请求外提交不同数据会取消旧请求。
- 空数据时可以传入 `emptyView` 作为滚动层背后的背景，默认跟随拖动，`emptyViewFollowsPull = false` 将其固定。背景不拦截上下拉手势。

## 性能对比

打开「网格组件 → 网格性能对比」，两种容器轮流使用同一个视口和同一批预生成模型。页面显示单轮结果。要复现固定尺寸、多轮对比，在 HYGallery 的测试目标中运行 [GridBenchmarkTests.testSameViewportAndWorkload](../Tests/HYGalleryTests/GridBenchmarkTests.swift)，查看日志中的 `GRID PERF`。

[基准实现](../Example/App/GridBenchmark.swift)对两边均使用四列、零间距、相同的 UILabel 绑定。UICollectionView 使用系统 Flow Layout 并关闭预取，网格也不开启预取。自动测试固定 360 × 540 点，10,000 项。每轮先创建容器并首次布局，再连续滚动 240 步、每步 10 点，最后做 32 次确定性远跳。每次在计时区间外校验可见 ID、文本和位置，并统计创建与绑定次数。第 0 轮预热，第 1 至 4 轮交替顺序，分别取中位数。

时间为主线程同步调用与布局的累计毫秒数。GridView 首次提交还包括稳定 ID 建索引及去重，系统基线直接从数组按下标取值。测试不包含图片解码、网络、GPU 合成、自然惯性或实际帧率。用真机和真实图片负载评估生产体验时，还应关注峰值内存、主线程卡顿、滚动方向反转和图片请求取消。

[网格测试](../Tests/HYUIGridViewTests/GridTests.swift)还覆盖十万项跳转、宽窗口整屏切换、闲置上限、跨类型复用、RTL、约束宿主、位置恢复、预取、嵌套按钮和晚回调。

### 初次对照记录

Xcode 27.1，iPhone 18 Pro 和 iPad Pro 11 英寸 M5 使用 iOS 27.0 模拟器，Mac Catalyst 在本机 arm64 上运行。每格依次为 HYGridView 和 UICollectionView 的中位数，单位为毫秒。最后一行沿用 Debug 测试宿主，单独将 Swift 优化级别设为 `-O`。

| 环境 | 首屏 | 连续滚动 240 步 | 远跳 32 次 |
|---|---:|---:|---:|
| iPhone · Debug | 3.01 / 2.33 | 12.28 / 16.76 | 8.59 / 19.01 |
| iPad · Debug | 2.94 / 2.36 | 11.59 / 14.75 | 8.17 / 18.42 |
| Mac Catalyst · Debug | 3.00 / 2.14 | 10.98 / 16.09 | 11.12 / 22.79 |
| iPhone · Swift `-O` | 3.04 / 2.39 | 12.05 / 16.79 | 7.89 / 18.87 |

本次所有轮次两边均创建了 28 个内容视图、绑定 900 次，校验发现 0 次错位。这个场景中系统基线首屏用时较短，虚拟网格在滚动和远跳阶段同步用时较短。设备、数据和编译选项都会影响结果，回归测试仅断言正确性及复用数量，不设固定耗时门槛。
