# HYUIKit 0.2.0 · 总库、独立组件及统一设计配置

iPhone、iPad 和 Mac Catalyst 共用一份 UIKit 源码。部署基线为 iOS / Catalyst 15。组件库与 HYGallery 统一使用 CocoaPods，ListView、GridView、ImageEditor、MediaPicker、Storage、TabBar 和 TransitionKit 按需选装。[布局、图片、通用行、状态页、进度、HUD、搜索、富文本、菜单和分页](Docs/Components.md)也支持独立安装或从总库选装。本地开发时将 HYUIKit 与宿主项目放在同级目录。

HYUIKit 采用 [Proprietary 专有许可](LICENSE)，仅限公司内部使用。

当前版本用于本地开发。模块依赖与配置流程见[架构说明](Docs/Architecture.md)，工程检查、界面验收及发布前核对事项见[开发指南](Docs/Development.md)。

## 先看效果

首次运行时，在仓库根目录安装示例依赖并打开 [HYGallery.xcworkspace](Example/HYGallery.xcworkspace)。

```sh
pod install --project-directory=Example --deployment
open Example/HYGallery.xcworkspace
```

在 Xcode 中选择 `HYGallery` Scheme，选中 iPhone、iPad 模拟器或 My Mac（Mac Catalyst），按 `⌘R` 运行。需要签名时使用自己的开发团队。
从旧版更新后，请关闭旧窗口，重新安装依赖并打开上述工作区。

HYGallery 可独立运行。首页按设计系统、反馈组件、列表组件、网格组件、基础组件、导航与转场、动画实验室、媒体组件、文件存储和综合示例分组。在顶部切换「库默认」「琥珀」「森林」和明暗模式，当前窗口内的页面共享选择。

先打开「设计系统 → [全局配置测试中心](Example/App/DesignContextGallery.swift)」。切换主题、明暗、字号、语言或方向，查看通知次数和差异。试着在输入、列表滚动、按钮加载和弹层展示期间切换。目录、测试中心、拖动排序和动画实验室支持跟随系统、简体中文、英语和阿拉伯语。全局设置在重启后恢复，当前窗口按场景保存，仅本页和局部预览临时生效。切回全局会清除当前窗口的覆盖。右上角重置选定范围。

在 CocoaPods 示例中，进入「列表组件 → HYListView」打开阅读清单，或选「分组列表」直接体验组头吸顶、折叠和筛选。点右上角「样式」可切换标准、紧凑、卡片和分组布局，并在分组模式下开关「组头吸顶」。「左右侧滑」示例提供已读、静音和删除操作，可在样式中分别切换全滑、同一行双指与多行同时侧滑。阅读清单和样式控制器都使用 [HYListView](Docs/ListView.md)。

「网格组件 → [HYGridView](Docs/GridView.md)」支持切换列数、分组吸顶、表情、多选和加载。导航栏可切换列表与网格。「网格性能对比」可重放相同数据和滚动路径。

「[拖动排序](Docs/ListView.md#拖动排序)」演示播放队列中的锁定行、边缘滚动和读屏移动操作。切换配置时保留已完成的排序和当前模式。

「[分段列表](Docs/ListView.md#分段列表)」支持点击标题、左右翻页、下划线或胶囊指示器。每页使用 HYListView，按需加载并复用最多 3 个列表实例。「[个人主页](Docs/ListView.md#连续滚动的资料头)」可体验顶部资料连续收起、分段栏吸顶和自定义伸缩指示器。普通列表也能独立设置页头。

进入「动画实验室 → [TransitionKit](Docs/TransitionKit.md)」可体验转场接续、父子叠加、分轴、手动进度、节点、组件生命周期和原生动画。选择「TransitionKit + ListView」可连续点选地点，观察图标飞入行程卡片。另有两个[组合动画示例](Docs/TransitionKit.md#组合动画)，「星轨信使」支持发射和手动倒放，「黑胶唱片架」支持从列表展开唱片、暂停和收起。

进入「基础组件 → HYInput」打开[输入框示例](Example/App/InputGallery.swift)，体验单行清除、多行增长、中文组词、超限计数和粘贴过滤。

进入「导航与转场 → HYNavigation」打开[导航栏示例](Example/App/NavigationGallery.swift)。切换长标题、双图标、图文混排和仅文字，在 Duo 上观察系统侧栏，再进入编辑页测试加载、重试与返回。

进入「基础组件 → HYKeyboard」打开[手机号登录示例](Example/App/KeyboardGallery.swift)。从灰色 Continue 向下拖过键盘上沿，再向上拉回。输入数字后可用同样的手势检查是否误触提交。

进入「组合示例 → 组件组合与样式」体验[分页、搜索、长按菜单和多任务进度](Example/App/ComponentShowcase.swift)。进入「列表组件 → 混合列表与多选」体验[异构行复用和编辑选择](Example/App/MixedListGallery.swift)。

进入「基础组件 → HYBadgeView」打开[独立角标示例](Example/App/BadgeGallery.swift)。切换红点和数字，对比普通图标上的角标与列表行末尾的气泡。选择 0 清除，再切回数字。

进入「基础组件 → HYButton」打开[按钮示例](Example/App/ButtonGallery.swift)。按住按钮查看高光，连点提交并切换「允许提交」，确认加载结束后仍遵循开关状态。

在「未读角标」中点铃铛切换红点。切换 1 和 12 对比数字增减时的滚动，选择 128 查看 99+。点消息清零后立即选择新数量，检查新气泡是否保留。打开「消息加载中」后修改数量，关闭开关检查最新角标。

进入「反馈组件 → HYAlert」可体验 [13 个弹窗示例](Example/App/AlertGallery.swift)。在页面顶部切换材质、双按钮排列和遮罩行为，再测试长文、勾选、输入、提交和关闭。

进入「反馈组件 → HYSheet」可体验 [12 个面板示例](Example/App/SheetGallery.swift)，包括自定义详情、长列表、时间选择、输入校验、失败重试和宽窗口锚定。

进入「反馈组件 → HYToast」可使用 35 个测试入口。修改顶部输入框里的文案后，可直接显示或到「布局」组合预览。右上角可清空当前提示与等待队列。

| 分类 | 测试内容 |
|---|---|
| 样式（10） | 文字、内置动画、图片、示例 App 的静音动画、缺失资源回退、自定义视图与局部主题 |
| 布局（2） | 图标、位置、宽度、时长和底部间距组合，以及超出时长范围时的回退 |
| 队列（10） | 并排、纵排、补位、去重、分批、追加与替换 |
| 交互（6） | 限时撤销、常驻重试、替换、长按钮、并排操作与触摸穿透 |
| 避让（7） | 键盘、底部输入栏、无效参考线、局部区域和多容器隔离 |

进入「综合示例 → 名片示例」可对比不同组件在同一页面的配合效果。

| 来源 | 浅色主色 | 按钮圆角 | 弹窗按钮 | 提示时长 |
|---|---|---:|---|---:|
| [库默认](Sources/HYUIDesign/Resources/HYUIConfig.json) | `#1664CF` | 12 pt | 自适应 | 3 秒 |
| [琥珀](Example/Design/Amber/HYUIConfig.json) | `#A0440B` | 6 pt | 优先横排 | 2 秒 |
| [森林](Example/Design/Forest/HYUIConfig.json) | `#23673E` | 20 pt | 纵排 | 4 秒 |

1. 开启「本页按钮圆角 24 pt」，查看「分享名片」按钮，再关闭开关恢复当前主题配置。
2. 点「分享名片」对比弹窗排列和材质。开启「模拟首次提交失败」后，可在弹窗中原地重试。没有真实分享或网络操作。
3. 在「Toast 提示」里点「并排提示」查看两条消息，点「常驻提示与撤销」测试按钮。点「切换状态」看底部操作列表，点「编辑名片」看 Sheet 或宽窗口锚定面板。点头像看二级页面。
4. 切换深浅色、旋转屏幕、调整窗口和字号。玻璃材质与转场受系统版本、辅助功能和可用空间影响。

## Duo 与可变窗口布局

布局按窗口和当前容器计算，不读取设备型号。主页面、二级页和弹层可以各自持有独立布局。设计依据见 Apple 的 [iPhone Duo 界面指南](https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo) 和 [UIView.ReservedRegion](https://developer.apple.com/documentation/uikit/uiview/reservedregion)。

| 预览场景 | 应观察到的效果 |
|---|---|
| 外屏或紧凑分栏 | 保持单列，即使外屏横放也不强制分栏。导航按钮的位置交给系统，卡片和提示避开边缘 |
| 内屏竖向 | 内容居中并限制阅读宽度。键盘弹出后减小可用高度，继续保持竖向排版 |
| 内屏横向 | 当连续可用宽度至少为 680 pt、水平尺寸类别为常规且未使用辅助功能大字号时，名片与参数卡并排；空间不足时恢复单列 |
| 半折叠、有遮挡 | iOS 27.1 起在支持该接口的 SDK 下，按活动分隔区和遮挡区选择连续空间。上下区域同等大小时，贴底组件优先下方 |
| iPad 分屏、Mac Catalyst 缩放、普通手机旋转 | 同一套宽度与方向规则。未使用预留区域 API 的环境继续使用安全区、尺寸类别和键盘布局指南 |

[HYViewport](Sources/HYUIDesign/Design.swift) 只计算几何信息。[HYContentArea](Sources/HYUIDesign/DesignUI.swift) 提供动态更新的布局参考区域。自定义 Alert、贴底操作列表和 Toast 已在组件内部接入。系统导航与面板由 UIKit 管理。宿主页面如需双列，主动调用布局接口，库不会遍历或重排宿主已有视图。

```swift
// 在 viewDidLoad 中安装一次。回调给出宿主坐标系中的可用区域。
let area = HYContentArea(in: view)
area.onLayout = { [weak self] rect in
    self?.scroll.frame = rect
}
```

在 [示例页](Example/App/Gallery.swift) 中切换配置、开启本页圆角覆盖，再依次展开、旋转、半折叠和收起。检查输入文案与开关状态是否保留。分别在弹窗提交、提示并排、编辑面板弹出键盘时重复变化，确认没有遮挡或重复回调。几何测试使用自定义尺寸，实际屏幕效果仍需设备或模拟器验收。

## 本地接入

### CocoaPods

当宿主与 HYUIKit 同级时，在宿主 Podfile 顶部加载本地脚本，在需要的 target 内选择一种组合。实际示例见 [Podfile](Example/Podfile)。

```ruby
require_relative '../HYUIKit/Scripts/local_pods'

# 以下调用放在现有 target 内，按需选择一行
hyui_pods 'HYUIKit'
# hyui_pods 'HYUIKit/ListView'         # 仅列表
# hyui_pods 'HYUIKit/GridView'         # 仅网格
# hyui_pods 'HYUIKit/Row', 'HYUIKit/Image' # 按需组合
# hyui_pods 'HYUILayout'                # 单装 Frame 布局工具
# hyui_pods 'HYUIMediaPicker/Editing'   # 选择器带编辑
# hyui_pods 'HYUIToast/Lottie'          # 提示带动画
# hyui_pods 'TransitionKit'             # 独立转场
# hyui_pods 'HYUIKit/TransitionKit'     # 从总库选装
# hyui_pods 'HYUIKit/ListView', 'HYUIKit/TransitionKit'
# hyui_pods 'HYUIImageEditor'          # 独立编辑 UIImage，无需相册权限
# hyui_pods 'HYUIKit/ImageEditor'      # 由总库导出图片编辑器
# hyui_pods 'HYUIMediaPicker'          # 独立安装图片选择器
# hyui_pods 'HYUIKit', 'HYUIKit/MediaPicker'  # 默认组件和图片选择器
# hyui_pods 'HYUIStorage'              # 独立安装沙盒存储
# hyui_pods 'HYUIKit/Storage'          # 通过总库仅导出存储模块
# hyui_pods 'HYUIKit', 'HYUIKit/ListView'  # 默认组件和列表
# hyui_pods 'HYUIToast'
# hyui_pods 'HYUITabBar'               # 单装悬浮玻璃底栏，自动安装 Lottie 4.6.1
# hyui_pods 'HYUIKit', 'HYUIKit/TabBar' # 默认组件加底栏
# hyui_pods 'HYUIBadge'                # 仅安装角标及设计依赖
# hyui_pods 'UIKitExtensions'          # 仅安装扩展模块
# hyui_pods 'HYUIButton', 'HYUIAlert'
```

[本地脚本](Scripts/local_pods.rb) 读取各 podspec，将所需的传递依赖指向同一工作副本。每个 target 用一次调用列出所需模块。宿主 target 的最低部署版本应为 iOS 15 或更高。使用 `use_frameworks!` 时各 Pod 生成静态 framework。

使用 ListView、GridView 或 TransitionKit 时，在 post_install 回调中调用 `hyui_configure_pods(installer)`，可统一底层依赖部署版本并适配 Mac Catalyst，参见[接入示例](Docs/TransitionKit.md#选装)。

执行 `pod install` 后打开宿主工作区。原先使用模板中 `pod 'HYUIKit', :path => '../'` 的工程，请改用上述脚本，并按 Podfile 所在目录调整相对路径。仅声明总库的本地路径无法指定全部独立 Pod 的本地来源。远端依赖规格和版本标签尚未发布。

### Swift 调用

```swift
import HYUIKit

// 在可见页面的主线程调用
HYToast.show("已保存", in: view)
HYToast.show("处理完成", in: view, duration: 5)
let save = HYButton("保存") { /* 由宿主处理 */ }
let input = HYInput.make(placeholder: "姓名")
```

只装提示子库时使用 `import HYUIToast`，调用方式保持一致。CocoaPods 通过 [Subspecs](Sources/HYUIKit/Subspecs) 分别导出所选模块。ListView 目前仅支持 CocoaPods。这里使用 Swift 的 `@_exported import`，升级编译器时需回归导入行为。

## 全局配置与自动继承

升级后在宿主执行一次 `pod install`，HYUIDesign 会引入 HYSwiftSignalKit 0.1.2。标准组件省略配置即可使用应用默认值。建议在每个窗口创建时绑定一次，让 UIKit 的外观、布局方向和强调色一起切换。

```swift
// 窗口创建时
HYDesignContext.shared.attach(to: window)

// 在页面中创建组件
let field = HYInput.singleLine(title: "姓名", placeholder: "填写姓名")
let save = HYButton("保存") { /* 提交 */ }
HYNavigation(self).configure(title: "编辑")
HYToast.success("已保存", in: view)
```

### 保存偏好与恢复主题

共享配置默认使用 `UserDefaults.standard` 的 `HYUIKit.design.v1`。外观、应用内字号、语言标识和布局方向会自动保存。自定义主题需要在每次启动时注册稳定标识，建议在创建窗口前完成。

```swift
let context = HYDesignContext.shared
let brand = try HYDesign.current.applying(
    overrides: Data(##"{"colors":{"Brand_1":{"light":"#126751","dark":"#92D8A5"}}}"##.utf8))
context.usePreferences(.init(themes: ["brand": brand]))

// 只在用户主动切换时调用，避免每次启动都覆盖已恢复的偏好
context.update {
    $0.theme = brand
    $0.appearance = .dark
    $0.fontScale = 1.25
    $0.localization = HYLocalization("en")
}
```

- 仅保存本层显式选择。主题按注册的设计包完整匹配，只存标识。升级后按同一标识读取新资源。未注册的主题仅在内存生效，已下线的主题回退到上级或初始设计。
- 独立创建的 Context 和子级默认使用内存。窗口要保存偏好，可调用 `scene.usePreferences(.init(key: "appearance." + session.persistentIdentifier, themes: ["brand": brand]))`。场景被永久丢弃时用相同键创建 `HYDesignPreferences` 并调用 `clear()`。参考 [Gallery 启动及场景管理](Example/App/App.swift)。
- `usePreferences` 会立即用指定记录替换本层选择。不同账号应使用不同键。`usePreferences(nil)` 断开存储并恢复继承，保留原记录。`reset()` 同时清除当前选择和对应记录，其他作用域的记录不受影响。

### 多语言资源

[组件库字符串目录](Sources/HYUIDesign/Resources/Localizable.xcstrings) 随 HYUIDesignResources.bundle 安装，内含简体中文、英语和阿拉伯语。将业务文案放入 App target 的 [Localizable.xcstrings](Example/App/Localizable.xcstrings)，在 Xcode 中手动管理动态键。组件通过原始键订阅更新。

```swift
let save = HYButton("hy.action.save") { /* 提交 */ }
HYToast.success("hy.status.saved", in: view)
let context = HYDesignContext.shared
context.update { $0.localization = .init("ar") }  // 阿拉伯语，自动 RTL
context.update { $0.localization = .init() }      // 跟随系统
context.update { $0.localization = nil }          // 恢复继承

let snapshot = view.hyResolvedDesignContext.snapshot
let title = snapshot.text("profile.title", fallback: "个人资料")
let count = 2
let summary = snapshot.formatted("gallery.updates", defaultValue: "\(count) 次通知")
```

普通文本按运行时词表、宿主同语言资源、组件库同语言资源、各自开发语言、`fallback`、原键的顺序查找。语言标识支持区域回退，例如 `en-US` 可匹配 `en`。宿主可提供同名键覆盖组件库。`HYLocalization("en", strings: ["hy.action.save": "Apply"])` 只在当前运行中覆盖词条，重启后重新读取资源。参数与复数使用 `formatted` 和字符串目录中的复数变体，由 Foundation 按语言处理。自定义 UI 需在订阅回调中重新取文案。

### 覆盖某个窗口、页面或容器

```swift
// 窗口需要独立选择时，在窗口创建处改用子级
let scene = HYDesignContext.shared.child()
scene.attach(to: window)

// 页面挂载后，从当前生效的配置派生局部偏好
let local = view.hyResolvedDesignContext.child()
local.update { $0.appearance = .dark }
view.hyDesignContext = local

// 移除本层覆盖，恢复继承
view.hyDesignContext = nil
```

| 调用方式 | 配置来源 |
|---|---|
| 不传参数 | 从组件所在视图向上查找最近的 `hyDesignContext`，再回退到窗口和 `HYDesignContext.shared` |
| `context: local` | 只订阅指定配置，跨容器移动时继续使用它 |
| `design: .current` 或显式设计包 | 使用固定快照，系统动态颜色和动态字号仍由 UIKit 处理 |

同时接受两个参数的入口以 `context:` 优先。HYNavigation 跟随所属页面。Toast 跟随展示容器，Alert 和 Sheet 将来源页的配置传递给弹层及其中的默认组件。

### 自定义页面和列表

普通 UIKit 视图可用 `hyDesignSource()` 订阅层级变化。`hyResolvedDesignContext` 适合一次性读取或派生子级。组件库不会改写业务输入值、富文本或自定义菜单。

```swift
let source = view.hyDesignSource()
let label = source.label("姓名", HYFont.f17.regular)
source.bind(self, key: "editor") { page, snapshot, changes in
    if changes.contains(.theme) {
        page.view.backgroundColor = snapshot.design.color(.canvas)
    }
}
```

- `bind` 通过第一个参数传回对象。闭包里直接使用该参数，避免强引用页面。对象释放后自动取消，同一对象上的同名绑定会替换旧绑定。需要手动管理时，用 `observe` 并保存返回值，调用 `cancel()` 停止接收。
- `context.child()` 可单独覆盖主题、明暗模式、字号或语言。子级的明暗模式和字号独立继承父级，显式设置的字段保持本地选择。设为 `nil` 恢复单项继承，`reset()` 清空当前作用域所有覆盖。
- `font.scale` 默认 1，配置文件接受 0.75 到 2。运行时倍率限制在这个范围。应用倍率先于系统动态字体，`HYFont.system.fixed` 同时跳过两种缩放。
- 语言默认决定布局方向，可用 `direction: .rightToLeft` 等显式覆盖。输入值、富文本、菜单内容和自定义视图由宿主管理。
- 自定义列表行通过宿主绑定配置，用 `invalidatePresentation()` 更新行高和内容，见[列表接入](Docs/ListView.md)。

## HYImageEditor 图片编辑器

单装 `HYUIImageEditor` 或选装 `HYUIKit/ImageEditor` 可直接对 UIImage 进行裁剪、透视校正、调色、涂鸦和文字标注。独立编辑器与选图预览共用黑色画布和工具栏，编辑模式下从大图直接进入对应工具。编辑完成后返回合成图和可继续修改的草稿。示例入口为 HYGallery → 媒体组件 → HYImageEditor，详见[图片编辑接入指南](Docs/ImageEditor.md)。

## HYMediaPicker 图片选择器

单装 `HYUIMediaPicker` 时导入同名模块，选装 `HYUIKit/MediaPicker` 时导入 `HYUIKit`。宿主先在 Info.plist 填写 `NSPhotoLibraryUsageDescription`，再从当前页面调用。

```swift
import HYUIMediaPicker

HYMediaPicker.show(from: self, configuration: .init(maximumCount: 9)) { result in
    guard case let .selected(assets) = result else { return }
    let identifiers = assets.map(\.localIdentifier)
    print(identifiers.count)
}
```

需要选图内编辑时显式安装 `HYUIMediaPicker/Editing`。基础版调用 `showEditing` 会回调 `.unavailable`。使用 [HYMediaPicker.showEditing](Docs/ImageEditor.md#选择器内编辑) 在预览中编辑，并优先读取返回项的 `editedImage`。原有 `show` 只返回相册资源。

HYGallery → 媒体组件 → HYMediaPicker 可测试单选、多选、横滑连选、缩放和预览。预选回填、有限访问、原图获取及上游许可证见[接入指南](Docs/MediaPicker.md)。

## HYUIStorage 沙盒存储

独立安装使用 `import HYUIStorage`，选装 `HYUIKit/Storage` 时使用 `import HYUIKit`。模块只依赖 Foundation，默认安装总库时不会引入。示例入口在 HYGallery 的「文件存储」分区。

```swift
import HYUIStorage
import Foundation

func savePreview(_ data: Data) async throws -> URL {
    let storage = HYStorage.shared
    let url = try await storage.save(data, named: "preview.jpg", in: .media(.image))
    let images = try await storage.size(of: .media(.image))
    print(images.fileCount, images.formatted)
    return url
}
```

默认写入 `Documents/media/image/preview.jpg`。可重新下载的内容可改用 `HYStorage(root: .caches)`。空间隔离、自定义目录、分类统计与清理保护见 [HYUIStorage 使用指南](Docs/Storage.md) 和 [单元测试](Tests/HYUIStorageTests/StorageTests.swift)。

主应用和扩展可通过 `let shared = try HYStorage.appGroup(groupID)` 访问同一共享空间。各 Target 需要分别启用同一个 App Group，扩展建议只安装 `HYUIStorage`。共享文件统一放在组容器的 `storage/` 下，读取、保存、统计和清理沿用现有 API。详见 [App Group 接入与协调](Docs/Storage.md#app-group-共享文件)。

## UIKitExtensions 字符串扩展

独立安装后使用 `import UIKitExtensions`，通过总库或 `HYUIKit/Extensions` 安装时使用 `import HYUIKit`。公开接口和边界约定见 [String 扩展](Sources/UIKitExtensions/String+UIKitExtensions.swift) 和 [测试用例](Tests/UIKitExtensionsTests/StringExtensionsTests.swift)。

UIKitExtensions 的方法和属性统一使用无前缀命名。升级时请移除原有调用的 `hy` 前缀并将首字母改为小写。字符串的字符数组使用 `characterArray`，摘要使用 `md5`。类型名 `HYStringUnit` 和 `HYStringRounding` 保持不变。

```swift
let title = "  示例😊  ".trimmed
let characters = title.characterArray                     // ["示", "例", "😊"]
let prefix = title.substring(to: 3)                       // "示例"
let expanded = title.substring(to: 3, rounding: .outward) // "示例😊"
let length = "A中😊".weightedLength                        // 7
let part = "A中😊".substring(to: 3, unit: .weighted)       // "A中"
let value = "item42".firstMatch(pattern: #"item(\d+)"#, group: 1)
let duration = String.minutesAndSeconds(100)              // "01:40"
```

截取默认使用 UIKit 的 UTF-16 偏移。加权模式按每个 ASCII 单元 1、非 ASCII 单元 2 计数。两种模式都保留完整字符。越界返回 `nil`，合法空范围返回空字符串。查询参数编码针对单个值，MD5 仅供已有摘要格式兼容。

## UIKitExtensions 图标渲染

单独安装时导入 `UIKitExtensions`，通过总库使用时导入 `HYUIKit`。以下示例各自独立，完整说明见 [UIImage 扩展](Sources/UIKitExtensions/UIImage+UIKitExtensions.swift) 和 [测试用例](Tests/UIKitExtensionsTests/UIImageExtensionsTests.swift)。

```swift
// 单色图标跟随控件的 tintColor。
imageView.image = icon.templateImage()
imageView.tintColor = .label

// 多色图标保留原色。
imageView.image = icon.originalImage()

// 按钮各状态分别染色。
button.setImage(icon.tinted(with: .systemGray), for: .normal)
button.setImage(icon.tinted(with: .systemBlue), for: .selected)

// 仅当资源整体偏淡时，先归一化再转为模板图。
imageView.image = icon.normalizedAlpha().templateImage()
```

归一化会扫描静态位图，将最不透明的像素提升到完全不透明，保留其他像素的相对透明度。建议复用处理后的图标。设计上需要保留半透明效果时可直接使用原图或模板图。

## UIKitExtensions 视图布局与窗口信息

手动布局时使用 [UIView 几何属性](Sources/UIKitExtensions/UIView+Geometry.swift)。位置、边缘和中心点使用父视图坐标系。设置边缘只平移视图，保持尺寸不变。

```swift
iconView.size = CGSize(width: 24, height: 24)
iconView.origin = CGPoint(x: 16, y: 12)
titleLabel.left = iconView.right + 8
titleLabel.centerY = iconView.centerY
```

[CGRect 几何属性](Sources/UIKitExtensions/CGRect+Geometry.swift) 使用 `originX`、`originY` 读写原点，使用 `signedWidth`、`signedHeight` 读写带符号的尺寸。系统的 `width` 和 `height` 保持只读。边缘和中心点的移动方式与视图一致。

```swift
let row = bounds.replacing(y: 12, height: 44)
var icon = CGRect(x: 0, y: 0, width: 24, height: 24)
icon.center = row.center
icon.left = row.left + 16
```

在控制器的 `viewDidLayoutSubviews()` 中可通过 [UIViewController 扩展](Sources/UIKitExtensions/UIViewController+Metrics.swift) 读取 `navigationBarHeight` 和 `tabBarHeight`。这两个属性读取系统栏自身的高度。容器缺失、视图未加载或系统栏隐藏时返回 0。

在布局回调中读取[当前视图安全区](Sources/UIKitExtensions/UIView+SafeArea.swift)和[所属窗口信息](Sources/UIKitExtensions/UIWindow+Metrics.swift)。这些值随视图层级和场景变化，每次读取时重新获取。

```swift
let safeFrame = view.safeAreaFrame        // 当前视图坐标系
let windowSize = view.windowSize          // 分屏或缩放后的窗口尺寸
let statusHeight = view.statusBarHeight   // 状态栏隐藏或没有场景时为 0
if let window = view.window {
    divider.height = window.pixel         // 一个渲染像素对应的点数
}
```

用 Auto Layout 时优先约束到 `safeAreaLayoutGuide`。安全区可能已经包含系统栏的避让距离，避免重复扣减。使用 HYUIDesign 且需要同时避让键盘时，可使用 `HYViewport.resolve(in: view).frame`。

## HYBadgeView 未读角标

默认总库和 `HYUIKit/Badge` 使用 `import HYUIKit`。单装 `hyui_pods 'HYUIBadge'` 使用 `import HYUIBadge`，可直接用于普通视图、列表或图标。已有总库或按钮的宿主升级后执行一次 `pod install`。

```swift
let badge = HYBadgeView(.dot)
row.addSubview(badge)

// 在宿主的 layoutSubviews 中按当前内容测量，角标变化后重新布局。
badge.bounds.size = badge.intrinsicContentSize
let rtl = row.effectiveUserInterfaceLayoutDirection == .rightToLeft
let offset = 8 + badge.bounds.width / 2
badge.center = CGPoint(x: rtl ? row.bounds.minX + offset : row.bounds.maxX - offset,
                       y: row.bounds.midY)

badge.badge = .count(12)                    // 数字变化自动滚动
badge.setBadge(.count(128), animated: false) // 复用时直接显示 99+
badge.badge = .none                         // 收起后仍可继续赋值
```

使用 Auto Layout 时只需约束位置，角标根据内容提供固有尺寸。清零后保留视图及约束，退场结束时固有尺寸归零。叠加在图标上时，可将角标的 `centerXAnchor` 对齐图标的 `trailingAnchor`，`centerYAnchor` 对齐图标的 `topAnchor`。完整布局见[角标示例](Example/App/BadgeGallery.swift)。

默认继承所在视图的主题和语言，也可以传入 `context:` 或固定的 `design:`。数量非正时隐藏，超过 99 显示 99+，VoiceOver 仍读出实际数量。角标与下方的按钮共用同一套样式和动画。

## Button 按钮

使用 `import HYUIKit` 或单装 `HYUIButton`。已有的文字按钮调用方式不变。升级 Button、Alert 或 Sheet 后，在宿主工程执行一次 `pod install`，让这三个组件共用新的圆环资源包。

```swift
let share = HYButton("分享", image: UIImage(systemName: "square.and.arrow.up"),
                     position: .trailing, spacing: 6, role: .secondary) {
    // 展示分享面板
}
share.onHighlight = { pressed in print(pressed) }
share.usesCapsuleShape = false

// 发起请求前进入加载状态。成功、失败或取消时都要结束加载。
share.loading = true
share.isEnabled = false
share.loading = false  // 保持禁用，直到宿主再次允许操作
```

- 支持 `.primary`、`.secondary`、`.destructive` 和 `.cancel`。默认最小高度 48 pt，标题使用 16 pt 中等字重，支持换行和动态字号。
- `theme.material` 为 `automatic` 或 `glass` 时默认使用胶囊。iOS 26 及以上的主操作和危险操作使用强调玻璃，次要和取消使用普通玻璃。旧系统或开启「降低透明度」时回退到填色。选择 `solid` 或 `blur` 时使用填色和主题圆角。通过 `usesCapsuleShape` 切换胶囊与 `components.button.cornerRadius`。
- 图片支持 `.leading`、`.trailing`、`.top` 和 `.bottom`，默认间距 8 pt。可调用 `setContentImage(nil)` 移除图片和间距。纯图标使用 `HYButton(image:accessibilityLabel:role:design:action:)`，提供本地化读屏名称。
- `loading` 期间用 24 pt 圆环替换图文，保留原有尺寸和读屏名称。圆环每秒一圈，关闭动画或开启「减弱动态效果」时静止。请求、重试和结果提示由宿主处理。

### 未读红点与数字气泡

文字、图文和纯图标按钮共用 `badge` 属性。`HYButton.Badge` 是 `HYBadgeView.Badge` 的类型别名，已有调用保持不变。按业务状态选择一种赋值，点击后是否清零由宿主决定。

```swift
let inbox = HYButton("消息") { /* 打开消息页 */ }
inbox.badge = .dot         // 只提示有未读
inbox.badge = .count(12)   // 显示未读数量
inbox.badge = .count(128)  // 显示 99+，VoiceOver 仍读出 128
inbox.badge = .none        // 清除角标，默认状态
```

数量小于等于 0 时隐藏。加载期间暂时隐藏，结束后展示最新状态。角标不占布局空间，不拦截触摸，默认位于右上角，从右到左布局时移到左上角。数字使用固定 12 pt 字号，背景和文字沿用主题的 `destructive`、`onPrimary`。若父容器会裁剪内容，请在按钮上方预留至少 6 pt。

可见按钮直接修改 `badge` 即可触发动效。数字气泡首次出现时淡入并放大至 120% 后回弹，清零时原地缩小。数字增减时，旧数字向上淡出，新数字从下方淡入，气泡同步放大至 110% 后回弹。每段动效持续 0.2 秒。连续显示相同文案（如 100 → 128 都显示 99+）、切换红点、加载中、开启「减弱动态效果」或配置关闭动画时不播放数字滚动。

列表复用或首次绑定时可使用 `UIView.performWithoutAnimation { inbox.badge = .count(12) }` 直接显示最终值。升级本地 Pod 后执行一次 `pod install`，引入角标视图源码。

## Input 输入框

使用 `import HYUIKit` 或单装 `HYUIInput`。本次新增清除图标资源，已有宿主升级后执行一次 `pod install`。

| 用法 | 返回类型 | 场景 |
|---|---|---|
| `HYInput.make(placeholder:)`、`design.input(placeholder:)` | `UITextField` | 原生圆角输入框，可自行设置代理和键盘，最小高度由 `components.input.height` 控制 |
| `HYInput.singleLine` | `HYInputView` | 带标题、下划线和清除按钮，失焦时长文本尾部省略 |
| `HYInput.multiline` | `HYInputView` | 支持换行，按内容和占位文案增长，默认最小输入区高度为 24 pt |

```swift
let name = HYInput.singleLine(title: "名称", placeholder: "请输入名称",
                              maximumLength: 12, returnKeyType: .next)
let notes = HYInput.multiline(title: "备注", placeholder: "可以换行",
                              maximumLength: 80, minimumHeight: 72)
let save = HYButton("保存") { /* 由页面负责提交 */ }
name.onSubmit = { [weak notes] _ in notes?.becomeFirstResponder() }
let update = { [weak name, weak notes, weak save] (_: HYInputState) in
    guard let name, let notes else { return }
    let ready = [name.state, notes.state].allSatisfy { !$0.isComposing && $0.isWithinLimit }
    save?.isEnabled = ready && !name.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
}
name.onStateChange = update
notes.onStateChange = update
```

- `onStateChange` 绑定后立即返回当前状态。组词期间，`state.displayedText` 包含候选输入，`text` 和计数保留已确认值。仅确认文本改变时触发 `onTextChange`。单行 Return 在组词、超限时不触发 `onSubmit`。
- `maximumLength` 按 Swift `Character` 计数，组合表情算一个字符。未设置上限时不计数。上限超过 50 且剩余不超过 20 时显示剩余数。任意上限超出后显示红色负数，失焦保留提示，文本完整保留。
- `setText` 保留首尾空格，单行换行转为空格。可用 `allowedCharacters` 过滤单行用户输入，回填不受过滤。相同值回填和 `setPlaceholder` 不重置光标。多语言页面可传入本地化的 `clearButtonLabel`。
- 表单按外层宽度排版，避免给多行组件设置固定高度。页面负责键盘避让，可把 `caretRect` 从输入框坐标转换到滚动容器，保持光标可见。

## TabBar 悬浮玻璃底栏

单装 `HYUITabBar` 或按需使用 `HYUIKit/TabBar`。在 HYGallery 的「导航与转场 → HYTabBar」体验静态图、自定义 Item、JSON 动画、红点和数字角标。参见[接入与页面管理](Docs/TabBar.md)、[示例](Example/App/TabBarGallery.swift)及[测试](Tests/HYUITabBarTests/TabBarTests.swift)。

## Navigation 导航栏

使用 `import HYUIKit` 或单装 `HYUINavigation`。升级后执行一次 `pod install`，安装导航图标资源包。原有的 `configure(title:trailing:scroll:)` 调用可继续使用。

```swift
let nav = HYNavigation(self, design: design)
nav.configure(title: "编辑资料", leading: [
    .init("cancel", icon: .close, label: "关闭") { [weak self] _ in
        guard let self else { return }
        HYNavigation(self).back()
    }
], trailing: [
    .init("save", icon: .done, label: "完成") { [weak self] _ in
        self?.save()
    }
], scroll: .fixed)

// 在 save() 开始和完成时分别调用。实际请求、校验和重试由页面处理。
nav.setLoading(true, for: "save")
nav.setLoading(false, for: "save")
```

- 两侧从外向内排列，标识在同一页内应唯一。省略 `leading` 时保留系统返回或宿主原有的左侧按钮。使用自定义左侧操作时，返回行为由调用方决定。默认使用系统标题，传入 `titleView` 可自定义标题。
- 支持内置的 `.back`、`.close`、`.done`，还可传入 `symbol:`、`image:` 或 `title:`。按钮使用原生 `UIBarButtonItem`，由系统处理玻璃背景、分组和间距。`prominent` 使用系统强调样式和主题色。
- 在支持侧栏的 Duo 上，图标优先纵向排列，文字按系统规则选择位置。切换外屏、内屏和方向时无需重新创建导航栏。
- 同一按钮默认在 0.5 秒内只响应一次。允许连点时设 `allowsRapidTaps = true`。使用 `Item("more", symbol: "ellipsis", label: "更多", menu: menu)` 可直接打开系统菜单。
- 通过 `nav.item("save")?.isEnabled` 设置可用状态。加载中临时显示系统指示器并锁定点击，结束后恢复原生按钮和最近设置的可用状态。更新同侧同标识按钮会保留加载和禁用状态。
- `back()` 返回上一级，模态根页面会关闭自身。普通根页面保持不动。`push(_:source:)` 和 `showDetail(_:)` 继续支持来源转场及分栏展示。

## Keyboard 键盘联动

使用 `import HYUIKit` 或单装 `HYUIKeyboard`。在页面的 `viewDidLoad` 中安装一次，组件负责将表单和操作区加入页面并按可用区域设置 Frame。

```swift
let scroll = UIScrollView()
let proceed = HYButton("继续") { /* 由页面处理 */ }
HYKeyboard.attach(to: self, scrollView: scroll, bottomView: proceed,
                  spacing: 24, horizontalInset: 24, maximumWidth: 382,
                  interactive: true, dismissOnTap: true)
// 在布局回调中设置表单内容的 frame 和 scroll.contentSize。
```

- `bottomView` 可传入实现 sizeThatFits、提供固有高度或内部约束可测量的按钮、工具栏。单装时可直接用 UIButton。默认底部间距 24 pt，横向铺满可用宽度。
- `interactive` 默认开启。手指从表单或操作区向下滑过键盘上沿时，系统控制跟手、收起和回弹。设为 `false` 仍会避让键盘。
- `dismissOnTap` 默认关闭。开启后可点空白处结束编辑，输入框和按钮仍可正常点击。

## Alert 居中弹窗

使用 `import HYUIKit` 或单装后使用 `import HYUIAlert`。从当前可见的控制器展示，操作下标从 0 开始，顺序与传入的数组一致。普通弹窗可以继续省略 `options`。

```swift
let choice = HYAlertCheckbox("我已阅读并同意以上说明")
let handle = HYAlert.show(
    from: self, title: "确认阅读", message: "请先勾选下方选项，再点击确认。",
    content: choice, layout: .vertical,
    options: .init(titleAlignment: .natural, messageAlignment: .natural),
    actions: [HYAction("确认", role: .primary), HYAction("取消", role: .cancel)]
)
choice.bind(to: handle, actionAt: 0)
```

- [HYAlertCheckbox](Sources/HYUIAlert/AlertCheckbox.swift) 支持整行点击和多行文案。绑定时立即同步按钮状态。可选项省略绑定即可，在提交时读取 `choice.isSelected`。CocoaPods 宿主首次升级需重新执行 `pod install`，以引入新增的控件和 `HYUIAlertResources.bundle`。
- `theme.material` 设为 `automatic` 或 `glass` 时，使用 iOS 26 SDK 及以上构建的弹窗在支持的系统上采用交互式液态玻璃，旧系统回退到系统模糊。`blur` 强制模糊，`solid` 或系统开启降低透明度时使用实色。整张卡片共用一层材质，按钮使用无描边胶囊。
- `HYAlertOptions` 可指定顶部图片、正文对齐和富文本。`attributedMessage` 优先于普通正文。自定义内容须有可计算的高度，且尚未挂到其他视图上。宿主忙碌、内容已挂载或没有操作项时返回 `nil`。
- `.dismiss` 在关闭后执行回调，`.keepOpen` 执行操作并保留弹窗，`.submit` 异步返回 `nil` 表示成功，返回错误文案时允许原地重试。提交期间禁用操作，失败后按每个按钮的启用状态恢复。
- 提交时，按钮标题切换为同色的居中圆环，每秒旋转一圈。普通弹窗使用 24 pt 圆环，直接传入 `HYAlertCheckbox` 作为 `content` 时使用 18 pt 圆环和 0.45 秒淡入淡出。关闭动画或开启「减弱动态效果」时显示静态圆环。
- 默认点击遮罩不会退出。开启 `dismissOnBackdrop` 后点击遮罩只通知 `onClose(.backdrop)`，提交期间忽略遮罩和取消操作。调用 `handle?.close()` 可主动关闭并取消提交任务。回调中引用页面或句柄时使用弱引用。
- 默认宽度上限从 320 pt 调整到 300 pt，圆角从 24 pt 调整到 34 pt。需要保留原尺寸的宿主可在 `components.alert` 中覆盖 `maxWidth` 和 `cornerRadius`。长正文优先在按钮上方滚动，空间紧张时整卡滚动。

## Sheet 底部面板

使用 `import HYUIKit` 或单装 `HYUISheet`。加载圆环与 Button、Alert 共用，随 Pod 自动安装。

| 场景 | 入口 | 展示方式 |
|---|---|---|
| 整块自定义内容 | `HYSheet.custom` | 始终贴底，由调用方排版，包括标题、按钮和内边距 |
| 展示操作列表 | `HYSheet.actions` | 始终贴底，第一项取消操作独立置底 |
| 选择时间、输入并确认 | `HYSheet.picker` | 贴底，顶栏有关闭和确认按钮，内容由调用方提供 |
| 展示视图或完整页面 | `HYSheet.show` | 系统半屏和全屏两档。宽窗口中有有效来源时使用锚定弹出框 |

自定义内容通过 sizeThatFits、固有尺寸或已有内部约束提供高度。内容变化后调用 `sheet?.invalidateContentLayout()` 重新测量。超高时整卡滚动。传入的视图应尚未挂载，关闭后可以复用。

```swift
let content = UIButton(type: .system)
content.setTitle("关闭设备详情", for: .normal)
let sheet = HYSheet.custom(from: self, content: content, style: .standard)
content.addAction(UIAction { [weak sheet] _ in sheet?.close() }, for: .touchUpInside)
```

默认可点击遮罩关闭，也可按 Escape 或使用读屏退出手势。自定义面板设置 `dismissOnBackdrop: false` 后会禁用这三种关闭方式，需要在内容里提供关闭入口。

```swift
let handle = HYSheet.actions(
    from: self, title: "管理草稿", message: "选择一项操作",
    actions: [
        HYAction("继续编辑", role: .primary),
        HYAction("删除", role: .destructive),
        HYAction("取消", role: .cancel)
    ],
    onClose: { reason in
        if case .action(let index) = reason { print("操作下标", index) }
    }
)
handle?.setActionEnabled(false, at: 1)
```

- 操作下标始终对应传入的数组。提交期间锁定交互，失败时显示错误并恢复原有可用状态。列表滚动时保留取消项，空间过小时整卡可滚动。
- 有可用取消项时，Escape 和读屏退出手势触发取消。点遮罩仅通知 `.backdrop`，可传 `dismissOnBackdrop: false` 关闭此行为。主动关闭用 `handle?.close()`。

```swift
let time = UIDatePicker()
time.datePickerMode = .time
time.preferredDatePickerStyle = .wheels
HYSheet.picker(from: self, title: "提醒时间", content: time,
               cancelTitle: "关闭", confirmTitle: "保存", submit: {
    // 在这里校验或异步保存 time.date。返回错误文案可保留选择并重试。
    return nil
}, onClose: { reason in
    if case .action(0) = reason { print(time.date) }
})
```

- 选择面板确认下标为 0，关闭下标为 1。内容需要有可计算的高度且尚未加入其他父视图。关闭后面板会移除内容，再通知调用方。
- `components.sheet.maxWidth` 只限制宽窗口锚定弹出框，默认为 420 pt。操作行的 `actions.height` 和 `actions.spacing` 默认为 54 和 8 pt。
- `HYSheet.show` 的系统面板默认由 UIKit 根据当前设备和窗口决定圆角，宽屏弹出框收窄为面板时也遵循此设置。`components.sheet.cornerRadius` 默认为 `-1`，可按页面覆盖为 0 至 64 pt。已有项目若显式写了 `32`，删除该项或改为 `-1` 即可恢复自动圆角。
- 贴底卡片左右各留 10 pt，距窗口底部 8 pt，底部安全区留在卡片内部。键盘和折痕占用空间时以剩余区域为准。普通自定义面板使用可用宽度，`.selection`、`picker` 和操作列表在 iPad 上额外居中限宽 653 pt。
- 普通面板顶角 `panelCornerRadius` 默认 38 pt，底角根据所在屏幕的逻辑尺寸估算，最小 22 pt。iPad 选择类面板在 iOS 26 及以上优先跟随窗口底角。折叠屏的已知尺寸规则见 [SheetGeometry](Sources/HYUIOverlay/SheetGeometry.swift)。
- 贴底面板跟随 `theme.material`。默认在支持的 iOS 26 及以上系统使用玻璃。主操作使用品牌色强调玻璃，其他操作和选择器顶栏使用原生玻璃按钮。旧系统或指定模糊时使用填色胶囊，降低透明度时面板回退到实色。系统面板由 UIKit 管理。

## Toast 提示

在主线程传入提示所属的页面、分栏或窗口。原有纯文字调用继续按内容收缩，单条图文默认使用宽卡片。多条消息放得下时并排，空间不足或辅助功能大字号时纵排。只显示可容纳的队首消息，其他消息等待。

```swift
HYToast.success("已保存", in: view)
HYToast.error("同步失败，请稍后重试", in: view, duration: 5)
HYToast.warning("还有更改未保存", in: view)

// 在同一个容器连续调用，两条短消息可并排
HYToast.show("已复制", in: view, icon: .success)
HYToast.show("同步完成", in: view)

// 贴近输入区上沿。inputGuide 由宿主提供，属于 view 或其子视图
HYToast.show("发送失败", in: view, icon: .error, bottomSpacing: 12, bottomGuide: inputGuide)

// 常驻提示，点击按钮后关闭。若需立即展示另一条提示，可使用替换策略
HYToast.show("已移至回收站", in: view, duration: 0, icon: .success,
             policy: .replace, action: .init("撤销") { [weak self] in
    self?.undoDeletion()
})

// 在页面结束操作时按需清空此容器
HYToast.hide(in: view)
```

| 参数 | 行为 |
|---|---|
| `duration` | 省略时读取快照，默认 3 秒。0.5 至 30 秒按实参停留。本版新增 0 表示常驻，原先传 0 想使用默认时长的调用应改为省略或传 nil。配置文件仍只接受 0.5 至 30 秒 |
| `position` | 默认 `.bottom`，也支持 `.top` 和 `.center`。不同位置或不同底部参考线按批次排队 |
| `bottomSpacing` | 默认 20 pt，已避让安全区与键盘。同一批提示采用最大间距 |
| `width` | `.automatic` 自动选择，`.compact` 按内容收缩，`.full` 独占一行。卡片最大宽度 400 pt |
| `policy` | 默认 `.enqueue`，同容器内相同文案去重。`.replace` 清除已显示和排队消息后立即显示新内容 |
| `icon` | 内置 `.success`、`.error`、`.warning`，可传 `.image(image)`、`.lottie("文件名", bundle: .main)` 或 `.custom { MyIconView() }`。内置动画缺失时使用系统符号 |
| `action` | 点击一次即关闭，超时和主动隐藏不触发回调。长按钮或辅助功能大字号时按钮移至下方 |

选装 Lottie 后，成功提示使用勾选动画，错误和警告使用相同的提示动画。常驻提示会占用队列名额，建议提供操作按钮或在任务结束时主动清空。

| 默认样式 | 规格 |
|---|---|
| 背景 | 深色毛玻璃，浅色模式叠加 `#D9212121`，深色模式叠加 `#33FFFFFF`，色值按 `#AARRGGBB` 解析 |
| 文字 | 白色系统常规字重，正文固定 14 pt，操作按钮固定 15 pt。正文按词换行 |
| 图标 | 24 × 24 pt，与正文间距 8 pt。静态图片等比填充，圆角 2 pt |
| 卡片 | 内边距 12 pt，最小高度 48 pt，圆角为 20 pt 标准圆弧 |

通过 `components.toast` 调整时长、同时显示数量和圆角，通过 `semantic.toastTint`、`semantic.toastText` 选择叠加色和文字色。降低透明度时采用实色背景，减弱动态效果时显示动画终帧。

默认使用系统符号。保留内置动画或使用 `.lottie` 时，安装 `HYUIToast/Lottie`，例如 `hyui_pods 'HYUIKit', 'HYUIToast/Lottie'`。该选项引入 Lottie 与动画资源包。也可以通过 `.custom` 提供自己的视图。

## 模块边界

| 模块 | 职责 |
|---|---|
| HYUIKit | 默认导出八个 UI 子库、Design 和 UIKitExtensions |
| TransitionKit | 可选的视图、节点、分轴和交互式转场 |
| HYUIImageEditor | 可独立安装的静态图片编辑器，支持原图和草稿重新编辑 |
| HYUIMediaPicker | 相册选择器，按点选顺序返回原始资源或带编辑图的结果 |
| HYUIStorage | 可选的沙盒存储组件，提供媒体分类、自定义路径、文件读写、空间统计及清理 |
| UIKitExtensions | 字符串处理、图标渲染与透明度归一化、视图和矩形几何属性、安全区、窗口信息与系统栏高度 |
| HYUITabBar | 悬浮玻璃底栏及页面管理，依赖 Design、Badge、Navigation 和固定版本 Lottie 4.6.1 |
| HYUIToast | 图文提示、操作和容器队列，Lottie 按需选装 |
| HYUIInput、HYUIKeyboard | 输入框、键盘联动，各自只依赖 Design |
| HYUIBadge、HYUIButton | 共享 HYUIBadgeRendering，按钮单独引入 Design 的加载样式 |
| HYUIAlert、HYUISheet | 公用 HYUIOverlay 的卡片、原生操作按钮和提交状态。单装弹窗不引入按钮子库 |
| HYUINavigation、HYUISheet | 公用 HYUIPresentation 的视图与导航按钮来源，互不依赖 |
| HYUIDesign | 强类型配置、默认资源、字体、颜色、原生按钮样式和动画参数 |
| HYUICore | Foundation 层的增量合并和单次提交状态 |

公共模块禁止引用宿主、示例、业务 SDK 和具体项目名称。新增 UI 子库须声明对 Design 的依赖，更新对应的 podspec、总库规格、聚合入口和独立安装检查。品牌字体文件、注册、本地化文案和业务回调归宿主管理。

## 宿主可选的 HYUIConfig.json

默认文件只由 [HYUIDesign](HYUIDesign.podspec) 交付。CocoaPods 将它打包到 `HYUIDesignResources.bundle`。宿主无需复制默认文件。若只想改变显示时长和品牌浅色值，新建下方文件并加入 App Target 的 Copy Bundle Resources，确保输出到主 Bundle 资源根目录。

```json
{
  "colors": { "Brand_1": { "light": "#126751" } },
  "components": { "toast": { "duration": 2 } }
}
```

`HYDesign.current` 首次使用时读取并缓存项目快照。对象逐字段合并，颜色的深色值、提示数量和未指定字段继续继承。固定字段拼写错误、空值、非法引用、越界或不支持的版本会被拒绝。自动加载失败会记录错误并回退到库默认值。需要明确报错时使用下方抛错接口。

```swift
let defaults = try HYDesign.defaults()                  // 只读库默认配置
let project = try HYDesign.load()                       // 自动查找宿主配置
let scene = try HYDesign.load(from: configURL)           // 指定文件或目录
let page = try scene.applying(overrides: pageJSONData)   // 继承当前窗口的项目配置
HYToast.show("完成", in: view, design: page, duration: 5)
```

配置优先级从高到低为单次参数、页面或窗口快照、项目增量文件、库默认值。自定义快照通过 `design:` 参数传入组件。宿主负责将主题模式应用到对应窗口或页面。不传配置时按视图层级继承，最终使用应用共享配置。示例为了在同一 App 对比两套示例主题，显式从 Design 子目录读取两份同名文件。

### 早期五文件配置的迁移对照

本节仅适用于使用过旧版 subspec 或五文件配置的宿主。`HYUIKit/Core` 现在只导出独立的 `HYUICore`，原 `HYUIKit/UI` 请按所需组件改用独立 Pod 或总库。原 `HYCore`、`HYUI` 导入可按用途改为 `HYUICore`、`HYUIDesign` 或总库 `HYUIKit`。旧五文件加载格式已由单文件替代。

| 旧字段 | 新文件中的位置 |
|---|---|
| Theme.schemaVersion、Theme.defaultMode、Theme.material | schemaVersion、theme.mode、theme.material |
| Colors.colors、Colors.semantic | colors、semantic |
| Fonts、Metrics | font、metrics |
| Components.toast.limit | components.toast.maxCount |
| Components.alert.actions.layout | components.alert.buttonLayout |
| Components 其他字段 | components 下的同名字段 |

## 用 Codex 适配组件

仓库内置 [HYUIKit 组件适配 Skill](.agents/skills/hyuikit-adapt-component/SKILL.md)。拉取代码后，在 Codex 中打开 HYUIKit 项目，输入 `$hyuikit-adapt-component` 即可调用，无需单独安装。需要对照其他项目时，请说明参考源码的位置。

> 使用 $hyuikit-adapt-component，参考 UU 的底部操作面板，分析 HYSheet 的样式和交互差异。保留 iPad 锚点和取消逻辑，先给方案，暂时不改代码。

## 验证

在 HYUIKit 目录运行以下独立检查。均不链接完整 App，不启动模拟器。

- `./Scripts/check.sh` 检查工程格式、配置合并、字段错误、主题隔离、折叠布局和提交状态。
- `./Scripts/check-pods.sh` 使用本地 CocoaPods 检查单装、组合、总库依赖和资源归属，并复核示例锁文件。
- `./Scripts/typecheck.sh` 按示例锁文件安装依赖，检查默认组件、图片编辑器、图片选择器和存储模块在 iOS 和 Mac Catalyst 上的模块及示例，以及相应的 iOS 测试源码。选装的列表组件及其测试通过 HYGallery 工作区验证。

在 HYGallery 工作区选择 iOS 模拟器并按 `⌘U`，即可运行 `HYUIKitTests` 中的[设计测试](Tests/HYDesignTests/DesignTests.swift)、[Badge 测试](Tests/HYUIBadgeTests/BadgeTests.swift)、[Button 测试](Tests/HYUIButtonTests/ButtonTests.swift)、[Input 测试](Tests/HYUIInputTests/InputTests.swift)、[Navigation 测试](Tests/HYUINavigationTests/NavigationTests.swift)、[Keyboard 测试](Tests/HYUIKeyboardTests/KeyboardTests.swift)、[Alert 测试](Tests/HYUIAlertTests/AlertTests.swift)、[Sheet 测试](Tests/HYUISheetTests/SheetTests.swift)、[列表测试](Tests/HYUIListViewTests) 和 [Toast 测试](Tests/HYUIToastTests/ToastTests.swift)。最终仍需在运行环境确认资源查找、转场、辅助功能、横竖屏和多窗口效果。
