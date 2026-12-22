import XCTest

@testable import HYUILocalization

final class LocalizationTests: XCTestCase {
    private let english = HYLanguage(identifier: "en", name: "English")
    private let chinese = HYLanguage(identifier: "zh-Hans", name: "简体中文", resourceIdentifier: "cn_s")
    private let traditional = HYLanguage(identifier: "zh-Hant", name: "繁體中文")
    private let japanese = HYLanguage(identifier: "ja", name: "日本語")
    private let key = "LocalizationTests." + UUID().uuidString

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: key)
        super.tearDown()
    }

    private func configuration(_ languages: [HYLanguage]? = nil) -> HYLocalizationConfiguration {
        HYLocalizationConfiguration(
            supportedLanguages: languages ?? [chinese, english, japanese], fallbackLanguage: english,
            provider: HYDictionaryLocalizationProvider(translations: [
                "cn_s": ["title": "标题", "blank": "", "same": "same"],
                "en": ["title": "Title", "blank": "Text", "same": "Other", "back": "Back"],
                "ja": ["title": "タイトル"],
            ]), storageKey: key
        )
    }

    func testPreferredOrderAndScriptCompatibility() {
        let languages = [chinese, english, japanese, traditional]
        XCTAssertEqual(HYLanguageMatcher.match(["fr-FR", "ja-JP", "en"], in: languages), japanese)
        XCTAssertEqual(HYLanguageMatcher.match(["zh_Hant_TW"], in: languages), traditional)
        XCTAssertEqual(HYLanguageMatcher.match(["zh-HK"], in: languages), traditional)
        XCTAssertEqual(HYLanguageMatcher.match(["zh-Hans-CN"], in: languages), chinese)
        XCTAssertEqual(HYLanguageMatcher.match(["zh-Hant", "en-GB"], in: [chinese, english]), english)
        XCTAssertNil(HYLanguageMatcher.match([], in: languages))
    }

    func testExactRegionWinsOverGenericLanguage() {
        let british = HYLanguage(identifier: "en-GB", name: "English (UK)")
        XCTAssertEqual(HYLanguageMatcher.match(["en_GB"], in: [english, british]), british)
        XCTAssertEqual(HYLanguageMatcher.match(["en-AU"], in: [british, english]), english)
    }

    @MainActor func testRestoresChoiceAndResolvesSystemAgainOnLaunch() {
        let first = HYLanguageManager(preferences: { ["ja-JP"] })
        XCTAssertTrue(first.configure(configuration()))
        XCTAssertTrue(first.isFollowingSystem)
        XCTAssertEqual(first.currentLanguage, japanese)
        XCTAssertTrue(first.setLanguage(.custom(chinese)))
        XCTAssertEqual(UserDefaults.standard.string(forKey: key), "zh-Hans")

        let second = HYLanguageManager(preferences: { ["en-US"] })
        second.configure(configuration())
        XCTAssertEqual(second.mode, .custom(chinese))
        XCTAssertEqual(second.systemLanguage, english)
        second.setLanguage(.system)
        XCTAssertEqual(second.currentLanguage, english)
        XCTAssertEqual(UserDefaults.standard.string(forKey: key), "system")
        first.reload()
        XCTAssertEqual(first.currentLanguage, japanese)
    }

    @MainActor func testRemovedLanguageReturnsToSystemAndUnsupportedSelectionIsIgnored() {
        let manager = HYLanguageManager(preferences: { ["fr-FR"] })
        manager.configure(configuration())
        manager.setLanguage(.custom(japanese))
        manager.configure(configuration([chinese, english]))
        XCTAssertTrue(manager.isFollowingSystem)
        XCTAssertEqual(manager.currentLanguage, english)
        XCTAssertFalse(manager.setLanguage(.custom(japanese)))
        XCTAssertEqual(UserDefaults.standard.string(forKey: key), "system")
    }

    @MainActor func testInvalidConfigurationPreservesWorkingState() {
        let manager = HYLanguageManager(preferences: { ["ja"] })
        XCTAssertFalse(manager.configure(configuration([])))
        XCTAssertNil(manager.currentLanguage)
        XCTAssertEqual(manager.localized("key", defaultValue: "默认"), "默认")
        manager.configure(configuration())
        let duplicate = HYLanguage(identifier: "ZH_hans", name: "重复")
        XCTAssertFalse(manager.configure(configuration([english, chinese, duplicate])))
        XCTAssertFalse(manager.configure(configuration([chinese])))
        XCTAssertEqual(manager.currentLanguage, japanese)
    }

    @MainActor func testResourceIdentifierFallbackAndExplicitLookup() {
        let manager = HYLanguageManager(preferences: { ["zh-CN"] })
        manager.configure(configuration())
        XCTAssertEqual(manager.localized("title"), "标题")
        XCTAssertEqual(manager.localized("title", language: japanese), "タイトル")
        XCTAssertEqual(manager.currentLanguage, chinese)
        XCTAssertEqual(manager.localized("back", defaultValue: "返回"), "Back")
        XCTAssertEqual(manager.localized("unknown", defaultValue: "默认"), "默认")
        XCTAssertEqual(manager.localized("unknown"), "unknown")
        XCTAssertEqual(manager.localized("blank"), "")
        XCTAssertEqual(manager.localized("same"), "same")
    }

    @MainActor func testRefreshChangesOnlyEffectiveLanguageOrModeAndReloadForcesNotification() {
        var preferred = ["en-US"]
        let manager = HYLanguageManager(preferences: { preferred })
        manager.configure(configuration())
        var changes: [HYLanguage] = []
        let observer = manager.observe { changes.append($0) }
        manager.refreshSystemLanguage()
        preferred = ["ja"]
        manager.refreshSystemLanguage()
        manager.setLanguage(.custom(japanese))
        manager.setLanguage(.custom(japanese))
        preferred = ["zh-Hans"]
        manager.refreshSystemLanguage()
        XCTAssertEqual(manager.systemLanguage, chinese)
        XCTAssertEqual(changes, [japanese, japanese])
        manager.setLanguage(.system)
        manager.reload()
        XCTAssertEqual(changes, [japanese, japanese, chinese, chinese])
        observer.cancel()
        manager.setLanguage(.custom(english))
        XCTAssertEqual(changes.count, 4)
    }

    @MainActor func testReleasingObserverStopsUpdatesAndManagersAreIsolated() {
        let manager = HYLanguageManager()
        let other = HYLanguageManager()
        manager.configure(configuration())
        var count = 0
        var observer: HYLocalizationObserver? = manager.observe { _ in count += 1 }
        other.configure(configuration())
        XCTAssertEqual(count, 0)
        manager.reload()
        XCTAssertNotNil(observer)
        XCTAssertEqual(count, 1)
        observer = nil
        manager.reload()
        XCTAssertEqual(count, 1)
    }

    @MainActor func testLocaleNotificationUpdatesFollowingSystem() async {
        var preferences = ["en"]
        let manager = HYLanguageManager(preferences: { preferences })
        manager.configure(configuration())
        let changed = expectation(description: "系统语言变化后发布新词表")
        let observer = manager.observe { language in
            XCTAssertEqual(language, self.japanese)
            XCTAssertEqual(manager.localized("title"), "タイトル")
            changed.fulfill()
        }
        preferences = ["ja"]
        NotificationCenter.default.post(name: NSLocale.currentLocaleDidChangeNotification, object: nil)
        await fulfillment(of: [changed], timeout: 2)
        observer.cancel()
    }

    func testStringExtensionUsesCallerFallbackWhenKeyIsMissing() {
        let key = "localization.tests.missing"
        XCTAssertEqual(key.localized, key)
        XCTAssertEqual(key.localized(defaultValue: "默认文案"), "默认文案")
        XCTAssertEqual("localization.tests.%1".localized(5), "localization.tests.5")
    }

    func testNumberedParametersAreNotReparsed() {
        XCTAssertEqual(HYLocalizationFormat.render("%2 · %1 · %2 · %%", arguments: ["%2", 3]), "3 · %2 · 3 · %")
        XCTAssertEqual(HYLocalizationFormat.render("%1$@ / %2$@", arguments: ["语言", 2]), "语言 / 2")
        XCTAssertEqual(HYLocalizationFormat.render("%@ %@ %@", arguments: ["A", "B"]), "A B %@")
        XCTAssertEqual(
            HYLocalizationFormat.render("%10 %1 %11", arguments: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]), "10 1 %11")
    }

    func testBundleUsesRequestedTableAndDistinguishesMissingKeys() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".bundle")
        let directory = url.appendingPathComponent("en.lproj")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: url) }
        try #""title" = "Title"; "same" = "same";"#.write(
            to: directory.appendingPathComponent("Gallery.strings"), atomically: true, encoding: .utf8
        )
        let provider = HYBundleLocalizationProvider(bundle: try XCTUnwrap(Bundle(url: url)), tableName: "Gallery")
        XCTAssertEqual(provider.localizedString(forKey: "title", language: english), "Title")
        XCTAssertEqual(provider.localizedString(forKey: "same", language: english), "same")
        XCTAssertNil(provider.localizedString(forKey: "missing", language: english))
        XCTAssertNil(provider.localizedString(forKey: "title", language: japanese))
    }
}
