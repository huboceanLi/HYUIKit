---
name: hyuikit-adapt-component
description: 在 HYUIKit 新增、迁移、优化或评审 Swift/UIKit 公共组件。适用于从零封装、对照参考项目、接入 HYDesignContext、国际化与多端布局，以及补齐 CocoaPods、HYGallery 和测试。只要方案或评审时保持只读。
---

# HYUIKit 组件开发与适配

> 使用 $hyuikit-adapt-component，新增 HYLoading，支持局部和整页加载，在 HYGallery 演示两个任务分别结束。

> 使用 $hyuikit-adapt-component，参考 UU 的底部操作面板优化 HYSheet。保留 iPad 锚点和取消逻辑，先列差异，暂时不改代码。

## 1. 先确认任务范围

- **只分析或评审**　给出已有能力、差异、建议和可验证的场景。保持只读，不改文件、不安装依赖。
- **新增组件**　从调用方最简单的一次使用开始。先查 [架构说明](../../../Docs/Architecture.md) 和相邻组件，判断能否复用现有能力。没有指定参考项目时，可直接依据需求和库内约定设计。
- **参考适配**　从实际页面追到调用入口、实现、主题和资源。确认页面是否覆盖默认值，说明复用哪些效果、保留哪些行为。缺少证据时区分观察和推测。原样复用资源时用 `cmp` 核对文件。
- **局部修复**　覆盖受影响的行为和调用方。修改共享实现时检查其他使用者，例如改 `HYUIOverlay` 时同时检查 Alert 和 Sheet。

实施前查看工作区和仓库 `AGENTS.md`，保留已有修改。下文代码路径相对仓库根目录，模块和示例位置以当前源码、podspec 和工程成员为准。

## 2. 统一组件规范

### 公共接口和状态

- 调用方提供数据、业务文案、权限判断、请求和跳转。组件负责展示、交互、状态切换和回调。示例使用本地模拟数据。公共源码不引用业务工程、示例资源或本机路径。
- 保留既有调用方式和交互，只公开宿主需要的类型与成员。用 Swift 文档注释说明默认值、回调时机、失败和取消行为。确需改变调用方式时给出迁移示例。
- 在主线程更新 UIKit。涉及异步或动画时明确开始、完成、失败、重试和关闭后的状态。防止重复触发、旧回调覆盖新状态和对象泄漏。并发任务按实例或句柄区分，关闭一项不影响另一项。

### 默认继承 Context，原地刷新

适用于依赖 `HYUIDesign` 的 UI 组件。参考 [环境继承](../../../Sources/HYUIDesign/DesignEnvironment.swift) 和 [HYButton](../../../Sources/HYUIButton/Button.swift)。

| 调用方式 | 组件行为 |
|---|---|
| 省略配置 | 使用 `view.hyDesignSource()` 跟随最近的视图、窗口和 `HYDesignContext.shared`。普通调用不用传 Context |
| 显式 `context:` | 订阅指定来源，跨容器移动仍使用它。同时传入 `design:` 时以 Context 为准 |
| 仅传 `design:` | 保持固定设计快照，避免被全局更新覆盖 |

- 用 `bind(_:key:_:)` 接收首次快照及后续差异，用回调传入的对象更新 UI。同一对象的不同绑定使用独立键。使用 `observe` 时持有并及时取消订阅。
- 对组件根视图调用 `snapshot.apply(to:)` 同步明暗和方向。按 `HYDesignChanges` 刷新受影响的颜色、字体、文字、布局和动效。保留输入与组词、焦点、选中项、滚动位置、提交状态和动画进度。
- 使用 `tracksHierarchy: false` 的自定义视图在 `didMoveToSuperview` 和 `didMoveToWindow` 中调用 `hyRefreshDesignContext()`。弹层继承来源容器，跨控制器展示参考 `hyInheritPresentationContext`。不要全局搜索窗口。
- 偏好由宿主通过 `HYDesignPreferences` 管理。组件不自行写入全局偏好，不把页面覆盖和临时交互状态持久化。
- `HYUIListView`、`TransitionKit` 等独立底层模块保持原依赖边界。由宿主订阅 Context 并传入展示参数。列表按需调用 `invalidatePresentation()` 重算行高和内容，保留已有数据和顺序。

例如，页面里的普通加载提示可直接复用 `label` 绑定。页面有局部配置时，标签会随页面一起切换主题、字号和语言。

```swift
let source = view.hyDesignSource()
let label = source.label("hy.status.loading", HYFont.f15.regular, color: .textSecondary)
```

### 主题、字号和国际化

- 通过 `snapshot.design.color(_:)` 取语义色，检查主题与系统深浅色实时切换。共用样式优先复用设计配置。新增配置键时同步更新 `HYUIConfig.json`、模型、校验、应急值、文档和测试。
- 使用 `design.font(HYFont.f17.regular, style: .body)` 等规格支持应用内字号和系统动态字体。测量与渲染使用同一字体。字号改变时重新计算高度和换行。仅在有明确尺寸约束时使用固定字号。
- 通用文案放在 `Sources/HYUIDesign/Resources/Localizable.xcstrings`，示例文案放在 `Example/App/Localizable.xcstrings`。新增词条补齐简体中文、英语、阿拉伯语，保持占位符类型一致。业务文案由宿主提供。
- 保留原始键，用 `snapshot.text(_:fallback:)` 查词，参数和复数用 `snapshot.formatted(_:defaultValue:)`。语言切换时一起刷新占位符、动态按钮、错误提示和无障碍文案。保留用户输入和业务数据原值。
- 使用 `leading/trailing`、方向性边距和自然文本对齐。按实际布局方向检查图标、手势和手写坐标。方向可独立于语言设置，具有固定物理含义的图形按语义决定是否镜像。

### 多端布局、材质和辅助功能

- 覆盖 iPhone、iPad、Mac Catalyst 和 Duo。以当前容器、安全区及键盘遮挡为准，按需使用 `HYContentArea`、`HYViewport`。检查横竖屏、分屏、窄窗口、多窗口和 Duo 内外屏切换。避免依赖固定屏幕宽高。
- 导航优先使用系统原生按钮，检查 Duo 侧栏中的图标、点击区域和长标题。系统 Sheet 默认跟随设备圆角。iPad 和 Catalyst 检查弹出锚点、窗口缩放、键鼠及焦点。
- 仅在适合的控件和浮层使用液态玻璃。优先使用系统材质，按 SDK 和系统可用性保护新 API，保留旧系统模糊或实色回退。降低透明度时保证实色和对比度，减弱动态效果时保留清晰的最终状态。
- 检查 VoiceOver 名称、状态、可用操作及触控区域。纯手势操作提供适用的读屏或键盘替代方式。

## 3. 接入 CocoaPods 和 HYGallery

1. **组件归属**　源码放入 `Sources/<模块>/`。新增独立组件时提供独立 podspec，在 `HYUIKit.podspec` 注册子规格，并在 `Sources/HYUIKit/Subspecs/` 添加导出入口。区分默认和选装组件，仅默认组件同步 `Sources/HYUIKit/Exports.swift`。保留 iOS 15 和 Catalyst 支持。
2. **资源与依赖**　模块专用资源放到对应 `Resources/`，由所属 Pod 声明命名资源包，组件提供资源缺失时的回退。依赖只声明在直接使用的模块中。检查 `Scripts/local_pods.rb`、模块检查脚本和 `Example/Podfile` 是否需要调整，覆盖独立安装、组合安装及总库导出。
3. **演示与文档**　新 UI 组件在 `Example/App/` 提供独立可操作页面，在 `Example/App/Catalog.swift` 注册入口并加入 `HYGallery` target。已有组件在原示例页补充场景。选装模块用 `canImport` 保护。更新 README 或对应 Docs，给出最小调用、参数边界和验收路径。
4. **自动化用例**　在 `Tests/<模块>Tests/` 补 XCTest，加入 `HYUIKitTests` target。覆盖关键状态、回调次数、错误恢复、配置继承和切换时的状态保留。用独立 Context 隔离测试，避免改变用户已保存的偏好。
5. **依赖同步**　新增、移动、删除库源码或打包资源，或修改 Pod 配置后，在仓库根执行 `pod install --project-directory=Example`。核对锁文件、资源和工程成员。不要手改 `Example/Pods/`。仅改现有 Swift 内容或文档通常无需安装。

## 4. 验收与交付

按改动范围选择验收场景。以下是验收方法，运行权限遵循仓库约定。

| 操作 | 应看到的结果 |
|---|---|
| 全局切换主题和明暗，再给一个窗口或页面单独覆盖并重置 | 未覆盖字段实时跟随，其他窗口不串色，重置恢复继承 |
| 交互中切换字号、英语、阿拉伯语和独立 RTL 方向 | 文案、布局、读屏提示随之更新，原有交互状态保留 |
| 窄窗口、长文、大字号、键盘弹出、Duo 侧栏 | 关键内容可读，操作可达，没有重叠或重复避让 |
| 切换材质、降低透明度、减弱动态效果 | 内容清晰，操作结果和回调一致 |
| 连点、失败重试、关闭后异步返回、两个实例并行 | 回调次数符合约定，旧结果不会干扰新实例 |

- 默认做代码审查、资源及工程成员核对、`git status --short` 和 `git diff --check`。检查新增未跟踪文件是否遗漏。未经用户明确要求，不构建项目、不运行会触发编译的测试或示例。
- 依据 [开发指南](../../../Docs/Development.md) 选择检查。`Scripts/check-pods.sh` 会执行多次 Pod 安装。`Scripts/typecheck.sh` 会安装依赖并生成临时模块接口，默认检查不覆盖所有选装模块。`Scripts/check.sh` 会编译并运行临时程序。按任务范围与运行权限选择，勿把整套脚本当作只读检查。
- 用户明确要求运行时，使用 `Example/HYGallery.xcworkspace`、`HYGallery` scheme 和可用模拟器。说明改动、兼容性、示例入口、已验证结果及未验证原因。区分静态检查、测试执行与实际界面验收。

## 参考案例

以下数值仅适用于对应组件。其他组件按自身需求和实际参考页面决定样式。

### Toast 消息提示　换样式，保留多条并排

从 UU 的 `UUToast.swift` 看展示位置和时机，从 `UUBaseToast.swift` 看卡片。库内分别查 `Sources/HYUIToast/` 下的 `Toast.swift`、`ToastCard.swift`、`ToastIcon.swift` 和 `ToastLayout.swift`。

- **外观**　默认圆角 20 pt，内边距 12 pt，最小高度 48 pt。图标 24 pt，距正文 8 pt。白色正文 14 pt，操作文字 15 pt。深色毛玻璃上叠加浅色模式 `#D9212121`、深色模式 `#33FFFFFF`，前两位表示透明度。
- **资源**　成功使用 `toast_done.json`，错误和警告都使用 `toast_tip.json`。库内分别命名为 `HYToastSuccess`、`HYToastError`、`HYToastWarning`。只需 Lottie 播放一次，不引入 YYWebImage。动画缺失时显示备用图标，减弱动态效果时显示终帧。
- **行为**　同一容器内相同文案去重，能并排就并排，放不下时换行或排队。不同容器互不影响。替换消息时同时清掉正在显示和等待中的内容。只有点操作按钮才执行回调，且只执行一次。

### Alert 居中弹窗　同一个勾选框，两种业务规则

从 UU 的 `HFAlertController.swift` 看普通弹窗，`AlertSheetVC.swift` 看勾选场景，`UUSelectView.swift` 和 `UULoginLoadingView.swift` 看动画。库内查 `Sources/HYUIAlert/` 和共享的 `Sources/HYUIOverlay/Overlay.swift`。

- **勾选**　整行可点。图标 20 pt，与文字相距 10 pt。复用 `chat_list_select` 和 `no_choice_chunse` 的 2 倍、3 倍图。必选时用 `checkbox.bind(to: handle, actionAt: 0)` 绑定确认按钮，索引按实际操作数组确定。可选时只读取 `isSelected`。
- **提交**　用 `icon_24_loading_white_line` 原图，按按钮文字颜色着色，居中替换标题，每秒一圈。普通弹窗为 24 pt，直接传入 `HYAlertCheckbox` 时为 18 pt，文字和圆环用 0.45 秒淡入淡出。保持按钮高度和读屏名称。
- **重试**　发起请求前锁定操作，防止连点。失败后恢复原有可用状态，保留勾选结果。已禁用的按钮仍禁用。主动关闭后忽略迟到的请求结果。
- **液态玻璃**　默认在支持的 iOS 26 及以上系统给整张卡片加玻璃，按钮用无描边胶囊。默认圆角 34 pt，玻璃遮罩 35%，普通遮罩 50%。入场只缩放卡片、渐变遮罩，避免整张玻璃闪烁。旧系统使用模糊，降低透明度时使用实色。改共享层时也检查 HYSheet，避免把居中弹窗的行为带到底部面板。

### 对应的 HYGallery 验收场景

| 在哪里操作 | 怎样算通过 |
|---|---|
| HYToast → 并排提示，缩窄再恢复窗口 | 消息不重叠，重新布局不重置倒计时 |
| HYToast → 放入常驻和等待项，再替换全部消息 | 只剩新消息，旧消息不再补位 |
| HYAlert → 勾选后启用确认，反复点文字和圆环 | 最后一次选择决定确认能否点击，提交时只出现一个圆环 |
| HYAlert → 可选勾选与提交重试，取消勾选后提交 | 未勾选也能提交，首次失败仍保持未勾选，再试成功关闭 |
| HYAlert → 切换玻璃、模糊和实色，打开长正文 | 明暗模式下文字清晰，正文可滚动，操作按钮可点 |
