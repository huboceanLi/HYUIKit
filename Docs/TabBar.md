# HYUITabBar 悬浮玻璃底栏

支持 iOS 15 及以上和 Mac Catalyst。入口在 HYGallery 的「导航与转场 → HYTabBar」。在[示例页面](../Example/App/TabBarGallery.swift)点「设置」再切回「聊天」，分别播放 `TabSettings.json` 和 `TabChat.json`。另有静态图、自定义 Item、指南针动画、角标和页面切换示例。

## 接入

在使用项目本地 Pod 助手的 Podfile 中选择一种安装方式，见[总库接入](../README.md)。

```ruby
hyui_pods 'HYUITabBar'
# 或同时安装默认组件
# hyui_pods 'HYUIKit', 'HYUIKit/TabBar'
```

单装使用 `import HYUITabBar`。按需引入子规格时使用 `import HYUIKit`。底栏通过 CocoaPods 精确依赖 `lottie-ios 4.6.1`，与 Toast 同装时共用一份。业务无需另行声明 Lottie。若宿主已经固定了其他版本，需先统一依赖版本。

## 页面与导航

```swift
import UIKit
import HYUITabBar

let tabs = HYTabBarController()
tabs.setTabs([
    .init(id: "messages", title: "消息", image: UIImage(systemName: "bubble.left"),
          selectedImage: UIImage(systemName: "bubble.left.fill"), badge: .count(12)) {
        let page = UIViewController()
        HYNavigation(page).configure(title: "消息")
        return page
    },
    .init(id: "explore", title: "发现", image: UIImage(systemName: "safari"),
          animation: .named("TabCompass"), badge: .dot) {
        let page = UIViewController()
        HYNavigation(page).configure(title: "发现")
        return page
    }
], selectedID: "messages")
window.rootViewController = HYNavigationController(rootViewController: tabs)
```

每个页面可以在自己的 `viewDidLoad` 调用 `HYNavigation(self).configure`、`setHidden`。选中页面通过 `HYNavigation(self).push(detail)` 进入详情。底栏属于一级页面，跟随一级页面一起退出和返回。也可继承 `HYTabBarController`，重写 `setupTabs()` 创建项目。

- 每个标识必须唯一且非空。默认选中首个启用的页面。首次选中才调用其工厂，工厂应返回无父容器的页面。闭包引用宿主时使用弱引用。
- `setTabs` 按标识保留已有页面，用新数组中的角标和样式覆盖旧配置。需要更换同标识的页面工厂和实例时使用 `replaceTab`。非法配置返回 `false`，原页面保持不变。
- 使用 `insertTab`、`moveTab`、`removeTab` 调整顺序和数量。移除当前项后选中第一个启用的页面。空数组清空页面和底栏。
- `selectedID` 和 `selectedViewController` 返回当前选择。`viewController(for:)` 只读取缓存。`releasePage(for:)` 可释放后台页，下次访问重新创建。
- 默认不响应页面横向轻扫。按需打开 `allowsPageSwipe`，跳过禁用项和纯操作项，避开屏幕边缘、控件及横向滚动区域。设置 `tabBar.configuration.animatesPageChanges` 可开启淡入。
- 父页面进出场期间拒绝更换子页面。完成切换后再执行下一次选中或结构变更，避免在选中回调中递归切换。

## 悬浮外观与内容避让

默认在 iOS 26 及以上使用交互式 `UIGlassEffect`，旧系统使用 `UIBlurEffect(style: .systemUltraThinMaterial)`，叠加浅深色面板、边缘高光和阴影。公开材质由系统决定模糊强度。主题指定 `.blur` 或 `.solid` 时沿用主题选择。开启「降低透明度」时胶囊改为实色。

- 常规高度下胶囊高 62 点，左右各留至少 21 点，最大宽度 500 点。可用 `configuration.height` 调整高度，最低 44 点。紧凑横屏高 48 点，有图标的标准项目隐藏标题并保留读屏文案。
- 整条底边使用不透明度为 60% 的主题画布色。遮罩从胶囊上方 8 点开始，在最多 40 点内逐渐显现，延伸到窗口底部。设置 `configuration.backgroundColor` 可以单独给胶囊染色。`showsSeparator` 默认关闭，打开后沿胶囊显示细边框。
- 页面铺满容器。控制器将胶囊与系统安全区之间的高度差叠加到当前子页面的 `additionalSafeAreaInsets.bottom`，切走时移除。列表可以铺满页面并使用系统自动调整的滚动边距。固定按钮按页面安全区布局即可。
- 手指按下时，选中镜片浮起，镜片内的图标和标题最多放大到 1.15 倍。轻点时浮起至少保留 0.22 秒，页面选择无需等待材质回落。拖动会保留落点偏移，随加速和减速伸缩，松手时继承最近的速度。
- 拖动只改变预览。松手通过 `shouldSelect` 后才创建页面、更新读屏选中态并播放动画。拖到禁用项、操作项或取消时回到原位。这个手势与内容区的 `allowsPageSwipe` 独立。开启「减弱动态效果」后保留跟手移动，关闭浮起、缩放和弹性吸附。

### 镜片材质和构建选项

独立安装默认使用公开 UIKit 接口。iOS 26 及以上在按下时给镜片叠加玻璃材质，旧系统使用超薄模糊。两条路径共用运动计算和双层遮罩。

示例的 Podfile 仅在 `HYUITabBar` 的 Debug 配置加入 Swift 编译条件 `HY_TABBAR_PRIVATE_LENS`。该分支在 iOS 26 及以上尝试使用 UIKit 私有镜片，先检查类和方法签名，接口缺失或不匹配时使用公开实现。iPadOS 26 关闭下层折射，Mac Catalyst 使用公开实现。私有接口存在系统兼容和上架审核风险，示例 Release 配置不包含这段实现。业务若要在内部调试中启用，需对 Pod 目标设置同一条件。

## 图标与自定义内容

静态图默认作为模板渲染，传入 `.alwaysOriginal` 保留原色。选中时优先播放 JSON 动画，未选中使用普通图或动画首帧。业务将动画加入自己的资源包，使用 `.named("TabCompass", bundle: .main)` 或 `.data(jsonData)`。示例文件只随 Gallery 提供。资源无效时显示选中静态图或普通图。开启减弱动态效果时直接展示选中终帧。

镜片内外分别显示选中层和普通层。模板图和标题自动按当前层染色。JSON 默认保留原色，指定 `animationColorKeypaths` 后两层使用同一动画模型，分别为命中的填充或描边设置颜色。路径取决于动画文件内的图层名称，未命中的细节保留原色。

```swift
var chat = HYTabBarItem(id: "chat", title: "聊天", image: UIImage(systemName: "bubble.left"),
                        animation: .named("TabChat")) { UIViewController() }
chat.animationColorKeypaths = ["**.Fill 1.Color"]
chat.style.normalColor = .label
chat.style.selectedColor = .systemIndigo
```

```swift
final class TitleItem: UILabel, HYTabBarContent {
    func update(_ state: HYTabBarItemState) {
        textAlignment = .center
        text = state.title
        font = state.font
        textColor = state.titleColor
        backgroundColor = state.isSelected ? state.tintColor.withAlphaComponent(0.1) : .clear
    }
}

var profile = HYTabBarItem(id: "profile", title: "我的") { UIViewController() }
profile.customView = { TitleItem() }
tabs.insertTab(profile)
```

自定义视图负责内容展示。`customView` 为普通层和选中层各创建一个实例，传入的 `state.isSelected` 表示该层的视觉样式。请在控制器的 `didSelect` 中处理实际选中事件。若两次返回同一个实例，该项只在提交后更新样式。点击热区、读屏、禁用状态和角标由外层控件统一管理，`customBadgeView` 只创建一次。单项 `style` 优先于 `tabBar.configuration.itemStyle`，未指定的颜色和字体取自当前设计作用域。标题按国际化键解析，支持从右至左布局。

## 角标和交互

```swift
tabs.setBadge(.count(128), for: "messages")
tabs.setBadge(.dot, for: "explore")
tabs.setBadge(.text("NEW"), for: "profile")
tabs.setBadge(.none, for: "messages")
tabs.selectTab("explore")
```

默认红点和数字使用 HYBadgeView，超过 99 显示 99+，读屏保留实际数量。非正数、空字符串及 `.none` 隐藏。使用 `badgeStyle` 定制上限、颜色、字体和红点大小，`badgeOffset` 调整位置。使用 `customBadgeView` 完全自定义角标，需提供固有尺寸或实现 `sizeThatFits`。

控制器子类重写 `shouldSelect` 拦截选择，`willSelect` 和 `didSelect` 处理切换。首次切换立即执行，再次单击当前项等待双击窗口结束后调用 `didReselect`。双击和长按分别交给 `didDoubleTap`、`didLongPress`。标记 `isAction = true` 的项目无需页面工厂，点击时调用 `didTapAction` 并保留当前页面。

只需要底栏视图时创建 `HYTabBar(frame: .zero)`，调用 `setItems`，用 `shouldSelect` 和 `onEvent` 处理交互。宿主负责布局和页面切换。将底栏贴到容器底边，使用 `sizeThatFits(_:)` 或固有高度保留上下留白。安全区变化后使用 Frame 的宿主需重新测量。
