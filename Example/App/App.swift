import UIKit
import HYUIKit
#if canImport(HYAsyncDisplayKit)
import HYAsyncDisplayKit
#endif

/// 示例应用入口。每个新场景交由独立的窗口代理管理。
@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        #if canImport(HYAsyncDisplayKit)
        // 与 Podfile 的手动初始化开关配套，避免在 +load 阶段创建 UIView 时与 UIKit 启动互相等待。
        ASInitializeFrameworkMainThread()
        #endif
        #if canImport(HYUILocalization)
        LocalizationGallery.configureLanguages()
        #endif
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = GalleryScene.self
        return configuration
    }
}

/// 在窗口创建时加载库默认值和两份增量配置，方便在同一页面比较结果。
final class GalleryScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        self.window = window
        do {
            // 演示工程将两个同名文件放入不同子目录。实际宿主只有一份增量配置时可以直接使用 HYDesign.current。
            let directory = (Bundle.main.resourceURL ?? Bundle.main.bundleURL).appendingPathComponent("Design")
            let designs = try [HYDesign.defaults()] + ["Amber", "Forest"].map {
                try HYDesign.load(from: directory.appendingPathComponent($0))
            }
            let settings = try GallerySettings(designs)
            settings.context.attach(to: window)
            let navigation = UINavigationController(rootViewController: Catalog(settings: settings))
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
