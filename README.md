# HYUIKit 0.2.0 · 总库、独立组件及统一设计配置

iPhone、iPad 和 Mac Catalyst 共用一份 UIKit 源码。部署基线为 iOS / Catalyst 15。CocoaPods 和 Swift Package 共用默认组件与示例源码。ListView 目前通过 CocoaPods 选装。本地开发时将 HYUIKit 与宿主项目放在同级目录。

HYUIKit 采用 [Proprietary 专有许可](LICENSE)，仅限公司内部使用。

当前版本用于本地开发。模块依赖与配置流程见[架构说明](Docs/Architecture.md)，工程检查、界面验收及发布前核对事项见[开发指南](Docs/Development.md)。

## 先看效果

- **CocoaPods**　进入 `Example/CocoaPods`，首次接入执行 `pod install`，打开 [HYGalleryPods.xcworkspace](Example/CocoaPods/HYGalleryPods.xcworkspace)，选择 HYGalleryPods。
- **Swift Package**　直接打开 [HYGallery.xcodeproj](Example/HYGallery.xcodeproj)，选择 HYGallery。
- 选择 iPhone、iPad 或 My Mac（Mac Catalyst）。需要签名时使用自己的开发团队。

HYGallery 可独立运行。首页按反馈组件、基础组件、导航与转场、设计系统、综合示例分组。在顶部切换「库默认」「琥珀」「森林」和明暗模式，当前窗口内的页面共享选择。

在 CocoaPods 示例中，进入「列表组件 → HYListView」打开阅读清单，或选「分组列表」直接体验组头吸顶、折叠和筛选。点右上角「样式」可切换标准、紧凑、卡片和分组布局，并在分组模式下开关「组头吸顶」。阅读清单和样式控制器都使用 [HYListView](Docs/ListView.md)。

进入「反馈组件 → HYAlert」可体验 [13 个弹窗示例](Example/App/AlertGallery.swift)。在页面顶部切换材质、双按钮排列和遮罩行为，再测试长文、勾选、输入、提交和关闭。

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
// viewDidLoad 中只安装一次。将滚动视图的四边约束到 area，交互内容仍放在滚动视图内。
let area = HYContentArea(in: view)

// 在 viewDidLayoutSubviews 中更新包含两块内容的 UIStackView，不重建输入框。
let viewport = HYViewport.resolve(in: view)
viewport.arrange(sections)
```

在 [示例页](Example/App/Gallery.swift) 中切换配置、开启本页圆角覆盖，再依次展开、旋转、半折叠和收起。检查输入文案与开关状态是否保留。分别在弹窗提交、提示并排、编辑面板弹出键盘时重复变化，确认没有遮挡或重复回调。几何测试使用自定义尺寸，实际屏幕效果仍需设备或模拟器验收。

## 本地接入

### CocoaPods

当宿主与 HYUIKit 同级时，在宿主 Podfile 顶部加载本地脚本，在需要的 target 内选择一种组合。实际示例见 [Podfile](Example/CocoaPods/Podfile)。

```ruby
require_relative '../HYUIKit/Scripts/local_pods'

# 以下调用放在现有 target 内，按需选择一行
hyui_pods 'HYUIKit'
# hyui_pods 'HYUIKit/ListView'         # 仅列表
# hyui_pods 'HYUIKit', 'HYUIKit/ListView'  # 默认组件和列表
# hyui_pods 'HYUIToast'
# hyui_pods 'HYUIButton', 'HYUIAlert'
```

[本地脚本](Scripts/local_pods.rb) 读取各 podspec，将所需的传递依赖指向同一工作副本。每个 target 用一次调用列出所需模块。宿主 target 的最低部署版本应为 iOS 15 或更高。使用 `use_frameworks!` 时各 Pod 生成静态 framework。

执行 `pod install` 后打开宿主工作区。原先使用模板中 `pod 'HYUIKit', :path => '../'` 的工程，请改用上述脚本，并按 Podfile 所在目录调整相对路径。仅声明总库的本地路径无法指定全部独立 Pod 的本地来源。远端依赖规格和版本标签尚未发布。

### Swift Package

添加本地 [Package.swift](Package.swift)，选择 `HYUIKit` 产品或分别选择需要的子库。不要在同一 target 中重复接入两种包管理方式。

### Swift 调用

```swift
import HYUIKit

// 在可见页面的主线程调用
HYToast.show("已保存", in: view)
HYToast.show("处理完成", in: view, duration: 5)
let save = HYButton("保存") { /* 由宿主处理 */ }
let input = HYInput.make(placeholder: "姓名")
```

只装提示子库时使用 `import HYUIToast`，调用方式保持一致。Swift Package 通过 [Exports.swift](Sources/HYUIKit/Exports.swift) 导出默认组件，CocoaPods 通过 [Subspecs](Sources/HYUIKit/Subspecs) 分别导出所选模块。ListView 目前仅支持 CocoaPods。这里使用 Swift 的 `@_exported import`，升级编译器时需回归导入行为。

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

成功提示使用勾选动画，错误和警告默认使用相同的提示动画。常驻提示会占用队列名额，建议提供操作按钮或在任务结束时主动清空。

| 默认样式 | 规格 |
|---|---|
| 背景 | 深色毛玻璃，浅色模式叠加 `#D9212121`，深色模式叠加 `#33FFFFFF`，色值按 `#AARRGGBB` 解析 |
| 文字 | 白色系统常规字重，正文固定 14 pt，操作按钮固定 15 pt。正文按词换行 |
| 图标 | 24 × 24 pt，与正文间距 8 pt。静态图片等比填充，圆角 2 pt |
| 卡片 | 内边距 12 pt，最小高度 48 pt，圆角为 20 pt 标准圆弧 |

通过 `components.toast` 调整时长、同时显示数量和圆角，通过 `semantic.toastTint`、`semantic.toastText` 选择叠加色和文字色。降低透明度时采用实色背景，减弱动态效果时显示动画终帧。

Toast 的唯一外部依赖是 Lottie。CocoaPods 使用 `lottie-ios ~> 4.6.1`，Swift Package 使用 `lottie-spm 4.6.1`（需 Swift 6 工具链）。从旧版升级时请在接入总库或 Toast 的宿主重新执行 `pod install`，确保包含新增源码及 `HYUIToastResources.bundle`。

## 模块边界

| 模块 | 职责 |
|---|---|
| HYUIKit | 聚合并导出六个 UI 子库与 Design |
| HYUIToast | 图文提示、操作和容器队列，依赖 Design 和 Lottie |
| HYUIButton、HYUIInput | 按钮、输入框，各自只依赖 Design |
| HYUIAlert、HYUISheet | 公用 HYUIOverlay 的卡片、原生操作按钮和提交状态。单装弹窗不引入按钮子库 |
| HYUINavigation、HYUISheet | 公用 HYUIPresentation 的视图与导航按钮来源，互不依赖 |
| HYUIDesign | 强类型配置、默认资源、字体、颜色、原生按钮样式和动画参数 |
| HYUICore | Foundation 层的增量合并和单次提交状态 |

公共模块禁止引用宿主、示例、业务 SDK 和具体项目名称。新增 UI 子库须声明对 Design 的依赖，更新 Package.swift、聚合入口和独立安装检查。品牌字体文件、注册、本地化文案和业务回调归宿主管理。

## 宿主可选的 HYUIConfig.json

默认文件只由 [HYUIDesign](HYUIDesign.podspec) 交付。Pods 使用 `HYUIDesignResources.bundle`，SwiftPM 使用模块资源。宿主无需复制默认文件。若只想改变显示时长和品牌浅色值，新建下方文件并加入 App Target 的 Copy Bundle Resources，确保输出到主 Bundle 资源根目录。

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

配置优先级从高到低为单次参数、页面或窗口快照、项目增量文件、库默认值。自定义快照通过 `design:` 参数传入组件。宿主负责将主题模式应用到对应窗口或页面。没有跨窗口的可变全局主题。示例为了在同一 App 对比两套示例主题，显式从 Design 子目录读取两份同名文件。

### 早期五文件配置的迁移对照

本节仅适用于使用过旧版 subspec 或五文件配置的宿主。`HYUIKit/Core` 现在只导出独立的 `HYUICore`，原 `HYUIKit/UI` 请按所需组件改用独立 Pod 或总库。Swift Package 原 `HYCore`、`HYUI` 导入可按用途改为 `HYUICore`、`HYUIDesign` 或总库 `HYUIKit`。旧五文件加载格式已由单文件替代。

| 旧字段 | 新文件中的位置 |
|---|---|
| Theme.schemaVersion、Theme.defaultMode、Theme.material | schemaVersion、theme.mode、theme.material |
| Colors.colors、Colors.semantic | colors、semantic |
| Fonts、Metrics | font、metrics |
| Components.toast.limit | components.toast.maxCount |
| Components.alert.actions.layout | components.alert.buttonLayout |
| Components 其他字段 | components 下的同名字段 |

## 验证

在 HYUIKit 目录运行以下独立检查。均不链接完整 App，不启动模拟器。

- `./Scripts/check.sh` 检查工程格式、配置合并、字段错误、主题隔离、折叠布局和提交状态。
- `./Scripts/check-pods.sh` 使用本地 CocoaPods 检查单装、组合、总库依赖和资源归属，并复核示例锁文件。
- `./Scripts/typecheck.sh` 使用本机 SDK 对 iOS 和 Mac Catalyst 的模块、示例及测试源码做 Swift 类型检查。
- [设计测试](Tests/HYDesignTests/DesignTests.swift)、[Alert 测试](Tests/HYUIAlertTests/AlertTests.swift) 和 [Toast 测试](Tests/HYUIToastTests/ToastTests.swift) 另行执行。最终仍需在运行环境确认资源查找、转场、辅助功能、横竖屏和多窗口效果。
