# HYUIKit 开发指南

本指南适用于整个仓库。HYUIKit 是基于 Swift 和 UIKit 的 iOS 组件库，通过 CocoaPods 集成。随着项目演进，将已确定的开发约定补充到本文件。

## 组件质量规范

开发、修复、重构或评审 HYUIKit 组件、Demo 示例、公共样式和底层 Swift 代码时，使用本地项目技能 `$hyuikit-quality`。若未自动加载，读取 `.agents/skills/hyuikit-quality/SKILL.md`。该技能不随仓库提交，若本地缺失，按本指南继续工作。纯文档和工程维护无需启用。

## 布局规范

- **所有组件内部和 Demo 示例必须使用 Frame 布局。** 在 `layoutSubviews()` 或 `viewDidLayoutSubviews()` 中根据当前容器安排子视图。禁止用 Auto Layout 约束、约束 DSL 或 `UIStackView` 排版。示例中的组件也由页面设置 Frame。
- **组件对外必须同时支持 Frame 和 Auto Layout。** 由宿主决定组件自身的位置、尺寸和 `translatesAutoresizingMaskIntoConstraints`。组件只布局自己管理的内容，不改写宿主分配的外框，不干预业务传入视图的内部布局。按需提供尺寸测量和固有尺寸失效通知。
- iPhone、iPad、Mac Catalyst 共用布局逻辑。依据当前容器、安全区、可用空间和阅读方向动态重排，覆盖旋转、分屏、窗口连续缩放、动态字体和 RTL。禁止按设备型号或主屏尺寸推算布局。
- 开发和评审时按[开发指南中的布局规范](Docs/Development.md#布局规范)检查内部实现和两种外部接入方式。历史实现不得作为新增约束布局的依据。

## 工程结构

- `HYUIKit/Classes/` 存放可复用的组件库源码。
- `HYUIKit/Assets/` 存放组件库资源。引入资源时检查 `HYUIKit.podspec` 的打包配置。
- `HYUIKit.podspec` 定义组件库版本、支持平台、源码范围和依赖。
- `Example/HYUIKit/` 存放示例应用，通过 `Example/Podfile` 引用本地组件库。
- `Example/Tests/` 存放 XCTest 单元测试。

## 开发约定

- 修改前先阅读相关代码和配置，保持改动与当前任务相关，保留工作区中已有的修改。
- 组件库应能独立使用，避免依赖示例应用的代码或资源。
- 仅对调用方需要使用的类型和成员开放访问权限。修改公开 API 时同步检查示例和测试。
- CocoaPods 生成的文件由工具维护。需要调整集成方式时，修改 `HYUIKit.podspec` 或 `Example/Podfile`，避免直接编辑 `Example/Pods/`。

## 运行与验证

- **除非用户明确要求，否则功能开发或 Bug 修复完成后不主动编译或构建项目，也不主动执行会触发编译或构建的测试或示例运行。**
- 新增、移动或删除组件库源码，或修改 Pod 配置后，在仓库根目录执行 `pod install --project-directory=Example`。
- 修改组件行为时，按需补充 XCTest 用例。默认通过代码审查和静态检查验证改动。
- 用户明确要求运行测试或示例时，使用 `Example/HYUIKit.xcworkspace`、`HYUIKit-Example` scheme 和可用的 iOS 模拟器。
- 完成后检查变更范围，说明已执行的验证及结果。若有未验证的部分，注明原因。

## 当前配置提示

`HYUIKit.podspec` 声明最低支持 iOS 15.0，`Example/Podfile` 仍声明 iOS 10.0。两处配置尚未统一，重新安装依赖时可能遇到最低系统版本冲突。
