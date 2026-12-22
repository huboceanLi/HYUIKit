#if canImport(HYUILocalization)
import UIKit
import HYUILocalization

/// 语言列表和词表全部由 Gallery 提供。只在此页演示应用内切换，不改动设计系统的页面配置。
final class LocalizationGallery: GalleryPage {
    private var observation: HYLocalizationObserver?

    static func configureLanguages() {
        let chinese = HYLanguage(identifier: "zh-Hans", name: "简体中文")
        let english = HYLanguage(identifier: "en", name: "English")
        let japanese = HYLanguage(identifier: "ja", name: "日本語")
        let provider = HYDictionaryLocalizationProvider(translations: [
            "zh-Hans": [
                "language.title": "语言", "language.system": "跟随系统",
                "language.preview": "预览", "inbox.count": "收件箱有 %1 条新消息",
            ],
            "en": [
                "language.title": "Language", "language.system": "Follow system",
                "language.preview": "Preview", "inbox.count": "You have %1 new messages",
            ],
            "ja": [
                "language.title": "言語", "language.system": "システムに合わせる",
                "language.preview": "プレビュー", "inbox.count": "新しいメッセージが%1件あります",
            ],
        ])
        HYLanguageManager.shared.configure(
            .init(
                supportedLanguages: [chinese, english, japanese], fallbackLanguage: english,
                provider: provider, storageKey: "HYGallery.languageMode"
            ))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        observation = HYLanguageManager.shared.observe { [weak self] _ in
            self?.refresh()
        }
    }

    override func render() {
        let manager = HYLanguageManager.shared
        nav.configure(title: "language.title".localized)
        section(
            "language.preview".localized,
            [
                hint(manager.currentLanguage?.name ?? ""),
                hint("inbox.count".localized(3)),
            ], gap: 12)
        var options = [
            row(
                "language.system".localized, icon: manager.isFollowingSystem ? "checkmark.circle.fill" : "circle",
                subtitle: manager.systemLanguage?.name
            ) { _ in manager.setLanguage(.system) }
        ]
        for language in manager.supportedLanguages {
            let selected = manager.mode == .custom(language)
            options.append(
                row(language.name, icon: selected ? "checkmark.circle.fill" : "circle") { _ in
                    manager.setLanguage(.custom(language))
                })
        }
        section("language.title".localized, options)
    }
}
#endif
