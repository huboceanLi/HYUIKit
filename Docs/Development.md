# HYUIKit 开发指南

[接入说明](../README.md) · [架构说明](Architecture.md)

## 本地预览

在仓库根目录执行 `pod install --project-directory=Example --deployment`，打开 [HYGallery.xcworkspace](../Example/HYGallery.xcworkspace)，选择 `HYGallery` Scheme。该工作区同时加载示例工程和 Pods 工程。

示例包含 [App.swift](../Example/App/App.swift)、[组件目录](../Example/App/Catalog.swift)、[页面与窗口设置](../Example/App/GalleryPage.swift) 和两份增量配置。

- [ListView 专页](ListView.md) 使用选装的 `HYUIKit/ListView`。阅读清单和样式控制器共用列表实现。
- [图片编辑器专页](../Example/App/ImageEditorGallery.swift) 使用内置示例图验证独立编辑器，真实相册联动在图片选择器页面，见[手动验收](ImageEditor.md#hygallery-手动验收)。
- [图片选择器专页](../Example/App/MediaPickerGallery.swift) 使用选装的 `HYUIKit/MediaPicker`，在已导入测试照片的设备上验证相册授权、连续选择、预览和回填，详见[验收步骤](MediaPicker.md#手动验收)。
- [Storage 专页](../Example/App/StorageGallery.swift) 使用选装的 `HYUIKit/Storage`，在独立临时目录中演示写入、统计与清理。配置 App Groups 和运行环境变量 `HY_STORAGE_APP_GROUP` 后可额外只读检查共享目录，见[接入说明](Storage.md#app-group-共享文件)。
- [Toast 专页](../Example/App/ToastGallery.swift) 使用主 Bundle 的 `toast_mute.json` 演示自定义动画。该文件只打包进示例 App，内置动画仍由组件资源包提供。
- [Alert 专页](../Example/App/AlertGallery.swift) 提供 13 个弹窗示例，可切换主题、外观、材质、双按钮排列和遮罩行为。
- [Sheet 专页](../Example/App/SheetGallery.swift) 提供 12 个示例，可对比自定义内容、贴底操作、选择器、系统面板和失效锚点回退。
- [TabBar 专页](../Example/App/TabBarGallery.swift) 提供悬浮玻璃底栏、静态图、自定义视图、JSON 动画和单栈导航。示例动画 `TabChat.json`、`TabSettings.json` 和 `TabCompass.json` 仅加入 HYGallery。
- [Navigation 专页](../Example/App/NavigationGallery.swift) 提供系统标题、Duo 侧栏布局、原生菜单、两种编辑页、连点计数和来源转场。
- [Keyboard 专页](../Example/App/KeyboardGallery.swift) 用手机号表单演示键盘交互、固定底部按钮和居中布局。
- [Input 专页](../Example/App/InputGallery.swift) 提供单行、多行、计数边界、过滤与原生输入示例。
- [Button 专页](../Example/App/ButtonGallery.swift) 可切换主题和材质，检查图文排列、按压、加载、防连点和状态恢复。
- [其他组件页](../Example/App/ComponentExamples.swift) 提供独立操作入口。[名片示例](../Example/App/Gallery.swift) 保留完整交互流程。
- 新增示例时在目录注册页面，将源码和资源加入 `HYGallery` 的编译和资源阶段。新增测试文件时，将其加入 `HYUIKitTests` 的编译阶段。

Podfile、Podfile.lock、工作区、工程及共享 Scheme 纳入版本管理。Pods、.build 和个人工程状态由本机生成。新增或移除源码、资源、修改规格后，在示例目录重新运行 `pod install` 并核对锁文件。

## 修改范围

- 新增组件时同步更新独立 podspec、[总库规格](../HYUIKit.podspec)、[按需导出入口](../Sources/HYUIKit/Subspecs) 和 [默认组件类型检查入口](../Sources/HYUIKit/Exports.swift)、两份模块检查脚本及示例。覆盖单装、组合和总库安装。
- 新增配置键时同步更新默认 JSON、强类型模型、校验、应急样式、测试和说明。检查未指定字段能否继承以及不同窗口间是否隔离。
- 公开 API 用 Swift 文档注释说明参数、回调时机、失败条件和回退行为。变更既有调用或部署版本时提供迁移说明。
- 使用库内示例验证公共行为。宿主联调单独安排，避免在公共库引入具体项目的业务逻辑。

## 布局规范

**组件内部和所有 Demo 必须使用 Frame 布局。业务宿主可以用 Frame 或 Auto Layout 放置组件。** 这两条规则分别约束子视图的排版和组件外框的归属。

| 范围 | 规则 |
|---|---|
| 组件内部 | 在 `layoutSubviews()` 中按当前 `bounds` 设置所管理子视图的 `frame`。视图有变换时使用 `bounds` 和 `center`。 |
| Gallery 和 Demo | 控制器在 `viewDidLayoutSubviews()` 中计算内容区并设置各视图的 Frame。示例行、组头、弹层和自定义指示器遵守相同规则。 |
| 业务宿主 | 可以直接设置组件的 `frame`，也可以将其加入层级后关闭自动转约束并添加外部约束。组件不修改自身外框或替宿主切换 `translatesAutoresizingMaskIntoConstraints`。业务传入的自定义内容可以自行选择内部布局方式。 |

组件和示例代码不得使用 `NSLayoutConstraint`、布局锚点约束、SnapKit 等约束 DSL 或 `UIStackView` 排版。可以读取系统布局指南的 `layoutFrame`。已依赖 HYUIDesign 的页面可直接读取 `HYViewport.resolve(in: view).frame`，避免重复扣减安全区。保留 UIKit 系统控件自身的内部实现。

### 测量与更新

- 初始化时安装子视图和事件。布局时只做必要的测量与定位。内容、字号、语言或方向变化后调用 `setNeedsLayout()`，避免在布局回调中反复强制刷新。
- 需要按内容测量时实现 `sizeThatFits(_:)`，测量和实际排版使用相同的字体、间距与换行规则。具有自然尺寸的控件按需实现 `intrinsicContentSize`，尺寸变化时调用 `invalidateIntrinsicContentSize()`。依赖外部尺寸的列表等容器由宿主给定宽高。
- 以当前窗口中的容器为准，使用逻辑起止方向布局。为窄宽、长文案和大字号确定换行、压缩或重排方式，保证尺寸非负，保留焦点、选中态和滚动位置。

### 布局验收

1. 检查组件和 Demo 的布局路径，包括封装的辅助方法，确认没有间接安装约束。用测试宿主分别直接设置 Frame 和添加外部约束，检查相同可用尺寸下内容排版一致，宿主更新尺寸后组件不覆盖外框。
2. 用同一实例检查 iPhone 横竖屏、iPad 分屏后恢复、Mac Catalyst 连续缩放。结合大字号、长文本和 RTL 检查遮挡、裁切、触控区域及键盘焦点。
3. 记录静态检查和实际运行各自的结果。未明确要求构建时，不运行需要编译的验证。

## 多语言混排

在 HYGallery 的「组合示例 → 多语言混排」中，可以编辑中文、英语、高棉语、泰语和阿拉伯语混排的内容，切换预览字号、栏宽和行高开关。示例给普通标签和富文本传入同一份固定行高 20 pt 的原文。

内置文案默认开启 `adjustsLineHeightForContent`。排版按内容判断，不依赖当前语言。多行文字保留原来的最小行高，允许需要更多空间的行单独增高。单行标签优先利用现有留白。不会改写调用方的富文本或替换字体。原生按钮和输入框沿用系统绘制，组件为文字预留高度。列表索引和分段标题在独立模块内使用 UIKit 字形尺寸。

```swift
let label = design.label(title, HYFont.f17.regular)
label.adjustsLineHeightForContent = false

let input = HYInput.multiline(placeholder: placeholder)
input.adjustsLineHeightForContent = false
HYToast.show(message, in: host, adjustsLineHeightForContent: false)
```

- 普通标签、富文本、表单、信息行、空状态、按钮、搜索、分页、底栏和角标在实例上切换。原生单行输入框由 `HYInput.make` 的同名参数控制。
- 弹窗通过 `HYAlertOptions`，HUD、媒体选择和底栏通过各自的配置传值。Sheet 操作列表、选择器和独立图片编辑器在展示时传值。开关只影响内置文案，宿主提供的自定义内容单独设置。
- Frame 宿主在宽度、文本或开关变化后按实际宽度调用 `sizeThatFits` 并更新外框。约束宿主提供水平宽度并允许固有高度生效。固定外框高度和系统控件自带的行数限制仍然有效。

## 轻量检查

在仓库根目录执行。需要 macOS、可用的 iOS 和 Mac Catalyst SDK、Swift 6 工具链、CocoaPods 及 Python 3。

```bash
./Scripts/check.sh
./Scripts/typecheck.sh
./Scripts/check-pods.sh
git diff --check
```

[基础检查](../Scripts/check.sh) 使用合成几何和临时命名资源包验证配置、布局与状态。[类型检查](../Scripts/typecheck.sh) 按示例锁文件执行 `pod install --deployment`，使用 HYSwiftSignalKit 和 lottie-ios 的源码生成临时模块接口，检查两个平台的默认组件、图片编辑器、图片选择器、存储模块、示例以及对应的 iOS 测试源码。列表依赖的第三方模块由 CocoaPods 集成，在 HYGallery 工作区验证。[Pod 检查](../Scripts/check-pods.sh) 在 .build 内安装不同依赖组合，并对示例执行 `pod install --deployment`。后两项会写入本地生成文件。

在 HYGallery 工作区选择模拟器，按 `⌘U` 运行 [DesignContext](../Tests/HYDesignTests/DesignContextTests.swift)、[Design](../Tests/HYDesignTests/DesignTests.swift)、[Badge](../Tests/HYUIBadgeTests/BadgeTests.swift)、[Button](../Tests/HYUIButtonTests/ButtonTests.swift)、[Input](../Tests/HYUIInputTests/InputTests.swift)、[Navigation](../Tests/HYUINavigationTests/NavigationTests.swift)、[Keyboard](../Tests/HYUIKeyboardTests/KeyboardTests.swift)、[Alert](../Tests/HYUIAlertTests/AlertTests.swift)、[Sheet](../Tests/HYUISheetTests/SheetTests.swift)、[ListView](../Tests/HYUIListViewTests)、[ImageEditor](../Tests/HYUIImageEditorTests/ImageEditorTests.swift)、[MediaPicker](../Tests/HYUIMediaPickerTests/MediaPickerTests.swift) 和 [Toast](../Tests/HYUIToastTests/ToastTests.swift) 单元测试。新增[通用组件](Components.md)的测试见 [基础交互与图片请求](../Tests/HYUIComponentTests)、[通用行](../Tests/HYUIRowTests)、[状态视图](../Tests/HYUIStateViewTests)、[分页](../Tests/HYUIPagerTests)和[异构列表](../Tests/HYUIListViewTests/MixedListTests.swift)。界面交互按下表验证。

## 界面回归场景

- 在「组合示例 → 多语言混排」选择窄栏和 22 pt，观察高棉语下方笔画、泰语上标与下一行的距离。展开、收起富文本时，末行与操作按钮应分开。
- 在多行输入框中追加或删除内容，切换行高适配后再恢复。预览应实时更新，切换时保留输入内容。清空后应收回额外高度。切换回宽栏后，检查普通标签和富文本的换行及高度。

| 操作 | 预期 |
|---|---|
| 两个窗口跟随全局，一边打开拖动排序并移动曲目，另一边切换英语和字号 | 已完成的排序和模式保留，行高、曲名、锁定提示和读屏操作更新 |
| 在动画实验室拖动进度或暂停纸飞机，另一窗口切换语言 | 场景、滑块数值和暂停状态保留，说明、进度和按钮切换语言 |
| 在行程中选取地点或展开唱片，另一窗口切换阿拉伯语 | 选中地点或打开的唱片保留，行程摘要更新，唱片布局和控制区适配 RTL |
| 全局切换森林、深色、125%、英语，退出并重启 | 目录和设置中心恢复选择，英文通知次数按单复数显示 |
| 当前窗口覆盖为阿拉伯语，仅本页改中文，再重新连接同一场景 | 当前窗口恢复阿拉伯语和 RTL，页面覆盖消失，其他窗口保持各自选择 |
| 重置窗口再重启，随后重置全局并重启 | 窗口恢复跟随全局，全局恢复初始主题和系统语言 |
| 全局配置测试中心 → 两个窗口跟随全局，再给一个窗口覆盖字号 | 主题继续联动，字号仅在未覆盖的窗口联动。切回全局后恢复同步 |
| 仅本页 → 修改语言和外观 → 打开弹层 → 返回目录 | 导航和弹层跟随当前页，其他页面保留窗口配置 |
| 点击局部预览两次，检查同组按钮和输入框 | 两个组件一起切换和恢复，其他区域不变 |
| 全局配置测试中心 → 切换主题、深浅色、字号、语言和方向，重复选择相同配置 | 首次完整通知，后续显示实际变化项，相同配置不重复分发 |
| 输入中文组词，切换字号和颜色。列表滚动后改变字号 | 输入框保留文本和焦点，组词结束后更新编辑器，列表行高和内容更新 |
| 显示常驻提示，切换阿拉伯语和方向。在弹窗内勾选并提交 | 提示文案和操作随语言切换，确认状态不丢失，提交时只出现一个加载指示器 |
| 在底部面板和系统面板中输入，再点击切换配置。打开局部覆盖并切换全局主题 | 面板保留输入，局部预览维持森林主题和 125% 字号，关闭覆盖后继承当前窗口 |
| 两个窗口分别选择不同配置，开关本页 24 pt 圆角 | 品牌色与圆角互不影响，关闭后恢复当前主题的值 |
| HYTabBar → 轻按、慢拖经过图标、快速反向、松手和取消 | 落指时镜片浮起，横跨图标时局部变色，角标保持一份。松手切换后两层动画同步，滑到操作项或取消时归位 |
| HYTabBar → 滚动至底部、拖动选中项、横屏和切换外观 | 列表从渐变和胶囊下方经过，最后一行可完整显示。拖动后选中背景归位，紧凑横屏保留图标 |
| HYTabBar → 设置、聊天、发现，切换语言、主题和角标 | 依次播放齿轮、气泡和指南针动画，未读数、选中页与滚动位置保留，阿拉伯语下图标和角标镜像布局 |
| HYTabBar → 切换中间操作项、长按和双击聊天、进入详情再侧滑返回 | 操作项不换页，长按只提示，双击清零。进入详情时底栏随一级页退出，返回时恢复 |
| HYNavigation → 选择长标题与双图标，在 Duo 上切换外屏、内屏和横竖屏 | 标题不遮挡控件，叠层图标和更多菜单由系统分组，图标周围没有额外的小圆圈，两个入口都能点击 |
| HYNavigation → 切换图标和文字、仅文字，再切回双图标 | 详情入口显示对应的图标或文字且能打开页面，菜单可切换标题，返回正常 |
| HYNavigation → 图标操作或文字操作，点击保存，加载中关闭「允许保存」 | 加载时显示系统圆环。失败后恢复原生按钮并保持禁用，重新允许后能重试。可通过系统返回或关闭按钮退出 |
| HYNavigation → 切换为计数并快速连点，再恢复菜单和图标 | 0.5 秒内只响应一次，恢复后的叠层图标能进入详情，系统侧滑返回正常 |
| HYKeyboard → 从禁用的 Continue 下滑越过软键盘上沿，再往上拉回 | 键盘和按钮一起移动，表单随可用空间重新居中，拉回后仍可输入 |
| HYKeyboard → 输入数字，按住 Continue 下滑收起键盘，再单击按钮 | 拖动不会弹出提交提示，单击只出现本地演示提示。点号码可再次聚焦 |
| HYInput → 单行与多行，输入拼音后选词，再点下一项 | 组词期间已确认字数不变，选词后更新，未超限时下一项聚焦备注，回车保留换行 |
| HYInput → 计数边界，依次点击剩余 20 和超出 1 | 右侧先显示灰色 20，再显示红色 -1，失焦后错误色仍在，清空后恢复 |
| HYInput → 输入过滤和回填，粘贴 A12B34 后点击回填 | 粘贴保留 1234，回填保留 A12B34，编辑时点清除后键盘仍可用 |
| HYInput → 备注中输入长文，切换宽度和大字号 | 内容和占位文字完整换行，输入区随高度增长，键盘上方可看到光标 |
| HYButton → 材质与角色，切换玻璃、实色和深色模式 | 主要和危险按钮使用各自的强调色，按压反馈可见，开启降低透明度后使用填色 |
| HYButton → 加载与重试，连点按钮再关闭「允许提交」 | 只发起一次模拟请求，图文原位切换为圆环。两秒后保持禁用，打开开关后可重试 |
| HYButton → 图文排列、按压与圆角 | 切换大字号后标题可换行，纯图标有读屏名称，拖出再移入时按压反馈同步，胶囊与配置圆角可对比 |
| 名片示例 → 编辑名片，在 Duo 外屏对比中等和展开高度，再切换到内屏 | 系统面板的底角随窗口和展示状态调整，检查左右底角与屏幕边缘的间距 |
| HYSheet → 设备详情与展开收起 | 展开、收起时高度跟随内容，底边保持 8 pt 间距，点关闭或遮罩后可以重新展示 |
| HYSheet → 自定义选择面板 | 用 iPad 宽窗口对比上一个示例，选择面板居中且不超过 653 pt，缩窄后两侧各留 10 pt，滚动时底板和内容的四角保持一致 |
| HYSheet → 基础操作与危险操作，切换玻璃和模糊 | iOS 26 及以上的玻璃按钮具有独立边缘高光和按压反馈，主操作突出，危险操作为红字，模糊模式恢复填色胶囊 |
| HYSheet → 长列表与固定取消，滚到最后一项 | 取消在下方可点，选项 20 的原始下标为 20，窄窗口可以滚动 |
| HYSheet → 时间选择与提交重试 | 提交时顶栏显示 18 pt 圆环，失败后保留时间，重试成功后更新页面，取消不保存 |
| HYSheet → 提交失败与重试，连点并点遮罩 | 只有一项显示 24 pt 圆环，提交中不可取消，失败后禁用项仍不可点 |
| HYSheet → 输入校验与键盘避让 | 输入单个字符时显示错误，输入合法值可以关闭，键盘不遮挡输入框 |
| HYSheet → 从当前按钮展开、锚点失效时回退 | 宽窗口有效来源锚定展示，窄窗口或来源失效时使用系统面板 |
| HYAlert → 长正文滚动，切换横竖屏和大字号 | 正文可滚动，空间充足时操作保持可见，窗口极矮时仍可滚到操作区 |
| 勾选后启用确认，连续点击圆环和文字，勾选后提交 | 确认按钮和读屏状态与最后一次勾选同步，提交时显示 18 pt 圆环，勾选和取消暂时锁定 |
| 可选勾选与提交重试，修改默认选中状态再提交 | 未勾选也可提交，失败后保留选择，淡出时立即重试仍能显示圆环 |
| 对比危险操作与提交失败重试 | 24 pt 圆环居中替换标题，颜色跟随操作，按钮高度不变。首次失败后标题恢复，再次提交成功关闭 |
| 依次选择玻璃、模糊、实色，检查浅色、深色、降低透明度和减弱动态效果 | 卡片与操作区共用同一层材质，转场无重复淡入，降低透明度后回退实色 |
| 开启点遮罩关闭，分别在普通确认和提交中点击遮罩 | 普通确认只回传遮罩关闭，提交中保持展示，失败后禁用项仍不可点 |
| 进入主动关闭示例并立即提交 | 3 秒后只回传一次主动关闭，迟到的结果不恢复弹窗 |
| Duo 外屏、内屏竖向、内屏横向之间切换，编辑期间弹出键盘 | 保留输入和开关状态，键盘不改变方向判断 |
| HYToast → 样式，依次测试内置动画、静音动画和缺失资源，开启减弱动态效果再试 | 动画只播放一次，减弱动态效果时直接显示终帧，资源缺失时显示信息图标 |
| HYToast → 队列，先放入常驻与等待项，再点替换或清空 | 原有两条消息均不再出现 |
| HYToast → 避让，依次检查输入栏和两个容器，再退出页面 | 提示跟随键盘与输入栏，两个容器可以独立清除，退出后无残留 |
| 显示并排提示后缩小窗口，随后恢复宽度 | 空间允许时并排，窄窗口中纵排或排队，重复文案去重，重新布局不重置计时 |
| 点击常驻提示的撤销按钮或清空提示 | 撤销只回调一次，清空时不执行撤销 |
| 半折叠时展示长提示和贴底操作，再改变字号与可用高度 | 主要内容可读，操作可达，检查多处遮挡和极窄空间 |
| 开启模拟失败，连续点击确认，重试或主动退出 | 提交不重复，失败可重试，退出后无残留遮罩和重复回调 |
| iPad 分屏或 Catalyst 缩放时打开编辑面板，移除原锚点 | 失效来源可回退，带取消项的自定义卡片可用 Escape 退出 |
| 交互式返回或宿主切换方向后恢复 | 导航栈和弹层状态正确，减弱动态效果和降低透明度设置生效 |

## 内部分发前核对

当前 0.2.0 为本地开发基线。所有 podspec 指向同一仓库，预期使用与版本号相同的标签。内部分发前检查以下事项。

- HYUIKit 采用 [Proprietary 专有许可](../LICENSE)，仅限公司内部使用。确认源码仓库和 Pod 规格源均为私有，且所有 podspec 的许可声明与根目录一致。
- 确认版本标签对应完整源码，所有独立 Pod 及其传递依赖均能从目标规格源解析。仅在仓库中放置 podspec 无法完成远端分发。
- 从干净目录使用 CocoaPods 分别验证总库、单组件接入和默认资源的实际加载。

## ListView 性能与复用回归

使用 `Example/HYGallery.xcworkspace` 的 `HYGallery` scheme，在 iPhone、iPad 模拟器和 Mac Catalyst 分别执行测试。三端用同一组输入，便于区分算法退化和设备负载波动。

| 场景 | 可复查的行为 |
|---|---|
| [万行快照置顶](../Tests/HYUIListViewTests/ListViewTests.swift) | 末行移到第一位只产生一次删除和一次插入。其他内容更新要保留正确的新旧下标。 |
| [异构列表跨屏复用](../Tests/HYUIListViewTests/MixedListTests.swift) | 在 390 × 640 点的视口中，使用两份注册和 32 个空闲名额，连续跨越 32 个位置。检查创建量、清理次数、实际复用与旧数据残留。 |
| [连续滚动和释放](../Tests/HYUIListViewTests/ListViewportTests.swift) | 从当前原生偏移逐步增加和减少 10 点，共 240 步。逐步核对可见 ID，预取区不与可见区重叠。离窗后预取全部取消，列表可释放。 |
| [窗口和页面切换](../Tests/HYGalleryTests/GalleryFrameTests.swift) | 改变窗口宽高，检查混合列表、排序、刷新和分段列表的外框。分页返回后搜索内容仍保留。 |

`layoutIfNeeded()` 可以提交下一笔列表更新。验证更新结果时，使用测试辅助方法 `waitForUpdates()` 等待排队事务执行完毕。滚动引擎会重新定位原生偏移，模拟连续拖动时应输入相对位移，跨页面恢复阅读位置时使用稳定 ID 和锚点。

这些用例统计逻辑行为和视图数量。评估帧率、主线程耗时、峰值内存和手势手感时，另外在目标设备上用 Release 构建和 Instruments 录制快速滚动、连续反向、拖动贴边与跨组排序。
