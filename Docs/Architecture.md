# HYUIKit 架构

[接入说明](../README.md) · [开发指南](Development.md)

## 模块边界

Swift Package 提供 9 个产品，含内部依赖共 11 个模块。CocoaPods 在此基础上增加可选的 [ListView](ListView.md)，共 12 个独立规格。Overlay 和 Presentation 是内部共享模块，通常由组件引入。

| 模块 | 直接依赖 | 职责 |
|---|---|---|
| HYUIKit | 默认导出 Design 和六个 UI 子库 | Swift Package 编译 [Exports.swift](../Sources/HYUIKit/Exports.swift)，CocoaPods 按 [Subspec](../Sources/HYUIKit/Subspecs) 编译导出文件 |
| HYUIListView | HYAsyncDisplayKit、HYSwiftSignalKit、HYUIKitRuntimeUtils | 按需创建行视图、增量更新、滚动与节点布局，仅 CocoaPods 可选 |
| HYUIButton、HYUIInput | Design | 原生按钮和输入框 |
| HYUIToast | Design、Lottie | 按容器排队的提示及独立动画资源包 |
| HYUIAlert | Design、Overlay | 居中弹窗、勾选控件、勾选和提交图标 |
| HYUISheet | Design、Overlay、Presentation | 系统面板、宽窗口锚定面板和贴底操作 |
| HYUINavigation | Design、Presentation | 系统导航栏、入栈和分栏详情 |
| HYUIOverlay | Design、Core | 操作按钮、弹层生命周期和异步提交 |
| HYUIPresentation | Design | 视图与栏按钮来源、关联转场 |
| HYUIDesign | Core | 设计快照、布局计算、UIKit 样式和唯一默认资源 |
| HYUICore | 无 | Foundation 配置合并和操作状态 |

`HYUIKit/Core` 和 `HYUIKit/ListView` 分别导出独立 Swift 模块。列表的动画、手势、节点布局与辅助函数留在列表模块内。只有示例层负责把主题快照应用到行视图。

组件通过参数、闭包、视图或控制器接收宿主内容。业务 SDK、路由、接口、项目判断及演示文案留在宿主或 Example。共享能力下沉到对应模块。例如弹窗和独立按钮都使用 Design 的原生按钮样式，因此单装 Alert 无需安装 Button。

## 配置如何生效

1. [配置加载器](../Sources/HYUIDesign/Configuration.swift) 从 SwiftPM 的 Bundle.module 或 CocoaPods 的 HYUIDesignResources.bundle 读取[唯一默认文件](../Sources/HYUIDesign/Resources/HYUIConfig.json)。
2. [HYConfigMerge](../Sources/HYUICore/ConfigMerge.swift) 递归叠加项目差异，加载器再解码并检查版本、引用和数值范围。当前 schemaVersion 为 1。
3. HYDesign.current 延迟缓存主 Bundle 的加载结果。项目配置无效时记录错误并回退到默认值，默认资源也不可用时使用最小应急样式。定位错误可显式调用 `try HYDesign.load()`。
4. `HYDesign.load(overrides:)` 从库默认值派生快照。要继承项目配置，使用 `project.applying(overrides:)`。窗口或页面将快照通过 `design:` 传给组件，单次参数优先。

示例中的琥珀、森林主题各自保存在子目录，实际宿主只需按需提供一份增量文件。字体注册、主题模式应用和文案本地化由宿主负责。

## Alert 的展示流程

[HYAlert](../Sources/HYUIAlert/Alert.swift) 从当前控制器展示卡片。[勾选控件](../Sources/HYUIAlert/AlertCheckbox.swift) 通过弱引用绑定指定操作，选中状态先于动画更新。勾选和提交图标只随 Alert 安装，通过 SwiftPM 模块或 CocoaPods 的 HYUIAlertResources.bundle 读取。Alert 提供圆环图片和尺寸，Overlay 在提交按钮上播放旋转动画，标题保留布局和读屏标签。贴底卡片仍用系统指示器。

居中弹窗由一个 UIVisualEffectView 承载内容和操作区，遮罩作为同级视图单独渐变。入场只缩放卡片，退出时淡出所属窗口的临时快照，保持玻璃层及其祖先的透明度为 1。禁用动画和减弱动态效果时跳过自定义转场。

## Toast 的展示流程

[HYToast](../Sources/HYUIToast/Toast.swift) 在每个容器中按文案去重，同一队列的消息按入队快照取配置。布局参考区域跟随安全区和键盘，底部操作栏可通过同一视图层级的 UILayoutGuide 提供上沿。宿主决定使用哪一个分栏。

[ToastLayout](../Sources/HYUIToast/ToastLayout.swift) 先尝试并排，再按高度容纳纵排内容。[ToastCard](../Sources/HYUIToast/ToastCard.swift) 负责显示、暂停计时、按钮回调和退场。隐藏等待时保留剩余时长。[ToastIcon](../Sources/HYUIToast/ToastIcon.swift) 通过 SwiftPM 模块资源或 HYUIToastResources.bundle 读取图标，公共接口不暴露 Lottie 类型。

## 布局和交互

- [HYViewport](../Sources/HYUIDesign/Design.swift) 使用容器完整边界判断方向，用扣除安全区、键盘和活动遮挡后的连续区域判断可用空间。[HYContentArea](../Sources/HYUIDesign/DesignUI.swift) 为浮层和页面提供约束参考。
- [Gallery](../Example/App/Gallery.swift) 在布局回调中调整已有视图。常规横向窗口的连续宽度达到 680 pt 且未使用辅助功能大字号时允许双列。宿主掌握方向策略。
- [HYActionState](../Sources/HYUICore/ActionState.swift) 为每次展示独立记录提交和关闭阶段。[Overlay](../Sources/HYUIOverlay/Overlay.swift) 负责提交失败后恢复交互、退出时取消任务及关闭回调。
- [转场来源](../Sources/HYUIPresentation/Source.swift) 由调用方提供。复用视图应重新核对数据身份，失效时返回 `nil`。宽窗口无法定位有效锚点时，Sheet 回退到系统面板。
