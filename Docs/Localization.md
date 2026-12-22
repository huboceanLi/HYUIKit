# HYUILocalization 国际化

支持 iOS 15 和 Mac Catalyst。使用本地 Pod 脚本时选择 `hyui_pods 'HYUILocalization'` 并导入 `HYUILocalization`，或选择 `hyui_pods 'HYUIKit/Localization'` 并导入 `HYUIKit`。组件不依赖其他 Pod。UIKit 仅用于监听应用恢复活跃的通知。

## 配置业务词表

在首次构建页面前于主线程配置共享管理器。语言标识使用 BCP 47，名称用于设置页展示。资源名可以不同，默认沿用语言标识。

```swift
import HYUILocalization

let chinese = HYLanguage(identifier: "zh-Hans", name: "简体中文", resourceIdentifier: "cn_s")
let english = HYLanguage(identifier: "en", name: "English")
let provider = HYDictionaryLocalizationProvider(translations: [
    "cn_s": ["inbox.title": "收件箱", "inbox.count": "共 %1 条消息"],
    "en": ["inbox.title": "Inbox", "inbox.count": "Messages: %1"]
])

let manager = HYLanguageManager.shared
let configured = manager.configure(.init(
    supportedLanguages: [chinese, english],
    fallbackLanguage: english,
    provider: provider
))
```

支持列表不能为空，兜底语言须在列表内。标识忽略大小写及连字符和下划线的差异后须唯一，`system` 为保留值。配置失败返回 `false` 并保留之前的配置。配置前查询会返回调用方默认文案或 key。

- **本地资源**可换成 `HYBundleLocalizationProvider(bundle: .main, tableName: "Localizable")`。按 `resourceIdentifier.lproj` 目录查找，例如目录是 `zh-Hans.lproj` 时请省略上例的 `resourceIdentifier: "cn_s"`。
- **JSON 资源**由业务解析为字典。更新后可以用新词表重新配置，管理器会读取原有偏好。
- **自定义资源**由业务实现 `HYLocalizationProvider.localizedString(forKey:language:)`。支持后台同步查词，请提前完成下载和解析，保证并发读写安全。缺词返回 `nil`，空串及与 key 相同的文案均视为有效。原有 Provider 更新缓存后在主线程调用 `manager.reload()`。

## 选择和恢复语言

```swift
manager.setLanguage(.custom(chinese))
manager.setLanguage(.system)
```

`mode` 表示选择，`currentLanguage` 表示实际语言，`systemLanguage` 表示当前系统偏好匹配的语言。首次安装、已选语言下架时默认跟随系统。依次检查系统首选语言，每项优先匹配完整标识，再选择兼容的书写系统和地区，均未命中才使用兜底语言。

管理器在系统区域变化、应用恢复活跃时重新核对偏好，也可调用 `refreshSystemLanguage()`。手动模式保留选择。设置页可以用 `supportedLanguages` 按配置顺序展示语言，并单独提供跟随系统选项。

默认用 `UserDefaults.standard` 保存模式或语言标识。多实例请指定不同的 `storageKey`。应用和扩展可在各自配置时传入同一 App Group 的 `UserDefaults` 和相同存储键。各进程独立提供资源，需要重新读取共享偏好时调用 `reload()`。语言变化通知仅在进程内发布。

## 取词和页面更新

```swift
let title = "inbox.title".localized
let count = "inbox.count".localized(3)
let emptyText = "inbox.empty".localized(defaultValue: "暂无消息")
let preview = manager.localized("inbox.title", language: english)
```

查询顺序为目标语言、配置的兜底语言、调用方默认值、原始 key。指定语言只影响单次查询。字符串扩展使用共享实例。模板支持 `%1`、`%2`、`%1$@` 等位置参数，或按顺序填写 `%@`。用 `%%` 输出百分号。参数不足时保留占位符，参数内容不会被再次替换。

```swift
private var languageObserver: HYLocalizationObserver?

override func viewDidLoad() {
    super.viewDidLoad()
    updateText()
    languageObserver = HYLanguageManager.shared.observe { [weak self] _ in
        self?.updateText()
    }
}

private func updateText() {
    titleLabel.text = "inbox.title".localized
}
```

`observe` 只接收后续变化。令牌释放或调用 `cancel()` 即可取消。还可监听 `Notification.Name.languageDidChange`，将 `object` 指定为管理器实例。切换模式、实际语言改变、重新配置和主动重载都会在主线程通知。相同模式下重复选择同一语言不会重复通知。

HYUIDesign 的 `HYLocalization` 仍由页面管理，组件不会自动覆盖窗口或页面的词表和布局方向。参见 [示例页面](../Example/App/LocalizationGallery.swift) 和 [单元测试](../Tests/HYUILocalizationTests/LocalizationTests.swift)。
