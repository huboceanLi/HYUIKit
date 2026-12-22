# TransitionKit

TransitionKit 为 UIView、CALayer 和 ASDisplayNode 提供动画。宿主负责选择触发事件、目标布局和转场时机。列表、导航和面板各自独立，均可在没有 TransitionKit 的应用中使用。

## 选装

本地宿主和 HYUIKit 同级时，在 Podfile 中选择一行 `hyui_pods`。默认安装 `HYUIKit` 不包含转场。

```ruby
require_relative '../HYUIKit/Scripts/local_pods'
platform :ios, '15.0'

target 'Client' do
  use_frameworks!
  hyui_pods 'TransitionKit'
  # hyui_pods 'HYUIKit/TransitionKit'
  # hyui_pods 'HYUIKit/ListView', 'HYUIKit/TransitionKit'
end

post_install do |installer|
  hyui_configure_pods(installer)
end
```

单装也可直接在 target 内写 `pod 'TransitionKit', :path => '../HYUIKit'`。独立导入使用 `import TransitionKit`。选装 Subspec 后也可统一用 `import HYUIKit`。兼容函数将旧依赖的部署下限提升到 15.0，并且只为 HYAsyncDisplayKit 0.3.9 的 ASDisplayNode.mm 补充 Catalyst 图层类型声明。已有 post_install 时将这行放进原有回调。部署版本处理见 [Gallery 的 Podfile](../Example/Podfile)。

## 从一次布局更新开始

```swift
import UIKit
import TransitionKit

func layoutCard(_ card: UIView, target: CGRect, animated: Bool) {
    let transition: ComponentTransition =
        animated && !UIAccessibility.isReduceMotionEnabled ? .spring(duration: 0.45) : .immediate
    transition.setFrame(view: card, frame: target)
    transition.setCornerRadius(layer: card.layer, cornerRadius: 20)
}
```

在主线程提交更新。动画中多次修改目标时，位置和大小会从当前显示状态接续。这里的卡片由页面直接设置 frame。若卡片由约束布局，可更新约束后用 `transition.animateView { container.layoutIfNeeded() }` 提交变化。

| 场景 | 入口 |
|---|---|
| 直接更新、缓动、回弹、自定义贝塞尔 | `ComponentTransition` |
| 同一套布局更新视图、图层或节点 | `ContainedViewLayoutTransition` |
| 横向和纵向使用不同时间或曲线 | `CombinedTransition` |
| 进度由手势或滑块驱动 | `ControlledTransition` |
| 按稳定 ID 编排子组件进场、重排和退场 | `ComponentHostView`、`CombinedComponent`、`ComponentTransition.Appear` 和 `Disappear` |

使用交互动画时由页面持有 `ControlledTransition(duration: 1, curve: .linear, interactive: true)`。先向 `animator` 登记目标属性，调用 `startAnimation()`，再传入 0 到 1 的进度。完成或离开页面时调用 `finishAnimation()` 清理暂停的图层动画。参考[独立演示](../Example/App/TransitionGallery.swift)。

## 与列表组合

[行程示例](../Example/App/TransitionListGallery.swift) 把选择状态留在控制器中。行创建时安装一次事件，绑定时更新 ID。每次点选先将图标坐标转换到页面，再提交新快照。动画在页面自己的图标上运行，不持有行视图。连续点击时取消上一段动画，旧回调不能清空新图标。减弱动态效果开启时直接显示选择结果。

## 组合动画

在 HYGallery 的「动画实验室」中打开以下两页。两个示例的控制器只在宿主里组合组件。图文按钮沿用当前窗口的设计上下文。

- [星轨信使](../Example/App/OrbitTransitionGallery.swift) 从 HYButton 的图片位置发射纸飞机。按压反馈使用 ComponentTransition，飞行、轨迹、行星和粒子共享 DisplayLinkAnimator 的进度。拖动时间轴可暂停、倒放或从任意位置继续。点「重置」回到起点。
- [黑胶唱片架](../Example/App/RecordTransitionGallery.swift) 从 HYListView 中选择封面，观察封面放大、唱片抽出和控制区依次出现。用 HYButton 暂停、继续或收起。唱片和波形共用 SharedDisplayLinkDriver，仅演示视觉效果，不播放音频。收起时检查封面是否回到原行，再打开另一行检查复用。

打开「减弱动态效果」时，发射会直接显示送达状态，唱片以静态封面展示。Gallery 在应用启动回调中手动初始化 HYAsyncDisplayKit，以免 XCTest 注入期间在动态库加载阶段创建视图。此配置只用于示例宿主，见 [Podfile](../Example/Podfile) 和 [AppDelegate](../Example/App/App.swift)。

## 迁移与运行时边界

- 本仓库的源码 Pod 版本与 HYUIKit 同步。迁移旧版 1.0.0 时替换原有本地来源并移除旧 XCFramework 引用。两个版本不能混装。
- 原 Display、ComponentFlow 源码合并在一个 Swift 模块中。将旧模块导入改为 `import TransitionKit`，例如 `ComponentFlow.Rectangle` 改为 `TransitionKit.Rectangle`。节点由 HYAsyncDisplayKit 统一导出。
- 旧的 `Child`、`ChildMap`、`Guide` 和 `StoredActionSlot` 分别改成 `makeChild`、`makeChildMap`、`makeGuide` 和 `makeStoredActionSlot`。转场内的 `ListViewAnimationCurve.Default` 对应 `.standard`。其余大写开头的工具函数、屏幕常量和枚举值改用小驼峰命名。
- 同名扩展统一使用 `UIView.animationDurationFactor()`、`CGRect.center`。自定义 `Interpolatable` 的实现使用 `transitionInterpolator()`，以便同时导入列表。
- 原生动画的参数覆盖由 `ComponentTransition.animateView` 管理。首次选择 spring、bounce 或 custom 时安装一次 CALayer 动画转发，转发方法在进程内保留。只有主线程在同步提交作用域内的弹簧动画会更换参数。嵌套调用结束后恢复外层参数。避免在该闭包中同时提交无关动画。普通 `setFrame` 和手动进度无需安装此转发。
- 本组件没有复制旧运行时的控制器、窗口或导航拦截。HYUIKitRuntimeUtils 自带的初始化行为仍由该依赖负责。原有部分滤镜依赖非公开系统接口，系统缺少对应能力时可返回 nil。业务接入前应评估是否使用这类效果。
- [来源与许可说明](../Sources/TransitionKit/Licenses/NOTICE.md) 随源码保留。

## 验收

在 HYGallery 首页进入「动画实验室」。在独立示例中快速切换目标，检查运动是否接续。切到「进度」，拖动后点完成，确认没有动画残留。切到「原生」，比较回弹和自定曲线。再进入组合示例，滚动中连续选择不同地点，检查卡片与高亮行是否始终一致。iPad 分屏、Mac Catalyst 改变窗口宽度时重复上述操作。
