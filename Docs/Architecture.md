# HYUIKit 架构

[接入说明](../README.md) · [开发指南](Development.md)

## 模块边界

仓库维护 14 个模块，包含可选的 [ListView](ListView.md)，每个模块由独立的 podspec 描述依赖和资源。Overlay 和 Presentation 是内部共享模块，通常由组件引入。

| 模块 | 直接依赖 | 职责 |
|---|---|---|
| HYUIKit | 默认导出 Design、UIKitExtensions 和七个 UI 子库 | CocoaPods 按 [Subspec](../Sources/HYUIKit/Subspecs) 编译导出文件 |
| UIKitExtensions | 无其他 Pod 依赖 | [String 扩展](../Sources/UIKitExtensions/String+UIKitExtensions.swift) 处理字符边界、编码、正则和格式化，使用系统 CryptoKit 生成兼容摘要 |
| HYUIListView | HYAsyncDisplayKit、HYSwiftSignalKit、HYUIKitRuntimeUtils | 按需创建行视图、增量更新、滚动与节点布局 |
| HYUIButton | Design | 原生按钮、图文排列和加载 |
| HYUIInput | Design | 原生输入框、单行与多行表单、清除图标 |
| HYUIKeyboard | Design | 键盘避让、交互式收起与底部操作区定位 |
| HYUIToast | Design、Lottie | 按容器排队的提示及独立动画资源包 |
| HYUIAlert | Design、Overlay | 居中弹窗、勾选控件、勾选图标 |
| HYUISheet | Design、Overlay、Presentation | 系统面板、宽窗口锚定、贴底操作和选择面板 |
| HYUINavigation | Design、Presentation | 系统导航栏、原生操作项、菜单、返回、入栈和分栏详情 |
| HYUIOverlay | Design、Core | 操作按钮、弹层生命周期和异步提交 |
| HYUIPresentation | Design | 视图与栏按钮来源、关联转场 |
| HYUIDesign | Core | 设计快照、布局计算、UIKit 样式和唯一默认资源 |
| HYUICore | 无 | Foundation 配置合并和操作状态 |

`HYUIKit/Core` 和 `HYUIKit/ListView` 分别导出独立 Swift 模块。列表的动画、手势、节点布局与辅助函数留在列表模块内。只有示例层负责把主题快照应用到行视图。

组件通过参数、闭包、视图或控制器接收宿主内容。业务 SDK、路由、接口、项目判断及演示文案留在宿主或 Example。共享能力下沉到对应模块。例如弹窗和独立按钮都使用 Design 的原生按钮样式，因此单装 Alert 无需安装 Button。

## 配置如何生效

1. [配置加载器](../Sources/HYUIDesign/Configuration.swift) 从 CocoaPods 的 `HYUIDesignResources.bundle` 读取[唯一默认文件](../Sources/HYUIDesign/Resources/HYUIConfig.json)。
2. [HYConfigMerge](../Sources/HYUICore/ConfigMerge.swift) 递归叠加项目差异，加载器再解码并检查版本、引用和数值范围。当前 schemaVersion 为 1。
3. HYDesign.current 延迟缓存主 Bundle 的加载结果。项目配置无效时记录错误并回退到默认值，默认资源也不可用时使用最小应急样式。定位错误可显式调用 `try HYDesign.load()`。
4. `HYDesign.load(overrides:)` 从库默认值派生快照。要继承项目配置，使用 `project.applying(overrides:)`。窗口或页面将快照通过 `design:` 传给组件，单次参数优先。

示例中的琥珀、森林主题各自保存在子目录，实际宿主只需按需提供一份增量文件。字体注册、主题模式应用和文案本地化由宿主负责。

## Button 的展示与加载

[HYButton](../Sources/HYUIButton/Button.swift) 通过原生按钮配置排列图文，使用页面设计快照决定字体、颜色和材质。高亮状态由 UIKit 跟踪。进入加载状态时，原有图文保留布局，居中圆环接替显示。按钮单独记录宿主设定的可用状态，退出加载后恢复最近一次设置。

独立按钮和 Overlay 分别声明 `HYUIDesign` 与 `HYUIDesign/ButtonLoading` 依赖。前者交付设计配置，后者按需打包 `HYUIButtonLoadingResources.bundle` 中的两张倍率图。组合安装时只交付一套圆环，单装输入框、导航或提示不会引入圆环。

## Input 的编辑状态

[HYInput](../Sources/HYUIInput/Input.swift) 保留原生 UITextField 工厂。单行与多行表单共用 [HYInputView](../Sources/HYUIInput/InputView.swift)，内部分别使用 UITextField 与不滚动的 UITextView。标题为 14 pt 中等字重，计数和说明为 13 pt，正文为 17 pt。标题下方留 8 pt，输入区到下划线留 16 pt。下划线失焦为 0.5 pt、聚焦为 2 pt，超限时错误色优先。清除图标仅随输入组件的 `HYUIInputResources.bundle` 交付。

[HYInputState](../Sources/HYUIInput/InputState.swift) 分开记录已确认文本和输入法组词内容。用户确认后才执行单行过滤，按过滤后的 UTF-16 前缀恢复光标，长度限制按 Swift Character 计算。组件提供状态、文本和 Return 回调。焦点跳转、跨字段校验、页面滚动与提交由宿主负责。

## Navigation 的操作与返回

[HYNavigation](../Sources/HYUINavigation/Navigation.swift) 在当前页面的 UINavigationItem 上设置标题与左右操作。系统导航控制器负责布局、滚动和转场。默认保留系统返回入口，只有显式设置左侧操作才接管返回。页面传入的闭包可先确认再调用 `back()`。组件不修改全局导航外观或返回手势代理。

[操作描述](../Sources/HYUINavigation/NavigationItem.swift) 使用页面内唯一的标识。同侧同标识操作复用 [NavigationAction](../Sources/HYUINavigation/NavigationAction.swift)，它继承 UIBarButtonItem。文字和图标使用原生 target/action，菜单直接绑定 UIMenu。点击时核对当前操作项，转场时按标识重新查找锚点。0.5 秒点击间隔按操作独立记录。仅加载期间临时设置 UIActivityIndicatorView，退出时清空 customView，并恢复最近设置的可用状态。

返回、关闭和完成图标随 `HYUINavigationResources.bundle` 交付，缺失时使用系统图标。导航栏的常规标题、背景、分组、尺寸和触摸范围交给 UIKit。iOS 27.1 及以上支持侧栏时，图标使用 `verticalPreferred`，文字使用 `automatic`。同一操作从图标变成文字时同步更新布局偏好。

## Keyboard 的布局和手势

[HYKeyboard](../Sources/HYUIKeyboard/Keyboard.swift) 通过 HYContentArea 跟随当前页面的键盘上沿和安全区。表单与底部操作区分别使用系统滚动手势。按钮锚定在操作区的 frameLayoutGuide 上，表单滚动时按钮位置保持不变。开始拖动时允许取消按钮跟踪，避免松手触发提交。键盘的位移与回弹由 UIKit 驱动。

[手机号示例](../Example/App/KeyboardGallery.swift) 在可用区域内居中排列内容。空间不足时让表单滚动。聚焦、区号选择和提交规则都由示例管理。

## Alert 的展示流程

[HYAlert](../Sources/HYUIAlert/Alert.swift) 从当前控制器展示卡片。[勾选控件](../Sources/HYUIAlert/AlertCheckbox.swift) 通过弱引用绑定指定操作，选中状态先于动画更新。勾选图标只随 Alert 安装，通过 `HYUIAlertResources.bundle` 读取。Alert 与 Sheet 通过 Overlay 获取与独立按钮相同的加载圆环。提交时保留标题尺寸和读屏名称，资源缺失时回退系统指示器。

居中弹窗由一个 UIVisualEffectView 承载内容和操作区，遮罩作为同级视图单独渐变。入场只缩放卡片，退出时淡出所属窗口的临时快照，保持玻璃层及其祖先的透明度为 1。禁用动画和减弱动态效果时跳过自定义转场。

## Sheet 的展示流程

[HYSheet](../Sources/HYUISheet/Sheet.swift) 将视图和控制器入口交给系统面板。宽窗口且来源有效时使用 popover，窗口收窄后沿用系统面板的高度档位、拖动指示条和圆角设置。默认将 `components.sheet.cornerRadius` 的 `-1` 转为 `preferredCornerRadius = nil`，让 UIKit 按当前窗口确定圆角。显式指定的 0 至 64 pt 只影响系统面板。

自定义内容、贴底操作和选择面板由 [Overlay](../Sources/HYUIOverlay/Overlay.swift) 展示。操作列表保留原始按钮数组，仅改变取消项的布局位置。选择面板复用同一个提交状态，将关闭和确认按钮固定在内容上方。可用高度不足时先滚动内容，再退回整卡滚动。贴底卡片将材质底板与滚动内容分层，避免按钮玻璃嵌入底板玻璃。底板和内容一起滑入滑出，遮罩单独淡入淡出。

[SheetGeometry](../Sources/HYUIOverlay/SheetGeometry.swift) 在布局时按当前窗口、连续可用区域和所在显示屏计算面板宽度、底部安全区和四角。自定义面板直接容纳整块内容。普通面板沿可用区展开，选择类面板在 iPad 上限宽 653 pt。底板和内容共用固定的裁剪轮廓，滚动内容时圆角保持不动。

按手机窗口的逻辑尺寸匹配折叠屏，容差为 1 pt。466 × 678 pt 外屏的顶角为 40 pt，左下角为 8 pt，右下角为 48 pt。669 × 951 pt 内屏四角为 48 pt，横向时左右各留 149 pt。边距相对整窗计算，仍避让活动分隔区。不读取设备标识，相同尺寸的不同显示屏可能共用适配值。

## Toast 的展示流程

[HYToast](../Sources/HYUIToast/Toast.swift) 在每个容器中按文案去重，同一队列的消息按入队快照取配置。布局参考区域跟随安全区和键盘，底部操作栏可通过同一视图层级的 UILayoutGuide 提供上沿。宿主决定使用哪一个分栏。

[ToastLayout](../Sources/HYUIToast/ToastLayout.swift) 先尝试并排，再按高度容纳纵排内容。[ToastCard](../Sources/HYUIToast/ToastCard.swift) 负责显示、暂停计时、按钮回调和退场。隐藏等待时保留剩余时长。[ToastIcon](../Sources/HYUIToast/ToastIcon.swift) 通过 `HYUIToastResources.bundle` 读取图标，公共接口不暴露 Lottie 类型。

## 布局和交互

- [HYViewport](../Sources/HYUIDesign/Design.swift) 使用容器完整边界判断方向，用扣除安全区、键盘和活动遮挡后的连续区域判断可用空间。[HYContentArea](../Sources/HYUIDesign/DesignUI.swift) 为浮层和页面提供约束参考。
- [Gallery](../Example/App/Gallery.swift) 在布局回调中调整已有视图。常规横向窗口的连续宽度达到 680 pt 且未使用辅助功能大字号时允许双列。宿主掌握方向策略。
- [HYActionState](../Sources/HYUICore/ActionState.swift) 为每次展示独立记录提交和关闭阶段。[Overlay](../Sources/HYUIOverlay/Overlay.swift) 负责提交失败后恢复交互、退出时取消任务及关闭回调。
- [转场来源](../Sources/HYUIPresentation/Source.swift) 由调用方提供。复用视图应重新核对数据身份，失效时返回 `nil`。宽窗口无法定位有效锚点时，Sheet 回退到系统面板。
