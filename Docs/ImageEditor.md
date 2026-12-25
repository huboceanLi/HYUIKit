# HYImageEditor 图片编辑器

[公开接口](../Sources/HYUIImageEditor/ImageEditor.swift) · [示例](../Example/App/ImageEditorGallery.swift) · [测试](../Tests/HYUIImageEditorTests/ImageEditorTests.swift)

## 安装

支持 iOS 和 Mac Catalyst 15 及以上。下面假设应用与 HYUIKit 目录同级，已使用 CocoaPods。把目标名称替换为实际值，已有 target 和 post_install 时合并到原有配置中。

```ruby
require_relative '../HYUIKit/Scripts/local_pods'
platform :ios, '15.0'

target 'MyApp' do
  use_frameworks!
  hyui_pods 'HYUIImageEditor'
end

post_install do |installer|
  hyui_configure_pods(installer)
end
```

每个 target 选一行，执行 `pod install` 后打开工作区。远端规格尚未发布。

| 使用场景 | Podfile | 导入 |
|---|---|---|
| 单独编辑 UIImage | `hyui_pods 'HYUIImageEditor'` | `import HYUIImageEditor` |
| 总库默认组件加编辑器 | `hyui_pods 'HYUIKit', 'HYUIKit/ImageEditor'` | `import HYUIKit` |
| 仅在选图时编辑 | `hyui_pods 'HYUIMediaPicker/Editing'` | `import HYUIMediaPicker` |
| 从总库导出两个入口 | `hyui_pods 'HYUIKit/MediaPicker', 'HYUIKit/ImageEditor', 'HYUIMediaPicker/Editing'` | `import HYUIKit` |

独立编辑器直接依赖 HYUIDesign，使用 UIKit 和 Core Image，无需相册权限。选择器仅在选装 Editing 时引入编辑器，接入相册时仍需填写 [NSPhotoLibraryUsageDescription](MediaPicker.md#相册权限)。默认安装总库时不包含两者。

## 单图编辑

```swift
import UIKit
import HYUIImageEditor

final class EditorExample: UIViewController {
    private var draft = HYImageEditor.Draft()
    private let preview = UIImageView()

    // 为同一张图片保留原始输入和草稿。更换原图时重置 draft。
    func edit(original: UIImage) {
        HYImageEditor.show(original, from: self, draft: draft) { [weak self] result in
            switch result {
            case let .finished(output):
                self?.draft = output.draft
                self?.preview.image = output.image
            case .cancelled:
                break
            case .unavailable:
                // 检查输入图片和当前展示页面。
                break
            }
        }
    }
}
```

- 默认继承展示页面的 HYDesignContext。传入 `context:` 指定独立来源，或单独传 `design:` 固定样式。界面支持简体中文、英语和阿拉伯语。
- 完成后返回合成图和内存草稿。`draft.isEdited` 表示是否存在编辑。草稿按原图保留几何、调色和标注信息，重开后可以继续修改，不跨进程保存，撤销记录只在本次编辑中有效。
- 预览按长边 1440 像素处理。编辑后默认导出长边不超过 4096 像素，`maximumPixelSize` 限定在 1 至 8192。未修改直接完成时原样返回输入图片。组件不写相册、不上传文件，导出为静态 UIImage，不保留原文件元数据或动画。

## 操作方式

- 大图预览和独立编辑器共用黑色画布、白色工具图标和蓝色确认按钮。工具栏按窗口可用空间切换到底部或侧边。材质跟随当前配置，开启降低透明度时使用实色。图标和笔刷随独立资源包 `HYUIImageEditorResources.bundle` 安装。
- 独立编辑时，从工具栏进入裁剪、涂鸦或调色。点叉号放弃当前工具内的修改，点对勾保留修改并回到总览。在总览再次点对勾导出。在总览或调色页长按画面查看原图，松开恢复。
- 裁剪支持拖动四角、旋转、镜像和比例预设。选择拉直、垂直透视或水平透视后拖动刻度尺，轻点刻度尺归零。拉直和透视只改变底图，已有标注保留在画布坐标上。
- 涂鸦面板可直接切换六种笔刷，选中笔刷后上下拖动或拖动滑杆调整粗细。文字在画布内输入，点对勾确认输入，再拖动、缩放或旋转。贴纸按钮提供本地表情。

## 选择器内编辑

```swift
import UIKit
import Photos
import HYUIMediaPicker

final class PickerExample: UIViewController {
    private var selected: [HYMediaPicker.Item] = []

    func pick() {
        HYMediaPicker.showEditing(from: self, configuration: .init(maximumCount: 9),
                                  previous: selected, maximumPixelSize: 2048) { [weak self] result in
            guard case let .selected(items) = result else { return }
            self?.selected = items
            for item in items {
                if let image = item.editedImage {
                    // 使用编辑后的图片。
                    print(image.size)
                } else {
                    // 未编辑，按需从 PhotoKit 获取。
                    print(item.asset.localIdentifier)
                }
            }
        }
    }
}
```

- `show` 保留只选图的行为及原来的 `[PHAsset]` 回调。`showEditing` 全屏展示，点大图工具栏可直接进入对应工具，确认后回到预览。完成有效编辑后自动选中图片，保持已有选择顺序。单选时替换旧图，多选达到上限后仍可编辑已选图片。
- `asset` 始终指向原始资源。上传、保存或展示时优先使用 `editedImage`。重置所有编辑并完成时该字段为 nil。取消编辑保留上次结果，取消选择该图会清除本次会话内对应的编辑。取消整个选择器不会改动调用方保存的 previous。
- 重开时传入 `previous` 可回填编辑结果和草稿。指定非空 `selectedIdentifiers` 时以它决定顺序和范围。图库更新时清除已删除或失去访问权的图片。
- 点工具后单独向 PhotoKit 请求高质量静态图片，支持 iCloud 和失败重试。输入长边目标为 2048 至 4096 像素。每张已编辑图默认输出最长边 2048 像素，可指定 1 至 4096。多图结果保存在内存，较大的选择上限建议搭配较小的输出尺寸。

## HYGallery 手动验收

1. 在「媒体组件 → HYImageEditor」使用内置示例图，无需相册授权。拖动裁剪框边角、移动和捏合裁剪框，切换比例、左转和镜像，确认文字方向和裁剪结果。
2. 上下滚动调色滑杆列表，切换色调、模糊和曲线标签，来回拖动滑杆并长按画面对比原图。工具使用 Core Image，增强和曲线效果与 Telegram 的 Metal 实现会有差别。
3. 测试画笔、箭头、荧光笔、霓虹笔、局部模糊和橡皮擦。添加文字或表情后拖动、双指缩放或旋转。点选已有文字再改色、编辑或删除。橡皮擦只处理绘画层。
4. 测试撤销、重做、重置、完成和再次编辑。在编辑时旋转设备、改变窗口尺寸、切换语言与外观，检查标注和裁剪位置。
5. 在「媒体组件 → HYMediaPicker → 选择并编辑图片」中编辑两张照片。检查网格、已选预览和返回结果，再次打开复查草稿。补测上限、取消、iCloud 断网重试及有限访问变化。

## 上游与范围

适配了 Telegram-iOS 的 MediaCropGeometry 和 MediaEditorValues 中的裁剪手柄、比例、转向、调色工具与滑杆范围，并复用上游工具图标和笔刷素材。页面、画布、草稿及 Core Image 合成由 HYUIKit 实现。本模块不包含 Telegram 账号、聊天发送、在线贴纸库、视频时间线或完整 Metal 渲染链。

[上游来源记录](../Sources/HYUIImageEditor/Licenses/NOTICE.md)和[许可文本](../Sources/HYUIImageEditor/Licenses/GPL-2.0.txt)随模块保留。根据 [Telegram 官方说明](https://telegram.org/apps)，iOS 上游代码使用 GNU GPL v2 或更高版本。包含这些代码的应用对外分发前应单独核对许可要求。
