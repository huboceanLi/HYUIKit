# 通用组件接入

部署基线为 iOS 15 和 Mac Catalyst 15。使用仓库的 [Podfile 辅助方法](../Scripts/local_pods.rb)。在应用 target 内按需选择安装方式。

```ruby
# 独立安装，在 Swift 中分别 import HYUIRow 和 HYUIImage
hyui_pods 'HYUIRow', 'HYUIImage'

# 或由总库导出，在 Swift 中 import HYUIKit
hyui_pods 'HYUIKit/Row', 'HYUIKit/Image'

# 保留原有默认组件，并增加搜索、列表和状态页
hyui_pods 'HYUIKit', 'HYUIKit/SearchBar', 'HYUIKit/ListView', 'HYUIKit/StateView'
```

使用列表时，在 post_install 中调用 `hyui_configure_pods(installer)`。完整工程见 [Gallery Podfile](../Example/Podfile)。下面十项均未添加到默认安装清单。Layout 仅依赖 UIKit，其余九项直接依赖 Design。组件间的组合由宿主完成。

| 独立 Pod | 总库选项 | 常用入口 | 可替换或配置的部分 |
|---|---|---|---|
| HYUILayout | HYUIKit/Layout | HYLayout | 安全区、方向、内边距、分列和剩余空间 |
| HYUIImage | HYUIKit/Image | HYImageView | 加载器、UIImageView、占位、失败图、降采样、动图 |
| HYUIRow | HYUIKit/Row | HYRow | 前后视图、中间内容、分隔线、箭头、最小高度 |
| HYUIStateView | HYUIKit/StateView | HYStateView | 插图、内容、主次操作、最大宽度 |
| HYUIProgress | HYUIKit/Progress | HYProgressView | 横条、圆环、颜色、粗细、不确定进度、中心视图 |
| HYUIHUD | HYUIKit/HUD | HYHUD.show | 自定义视图、延迟、最短显示时间、超时、触摸拦截 |
| HYUISearchBar | HYUIKit/SearchBar | HYSearchBar | 输入框、筛选视图、取消、加载、防抖 |
| HYUIRichText | HYUIKit/RichText | HYRichLabel | 属性文字、链接、选择、展开和收起 |
| HYUIContextMenu | HYUIKit/ContextMenu | HYContextMenu | 操作、原生菜单、预览控制器、确认回调 |
| HYUIPager | HYUIKit/Pager | HYPager、HYPage | 视图或控制器、标题、指示器、缓存、可见性回调 |

## 布局与主题

组件和示例内部使用 Frame。业务页面可以直接设置组件的 frame，也可以使用约束决定组件外框。自定义内容应能用 sizeThatFits 或固有尺寸测量。页面在内容、可用宽度或动态字号改变后重新测量。由外层容器扣过安全区时，内层使用默认的 safeArea 参数。

```swift
// 页面持有 search、row 和 state，初始化时将它们添加到 view。
override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    var layout = HYLayout(in: view, safeArea: true,
                          insets: .init(top: 8, leading: 16, bottom: 8, trailing: 16))
    search.frame = layout.takeTop(fitting: search)
    layout.takeTop(8)
    row.frame = layout.takeTop(fitting: row)
    state.frame = layout.remaining
}
```

leading 和 trailing 使用当前容器的阅读方向。columns 返回按阅读顺序排列的矩形，不消耗剩余空间。会受键盘和遮挡区域影响的页面可从 `HYViewport.resolve(in: view).frame` 构建布局，并传入当前阅读方向。

默认外观继承就近的设计环境，系统菜单由 UIKit 绘制。宿主提供的自定义视图和带明确颜色、字体的属性字符串由宿主维护。可在 [组件组合与样式](../Example/App/ComponentShowcase.swift) 中切换语言和主题，检查搜索内容、选中页和展开状态。

## 行、搜索与空结果

```swift
let row = HYRow(title: "我的收藏", subtitle: "仅自己可见")
row.showsDisclosureIndicator = true
row.addAction(UIAction { [weak self] _ in self?.openFavorites() }, for: .primaryActionTriggered)

let state = HYStateView(title: "没有结果", message: "试试其他关键词")
state.setAction("清空搜索") { [weak self] in self?.search.cancel() }
```

自定义子视图尺寸变化时调用行或状态页的 `invalidateContentSize()`。要沿用列表的空数据判断、刷新和跟随滚动策略，将状态视图交给列表的空页面接口。普通页面也可直接控制 isHidden。

`onTextChange` 收到已确认的文本，输入法组词期间等待确认。`onSearch` 默认防抖 0.3 秒，`submit()` 立即提交。程序赋值 `search.text` 不触发搜索。`cancel()` 清空并通知 onCancel。宿主负责取消已发出的网络任务，并用请求标识过滤过期结果。

## 图片加载、预取和复用

```swift
let avatar = HYImageView()
let request = HYImageRequest(url: url, maximumPixelSize: 144, allowsAnimation: false)
avatar.setImage(request, placeholder: UIImage(systemName: "person.circle"))
```

maximumPixelSize 表示最长边的像素数，零表示原分辨率。根据目标点数和当前窗口的 displayScale 选择。预取时使用相同加载器和请求，在可取消的 Task 中调用 `try await loader.image(for: request)`。同一加载器合并相同请求，最后一个订阅取消后停止底层任务。复用前调用 `avatar.prepareForReuse()`，重新绑定回调。旧任务即使晚返回也不会覆盖下一行。

内置加载器默认解码缓存预算为 48 MiB，网络响应缓存遵循 URLSession，本地文件不跨请求缓存。ImageIO 支持的小型 GIF 和 WebP 可播放动画，超过 120 帧或解码帧累计超过 24 MiB 时返回首帧。需要鉴权、独立账户缓存或流式动图时可注入 `HYImageLoading`，并按需传入 UIImageView 子类。

## 任务进度

```swift
let ring = HYProgressView(style: .circular)
ring.isIndeterminate = true
let hud = HYHUD.show(in: view, message: "正在同步",
                     configuration: .init(delay: 0.2, minimumDuration: 0.3), content: ring)
// 收到进度后在主线程更新
ring.isIndeterminate = false
ring.setProgress(0.65, animated: true)
// 成功、失败和主动取消都收敛到当前任务的句柄
hud.dismiss()
```

每次 show 都返回独立句柄。容器展示最近就绪的任务，结束后恢复仍在执行的上一项。只要有已就绪的阻塞任务，宿主就继续拦截触摸。默认超时 30 秒，仅关闭界面，不取消业务请求。长任务可传 `timeout: nil` 并自行关闭。

## 富文本、菜单与分页

- HYRichLabel 支持直接赋值 attributedText。setLink 使用 UTF-16 的 NSRange，越界或截断组合字符时返回 false。设置 maximumNumberOfLines 和 isExpandable 开启折叠。展开后在 onExpansionChange 中重新计算宿主行高。
- 长按或辅助点击使用 `HYContextMenu.attach(to:actions:)`，自定义系统菜单使用 `attach(to:menu:)`，按钮点击可用 `primary(on:menu:)`。闭包弱引用页面。列表换绑时 detach 旧菜单，用 isValid 检查稳定 ID。自建 UIAction 也应在执行时校验目标。
- HYPager 是子控制器。按 UIKit 的 addChild、添加视图、didMove 顺序安装。页面 ID 应稳定且唯一，改标题无需改 ID。默认缓存上限为 3，重要状态保存在模型中，便于页面淘汰后恢复。需要列表与资料头连续滚动时使用 ListView 的分段列表。
- [ListView 接入指南](ListView.md)说明如何按样式注册 HYListRow、限制复用池、开启单选或多选、设置禁选项和编辑模式。两项能力均包含在 HYUIListView 内。参考[混合列表与多选](../Example/App/MixedListGallery.swift)。

## 升级和验收

原有宿主需要选图内编辑时加装 `HYUIMediaPicker/Editing`。需要 Toast 内置动画或 .lottie 时加装 `HYUIToast/Lottie`。重新执行 pod install。独立角标和按钮共享 HYUIBadgeRendering，现有导入方式保持不变。

在 iPhone 横竖屏、iPad 分屏和 Mac Catalyst 连续缩放窗口下重复验收。覆盖大字号、阿拉伯语、深浅色、键盘输入、鼠标辅助点击、减弱动态效果、快速换页、快速滚动复用和多个任务乱序结束。确认内容不会越界、过期回调不会覆盖当前界面、移出窗口后动画停止。
