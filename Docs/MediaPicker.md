# HYMediaPicker 图片选择器

[示例页面](../Example/App/MediaPickerGallery.swift) · [公开接口](../Sources/HYUIMediaPicker/MediaPicker.swift) · [单元测试](../Tests/HYUIMediaPickerTests/MediaPickerTests.swift)

## 安装

支持 iOS 15 和 Mac Catalyst 15 及以上。宿主与 HYUIKit 同级时，按下面的本地 Podfile 接入。把 MyApp 换成目标名称。已有 target 或 post_install 时合并到原有配置里。

```ruby
require_relative '../HYUIKit/Scripts/local_pods'
platform :ios, '15.0'

target 'MyApp' do
  use_frameworks!
  hyui_pods 'HYUIMediaPicker'
end

post_install do |installer|
  hyui_configure_pods(installer)
end
```

每个 target 在一次 `hyui_pods` 调用中列出需要的组件。执行 `pod install` 后打开宿主工作区。

| 需求 | Podfile 中的调用 | Swift 导入 |
|---|---|---|
| 独立图片选择器 | `hyui_pods 'HYUIMediaPicker'` | `import HYUIMediaPicker` |
| 仅由总库导出选择器 | `hyui_pods 'HYUIKit/MediaPicker'` | `import HYUIKit` |
| 默认组件加选择器 | `hyui_pods 'HYUIKit', 'HYUIKit/MediaPicker'` | `import HYUIKit` |

独立 Pod 默认仅直接依赖 HYUIDesign，并通过设计模块使用 HYUICore 和 HYSwiftSignalKit。默认安装 HYUIKit 时不引入选择器。当前使用仓库本地规格，尚未发布远端版本。

## 相册权限

在宿主应用的 Info.plist 中填写符合实际用途的 `NSPhotoLibraryUsageDescription`。例如“浏览相册并选择个人头像”。多语言应用可在 InfoPlist.strings 中翻译该说明。自定义网格使用 PhotoKit 的 `.readWrite` 权限读取照片，组件没有写入、删除或上传操作。

选择器在展示后首次请求授权。有限访问时可点「管理可访问的照片」。示例 App 设置了 `PHPhotoLibraryPreventAutomaticLimitedAccessAlert` 为 YES，用页面入口管理有限访问。该项会影响整个 App，宿主按需设置。拒绝访问时可跳转设置，系统限制访问时显示说明。

## 选择与回填

```swift
import UIKit
import Photos
import HYUIMediaPicker

final class ProfileController: UIViewController {
    private var selected: [PHAsset] = []

    func pickPhotos() {
        let options = HYMediaPicker.Configuration(
            maximumCount: 9,
            selectedIdentifiers: selected.map(\.localIdentifier)
        )
        HYMediaPicker.show(from: self, configuration: options) { [weak self] result in
            switch result {
            case let .selected(assets):
                self?.selected = assets
            case .cancelled:
                break
            case .unavailable:
                // 检查宿主是否正在展示其他弹层，以及相册用途声明是否已填写。
                break
            }
        }
    }
}
```

- 默认最多选 9 张。设置 `maximumCount: 1` 可选头像，选择新照片会替换旧照片。传入小于 1 的值时按 1 处理。
- 回填时先去重并过滤无权访问、已删除或非图片的标识，再按顺序截到上限。取消不会修改外部数组。至少选择一张才可完成，业务清空操作由宿主提供。
- 点圆圈选中，点照片进入大图。横向起手可以连续选择或取消，起点决定整段操作。1、3、5 列支持选择，15、31 列供快速浏览，点照片回到 5 列。底部「预览已选」按选择顺序打开预览，预览中可继续调整选择。
- 默认继承展示页面的 HYDesignContext。可用 `context:` 指定独立来源，或仅传 `design:` 固定样式。提供简体中文、英语及阿拉伯语的组件文案，系统授权弹窗和相册原名由系统提供。
- `.selected` 仅返回按顺序排列的 PHAsset，设备外不要将 localIdentifier 当作通用文件地址。图库权限和资源可用性会变化，使用前需处理读取失败。GIF 和实况照片在网格与预览中按静态图显示。当前范围不含相机、视频选择和发送流程。

## 在预览中编辑

单装时使用 `hyui_pods 'HYUIMediaPicker/Editing'`，从总库导出时使用 `hyui_pods 'HYUIKit/MediaPicker', 'HYUIMediaPicker/Editing'`。仅安装基础选择器时，调用 `showEditing` 直接回调 `.unavailable`，不会请求相册权限。

`HYMediaPicker.showEditing(from:previous:completion:)` 全屏展示选择器。点大图工具栏中的裁剪、画笔或调色图标直接编辑。确认后回到预览，已修改的照片自动选中。顶部圆圈显示选择顺序。点返回回到网格，点蓝色对勾完成选图。返回的 `Item.asset` 是原始相册资源，编辑图由 `Item.editedImage` 提供。下次把已选数组传入 `previous` 即可恢复草稿。普通 `show` 保留原有行为。详见[完整调用及回填规则](ImageEditor.md#选择器内编辑)。

## 按需读取原图

需要原始图像数据时对单张资源发起请求。下例允许从 iCloud 下载，取消时调用 `PHImageManager.default().cancelImageRequest(requestID)`。若希望获得用户在系统相册中编辑后的版本，改用 `.current`。

```swift
let options = PHImageRequestOptions()
options.isNetworkAccessAllowed = true
options.version = .original
let requestID = PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) {
    data, type, orientation, info in
    guard let data else { return } // 处理取消或读取失败
    // 按业务需求保存或上传，更新 UIKit 时切回主线程。
    print(data.count)
}
```

## 手动验收

打开 HYGallery → 媒体组件 → HYMediaPicker，使用至少两个相册和三张测试图片。

1. 测试首次授权、有限访问、拒绝、空相册和从设置返回。确认未授权时不会展示旧图片。
2. 单选时先选 A 再选 B，完成后只显示 B。多选时跨相册依次选 B、A、C，取消 A 后 C 的编号应变成 2。再次打开核对回填顺序。
3. 在 2 张上限示例中横滑选中三张，第三张应被拦截。由已选照片起手横滑取消，竖向滑动应滚动网格。
4. 双指缩放网格，打开大图后左右翻页、双击或捏合缩放。断网预览仅在 iCloud 的照片，恢复网络后重试。检查快速滚动和切换相册时是否串图。
5. 在预览中调整选择，普通选图尝试下拉取消，编辑模式从网格取消，或在预览点完成，检查回调只触发一次。切换语言、深浅色、字号，调整窗口宽度并检查 Duo 侧栏和 VoiceOver 操作。

## 来源与许可

从 Telegram-iOS 的 MediaGrid 适配了横滑选择手势与缩放档位。相册查询、UICollectionView 网格、预览和回调由 HYUIKit 实现。编辑能力来自 [HYUIImageEditor](ImageEditor.md)，未引入 Telegram 账号、聊天和发送模块。

[Telegram 官方授权说明](https://telegram.org/apps)列出 iOS 源码采用 GNU GPL v2 或更高版本。上游版本、文件位置和许可文本见[来源记录](../Sources/HYUIMediaPicker/Licenses/NOTICE.md)和[许可证](../Sources/HYUIMediaPicker/Licenses/GPL-2.0.txt)。内部组件库的用途和接入它的 App 的分发范围需分别评估，包含该选装模块的产品对外分发前请先核对许可要求。
