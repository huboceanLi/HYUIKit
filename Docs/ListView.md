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
- 单装列表会引入 HYAsyncDisplayKit、HYSwiftSignalKit 和 HYUIKitRuntimeUtils。默认总库通过 HYUIDesign 共用 HYSwiftSignalKit。Core 保持独立。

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
- `makeView` 只在行进入加载范围时创建视图，适合安装子视图、约束和事件。`configure` 可能多次执行，需覆盖所有可变状态。列表会持有闭包，回调宿主时按需使用弱引用。
- `apply(_:animated:)` 接收完整快照。同一轮布局前只提交最后一份有效数据。ID 必须稳定且唯一，重复时返回 false 并保留原快照。推荐值类型，等值比较应覆盖影响显示及高度的字段，包括样式。
- `items` 是最近接受的快照。调用 `scrollToItem(id:animated:)` 时可直接提供刚插入的 ID。目标在布局前被筛掉时忽略请求。若已开启减弱动态效果，列表跳过增删和定位动画。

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
