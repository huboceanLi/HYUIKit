# HYUIKit 开发指南

[接入说明](../README.md) · [架构说明](Architecture.md)

## 本地预览

两套工程共用 [App.swift](../Example/App/App.swift)、[组件目录](../Example/App/Catalog.swift)、[页面与窗口设置](../Example/App/GalleryPage.swift) 和两份增量配置。选择一种方式预览，同一 target 只接入一种包管理方式。

- [ListView 专页](ListView.md) 需要 CocoaPods 工程。阅读清单和样式控制器共用列表实现，Swift Package 示例通过 `canImport` 跳过此入口。
- [Toast 专页](../Example/App/ToastGallery.swift) 使用主 Bundle 的 `toast_mute.json` 演示自定义动画。该文件只打包进示例 App，内置动画仍由组件资源包提供。
- [Alert 专页](../Example/App/AlertGallery.swift) 提供 13 个弹窗示例，可切换主题、外观、材质、双按钮排列和遮罩行为。
- [其他组件页](../Example/App/ComponentExamples.swift) 提供独立操作入口。[名片示例](../Example/App/Gallery.swift) 保留完整交互流程。
- 新增示例时在目录注册页面，将源码和资源分别加入两个 App target 的编译和资源阶段。

| 方式 | 工程及准备工作 | Scheme |
|---|---|---|
| Swift Package | 直接打开 [HYGallery.xcodeproj](../Example/HYGallery.xcodeproj)，引用仓库根目录 | HYGallery |
| CocoaPods | 在 Example/CocoaPods 执行 `pod install`，打开 [HYGalleryPods.xcworkspace](../Example/CocoaPods/HYGalleryPods.xcworkspace) | HYGalleryPods |

Podfile、Podfile.lock、工作区、工程及共享 Scheme 纳入版本管理。Pods、.build 和个人工程状态由本机生成。新增或移除源码、资源、修改规格后，在示例目录重新运行 `pod install` 并核对锁文件。

## 修改范围

- 新增组件时同步更新 [Package.swift](../Package.swift)、独立 podspec、[总库规格](../HYUIKit.podspec)、[导出入口](../Sources/HYUIKit/Exports.swift)、两份模块检查脚本及示例。覆盖单装、组合和总库安装。
- 新增配置键时同步更新默认 JSON、强类型模型、校验、应急样式、测试和说明。检查未指定字段能否继承以及不同窗口间是否隔离。
- 公开 API 用 Swift 文档注释说明参数、回调时机、失败条件和回退行为。变更既有调用或部署版本时提供迁移说明。
- 使用库内示例验证公共行为。宿主联调单独安排，避免在公共库引入具体项目的业务逻辑。

## 轻量检查

在仓库根目录执行。需要 macOS、可用的 iOS 和 Mac Catalyst SDK、Swift 6 工具链、CocoaPods 及 Python 3。

```bash
swift package dump-package > /dev/null
./Scripts/check.sh
./Scripts/typecheck.sh
./Scripts/check-pods.sh
git diff --check
```

[基础检查](../Scripts/check.sh) 使用合成几何和模拟资源路径验证配置、布局与状态。[类型检查](../Scripts/typecheck.sh) 首次运行时由 SwiftPM 下载 Lottie，随后检查两个平台的模块、示例以及 iOS 测试源码。[Pod 检查](../Scripts/check-pods.sh) 在 .build 内安装不同依赖组合，并对示例执行 `pod install --deployment`。后两项会写入本地生成文件。

完整 App 链接、运行时资源查找、[设计测试](../Tests/HYDesignTests/DesignTests.swift)、[Alert 测试](../Tests/HYUIAlertTests/AlertTests.swift)、[Toast 测试](../Tests/HYUIToastTests/ToastTests.swift) 和设备交互需要另行验证。

## 界面回归场景

| 操作 | 预期 |
|---|---|
| 两个窗口分别选择不同配置，开关本页 24 pt 圆角 | 品牌色与圆角互不影响，关闭后恢复当前主题的值 |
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
- 从干净目录分别验证 Swift Package 和 CocoaPods 的总库、单组件接入，以及默认资源的实际加载。
