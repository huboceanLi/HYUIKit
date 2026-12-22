import XCTest
import UIKit
import HYUIKit

final class DesignContextTests: XCTestCase {
    @MainActor
    func testSnapshotDiffAndCancellation() throws {
        let context = HYDesignContext(design: try .defaults())
        let initial = context.snapshot
        var changes: [HYDesignChanges] = []
        let token = context.observe { _, change in changes.append(change) }
        let amber = try initial.design.applying(overrides: Data(##"{"colors":{"Brand_1":{"light":"#A0440B"}}}"##.utf8))
        context.update { $0.theme = amber; $0.appearance = .dark }
        context.update { $0.theme = amber }
        XCTAssertEqual(changes, [.all, [.theme, .appearance]])
        XCTAssertEqual(context.snapshot.design.palette["primary"]?.light, "#A0440B")
        XCTAssertNotEqual(context.snapshot.design, initial.design)
        token.cancel()
        context.reset()
        XCTAssertEqual(context.snapshot, initial)
        XCTAssertEqual(changes.count, 2)
    }

    @MainActor
    func testChildOverridesAndRTL() throws {
        let root = HYDesignContext(design: try .defaults())
        let page = root.child()
        let sibling = root.child()
        page.update { $0.fontScale = 1.5 }
        root.update {
            $0.appearance = .dark
            $0.fontScale = 1.25
            $0.localization = .init("ar", strings: ["name": "اسم"])
        }
        XCTAssertEqual(page.snapshot.design.font.appScale, 1.5)
        XCTAssertEqual(page.snapshot.design.theme.mode, .dark)
        XCTAssertEqual(page.snapshot.localization.semantic, .forceRightToLeft)
        XCTAssertEqual(page.snapshot.text("name"), "اسم")
        XCTAssertEqual(page.snapshot.text("unknown", fallback: "原文"), "原文")
        XCTAssertEqual(sibling.snapshot, root.snapshot)
        page.reset()
        XCTAssertEqual(page.snapshot, root.snapshot)
    }

    @MainActor
    func testReentrantUpdateAndBindingLifetime() {
        let context = HYDesignContext()
        var scales: [CGFloat] = []
        weak var released: NSObject?
        do {
            let owner = NSObject()
            released = owner
            context.bind(owner) { _, snapshot, _ in
                scales.append(snapshot.design.font.appScale)
                if scales.count == 2 { context.update { $0.fontScale = 2 } }
            }
            context.update { $0.fontScale = 1.5 }
            withExtendedLifetime(owner) {}
        }
        XCTAssertNil(released)
        context.reset()
        XCTAssertEqual(scales, [1, 1.5, 2])
    }

    @MainActor
    func testScaleAndFixedFont() throws {
        let base = try HYDesign.load(overrides: Data(#"{"font":{"dynamicType":false}}"#.utf8))
        let context = HYDesignContext(design: base)
        context.update { $0.fontScale = 4 }
        context.update { $0.fontScale = .nan }
        let design = context.snapshot.design
        XCTAssertEqual(design.font(HYFont.f17.regular).pointSize, 34)
        XCTAssertEqual(design.font(HYFont.system.fixed.f17.regular).pointSize, 17)
        XCTAssertThrowsError(try base.applying(overrides: Data(#"{"font":{"scale":0}}"#.utf8)))
    }

    @MainActor
    func testComponentIdentityAndLoading() throws {
        let context = HYDesignContext()
        let page = UIViewController()
        let navigation = HYNavigation(page, context: context)
        navigation.configure(title: "编辑", trailing: [.init("save", title: "保存") { _ in }])
        let item = try XCTUnwrap(navigation.item("save"))
        navigation.setLoading(true, for: "save")
        let button = HYButton("保存", context: context) {}
        button.loading = true
        let input = HYInput.singleLine(title: "编辑", placeholder: "姓名", context: context)
        input.setText("原始输入")
        input.onTextChange = { _ in XCTFail("更新样式不应修改输入") }
        context.update {
            $0.fontScale = 1.6
            $0.localization = .init("en", strings: ["编辑": "Edit", "保存": "Save"])
        }
        XCTAssertTrue(item === navigation.item("save"))
        XCTAssertTrue(item.customView is UIActivityIndicatorView)
        XCTAssertEqual(page.navigationItem.title, "Edit")
        XCTAssertEqual(item.title, "Save")
        XCTAssertTrue(button.loading)
        XCTAssertFalse(button.isEnabled)
        XCTAssertEqual(button.configuration?.title, "Save")
        XCTAssertEqual(input.text, "原始输入")
        navigation.setLoading(false, for: "save")
        XCTAssertTrue(item.isEnabled)
    }

    @MainActor
    func testSharedUpdatesUnattachedAndExistingComponents() {
        let shared = HYDesignContext.shared
        let preferences = shared.preferences
        shared.usePreferences(nil)
        defer { shared.usePreferences(preferences) }
        let button = HYButton("global.test") {}
        shared.update { $0.localization = .init("en", strings: ["global.test": "Updated"]) }
        XCTAssertEqual(button.configuration?.title, "Updated")
        XCTAssertEqual(HYInput.make(placeholder: "global.test").placeholder, "Updated")
        shared.reset()
        XCTAssertEqual(button.configuration?.title, "global.test")
    }

    @MainActor
    func testDefaultSourceAndExplicitOverrides() {
        let root = UIView()
        XCTAssertTrue(root.hyResolvedDesignContext === HYDesignContext.shared)
        let scoped = HYDesignContext(localization: .init("en", strings: ["保存": "Save"]))
        let manual = HYDesignContext(localization: .init("fr", strings: ["保存": "Enregistrer"]))
        let automatic = HYButton("保存") {}
        let explicit = HYButton("保存", context: manual) {}
        let fixed = HYButton("保存", design: .current) {}
        let field = HYInput.make(placeholder: "保存")
        for view in [automatic, explicit, fixed, field] { root.addSubview(view) }
        root.hyDesignContext = scoped
        XCTAssertEqual(automatic.configuration?.title, "Save")
        XCTAssertEqual(explicit.configuration?.title, "Enregistrer")
        XCTAssertEqual(fixed.configuration?.title, "保存")
        XCTAssertEqual(field.placeholder, "Save")
        scoped.update { $0.localization = .init("ar", strings: ["保存": "حفظ"]) }
        XCTAssertEqual(field.placeholder, "حفظ")
        XCTAssertEqual(automatic.semanticContentAttribute, .forceRightToLeft)
        root.hyDesignContext = nil
        XCTAssertTrue(field.hyResolvedDesignContext === HYDesignContext.shared)
        XCTAssertEqual(automatic.configuration?.title, HYDesignContext.shared.snapshot.text("保存"))
    }

    @MainActor
    func testMovingBetweenScopesDisconnectsPreviousSubscription() {
        let left = UIView(), right = UIView()
        let english = HYDesignContext(localization: .init("en", strings: ["保存": "Save"]))
        let french = HYDesignContext(localization: .init("fr", strings: ["保存": "Enregistrer"]))
        left.hyDesignContext = english
        right.hyDesignContext = french
        let button = HYButton("保存") {}
        left.addSubview(button)
        XCTAssertEqual(button.configuration?.title, "Save")
        button.loading = true
        right.addSubview(button)
        english.update { $0.localization = .init("en", strings: ["保存": "Old"]) }
        XCTAssertEqual(button.configuration?.title, "Enregistrer")
        XCTAssertTrue(button.loading)
        french.update { $0.localization = .init("fr", strings: ["保存": "Nouveau"]) }
        XCTAssertEqual(button.configuration?.title, "Nouveau")
    }

    @MainActor
    func testWindowAndPagePrecedenceAndNavigation() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let source = HYDesignContext(localization: .init("en", strings: ["编辑": "Edit"]))
        source.attach(to: window)
        let page = UIViewController()
        let nav = HYNavigation(page)
        nav.configure(title: "编辑")
        let container = UIView()
        let input = HYInput.singleLine(title: "编辑", placeholder: "姓名")
        input.setText("未保存内容")
        container.addSubview(input)
        page.view.addSubview(container)
        window.rootViewController = page
        window.addSubview(page.view)
        XCTAssertEqual(page.navigationItem.title, "Edit")
        let local = source.child()
        local.update { $0.appearance = .dark; $0.localization = .init("fr", strings: ["编辑": "Modifier"]) }
        page.view.hyDesignContext = local
        XCTAssertEqual(page.navigationItem.title, "Modifier")
        XCTAssertEqual(input.overrideUserInterfaceStyle, .dark)
        XCTAssertTrue(input.hyResolvedDesignContext === local)
        container.hyDesignContext = source
        XCTAssertTrue(input.hyResolvedDesignContext === source)
        page.view.hyDesignContext = nil
        XCTAssertEqual(page.navigationItem.title, "Edit")
        XCTAssertEqual(input.text, "未保存内容")
    }

    @MainActor
    func testInheritedBindingDoesNotRetainDetachedControl() {
        let root = UIView()
        root.hyDesignContext = HYDesignContext()
        weak var released: HYButton?
        autoreleasepool {
            let button = HYButton("按钮") {}
            released = button
            root.addSubview(button)
            button.removeFromSuperview()
        }
        XCTAssertNil(released)
    }

    @MainActor
    func testRestoresPreferencesWithUpdatedThemeAndNoInlineStrings() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = try HYDesign.defaults()
        let revised = try first.applying(overrides: Data(#"{"components":{"button":{"cornerRadius":23}}}"#.utf8))
        let source = HYDesignContext(design: first)
        source.usePreferences(.init(defaults: defaults, key: "app", themes: ["brand": first]))
        source.update {
            $0.theme = first
            $0.appearance = .dark
            $0.fontScale = 1.6
            $0.localization = .init("en", strings: ["hy.action.save": "Private"], direction: .rightToLeft)
        }
        let record = try XCTUnwrap(defaults.dictionary(forKey: "app"))
        XCTAssertEqual(Set(record.keys), ["theme", "appearance", "fontScale", "language", "direction"])
        XCTAssertEqual(record["theme"] as? String, "brand")

        let restored = HYDesignContext(design: first)
        var events = 0
        let observation = restored.observe { _, _ in events += 1 }
        restored.usePreferences(.init(defaults: defaults, key: "app", themes: ["brand": revised]))
        XCTAssertEqual(events, 2)
        observation.cancel()
        XCTAssertEqual(restored.snapshot.design.components.button.cornerRadius, 23)
        XCTAssertEqual(restored.snapshot.design.theme.mode, .dark)
        XCTAssertEqual(restored.snapshot.design.font.appScale, 1.6)
        XCTAssertEqual(restored.snapshot.localization.language, "en")
        XCTAssertEqual(restored.snapshot.localization.semantic, .forceRightToLeft)
        XCTAssertTrue(restored.snapshot.localization.strings.isEmpty)
        XCTAssertEqual(restored.snapshot.text("hy.action.save"), "Save")
        restored.reset()
        XCTAssertNil(defaults.object(forKey: "app"))
        XCTAssertEqual(restored.snapshot.design, first)
    }

    @MainActor
    func testPersistOnlyExplicitWindowOverridesAndRestoreInheritance() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = HYDesignPreferences(defaults: defaults, key: "window")
        let app = HYDesignContext()
        app.update { $0.fontScale = 1.25; $0.localization = .init("ar") }
        let window = app.child()
        window.usePreferences(preferences)
        window.update { $0.fontScale = 1.25 }
        let page = window.child()
        page.update { $0.fontScale = 2; $0.appearance = .light }
        app.update { $0.fontScale = 1.6; $0.appearance = .dark }
        XCTAssertEqual(defaults.dictionary(forKey: "window")?.count, 1)
        let restored = app.child()
        restored.usePreferences(preferences)
        XCTAssertEqual(restored.snapshot.design.font.appScale, 1.25)
        XCTAssertEqual(restored.snapshot.localization.language, "ar")
        XCTAssertEqual(restored.snapshot.design.theme.mode, .dark)
        restored.update { $0.fontScale = nil }
        XCTAssertEqual(restored.snapshot, app.snapshot)
        XCTAssertNil(defaults.object(forKey: "window"))
        restored.update { $0.localization = .init() }
        let system = app.child()
        system.usePreferences(preferences)
        XCTAssertEqual(system.snapshot.localization.language, "")
        XCTAssertFalse(system.snapshot.localization.resolvedLanguage.isEmpty)
        system.reset()
        XCTAssertEqual(system.snapshot, app.snapshot)
    }

    @MainActor
    func testUnknownThemeAndDamagedFieldsDoNotDiscardValidSettings() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["theme": "retired", "fontScale": 999, "appearance": "invalid",
                      "language": "ar", "direction": "invalid"], forKey: "account")
        let account = HYDesignPreferences(defaults: defaults, key: "account")
        let context = HYDesignContext()
        let initial = context.snapshot
        context.usePreferences(account)
        XCTAssertEqual(context.snapshot.design, initial.design)
        XCTAssertEqual(context.snapshot.localization.semantic, .forceRightToLeft)
        context.usePreferences(.init(defaults: defaults, key: "other"))
        XCTAssertEqual(context.snapshot, initial)
        context.usePreferences(nil)
        context.update { $0.fontScale = 2 }
        XCTAssertNil(defaults.object(forKey: "other"))
        XCTAssertNotNil(defaults.object(forKey: "account"))
        account.clear()
        XCTAssertNil(defaults.object(forKey: "account"))
    }

    @MainActor
    func testCatalogLookupFormatsAndLiveUpdates() {
        let context = HYDesignContext(localization: .init("en-US"))
        let button = HYButton("hy.action.save", context: context) {}
        XCTAssertEqual(button.configuration?.title, "Save")
        XCTAssertEqual(context.snapshot.text("清除"), "Clear")
        XCTAssertEqual(context.snapshot.text("unknown.key", fallback: "原文"), "原文")
        XCTAssertEqual(context.snapshot.text("unknown.key"), "unknown.key")
        // 以下两项由测试宿主 HYGallery 的目录提供。
        XCTAssertEqual(context.snapshot.text("全局配置测试中心"), "Global settings")
        for count in [1, 2] {
            let result = context.snapshot.formatted("gallery.updates", defaultValue: "\(count) 次通知")
            XCTAssertEqual(result, count == 1 ? "1 update" : "2 updates")
        }
        context.update { $0.localization = .init("ar", strings: ["hy.action.save": "Override"]) }
        XCTAssertEqual(button.configuration?.title, "Override")
        XCTAssertEqual(button.semanticContentAttribute, .forceRightToLeft)
        context.update { $0.localization = .init("ar") }
        XCTAssertEqual(button.configuration?.title, "حفظ")
        context.update { $0.localization = .init("zh-Hans-CN") }
        XCTAssertEqual(button.configuration?.title, "保存")
        XCTAssertEqual(context.snapshot.text("hy.action.cancel"), "取消")
    }
}
