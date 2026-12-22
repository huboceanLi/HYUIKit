import UIKit
import HYUIKit
#if canImport(HYAsyncDisplayKit)
import HYAsyncDisplayKit
#endif

/// 示例应用入口。每个新场景交由独立的窗口代理管理。
@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        #if canImport(HYAsyncDisplayKit)
        // 与 Podfile 的手动初始化开关配套，避免在 +load 阶段创建 UIView 时与 UIKit 启动互相等待。
        ASInitializeFrameworkMainThread()
        #endif
        // 在创建第一个窗口前恢复共享配置。新场景连接时不重新配置其他窗口。
        if let designs = try? GallerySettings.catalog.get() {
            HYDesignContext.shared.usePreferences(.init(themes: GallerySettings.themes(designs)))
        }
        return true
    }

    func application(_ application: UIApplication, didDiscardSceneSessions sessions: Set<UISceneSession>) {
        for session in sessions {
            HYDesignPreferences(key: GallerySettings.windowKey(session)).clear()
        }
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = GalleryScene.self
        return configuration
    }
}

/// 重新连接同一场景时恢复该窗口的覆盖。
final class GalleryScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        self.window = window
        do {
            let settings = try GallerySettings(session: session)
            settings.context.attach(to: window)
            let navigation = HYNavigationController(rootViewController: Catalog(settings: settings))
            settings.context.bind(navigation.navigationBar) { bar, snapshot, _ in
                snapshot.apply(to: bar)
                bar.tintColor = snapshot.design.color(.primary)
            }
            window.rootViewController = navigation
        } catch {
            // 示例显式报告资源错误，避免打包失败时误把回退样式当成项目配置。
            let errorPage = UIViewController()
            let label = UILabel()
            label.backgroundColor = .systemBackground
            label.numberOfLines = 0
            label.text = "设计包读取失败 · \(error)"
            errorPage.view = label
            window.rootViewController = errorPage
        }
        window.makeKeyAndVisible()
    }
}
