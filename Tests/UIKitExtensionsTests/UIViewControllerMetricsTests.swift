import UIKit
import UIKitExtensions
import XCTest

final class UIViewControllerMetricsTests: XCTestCase {
    @MainActor
    func testQueryDoesNotLoadViews() {
        let page = UIViewController()
        XCTAssertEqual(page.navigationBarHeight, 0)
        XCTAssertEqual(page.tabBarHeight, 0)
        XCTAssertFalse(page.isViewLoaded)

        let navigation = UINavigationController()
        let tabs = UITabBarController()
        let navigationLoaded = navigation.isViewLoaded
        let tabsLoaded = tabs.isViewLoaded
        let navigationHeight = navigation.navigationBarHeight
        let tabHeight = tabs.tabBarHeight
        XCTAssertEqual(navigation.isViewLoaded, navigationLoaded)
        XCTAssertEqual(tabs.isViewLoaded, tabsLoaded)
        if !navigationLoaded { XCTAssertEqual(navigationHeight, 0) }
        if !tabsLoaded { XCTAssertEqual(tabHeight, 0) }
    }

    @MainActor
    func testNavigationHeightFollowsContainerVisibility() {
        let page = UIViewController()
        let navigation = UINavigationController(rootViewController: page)
        navigation.loadViewIfNeeded()
        navigation.view.layoutIfNeeded()
        XCTAssertEqual(page.navigationBarHeight, navigation.navigationBar.bounds.height)
        XCTAssertEqual(navigation.navigationBarHeight, page.navigationBarHeight)

        navigation.setNavigationBarHidden(true, animated: false)
        XCTAssertEqual(page.navigationBarHeight, 0)
        XCTAssertEqual(navigation.navigationBarHeight, 0)
    }

    @MainActor
    func testTabBarHeightFromNestedPageAndContainer() {
        let page = UIViewController()
        let tabs = UITabBarController()
        tabs.viewControllers = [UINavigationController(rootViewController: page)]
        tabs.loadViewIfNeeded()
        tabs.view.layoutIfNeeded()
        XCTAssertEqual(page.tabBarHeight, tabs.tabBar.bounds.height)
        XCTAssertEqual(tabs.tabBarHeight, page.tabBarHeight)

        #if compiler(>=6.0)
        if #available(iOS 18.0, *) {
            tabs.isTabBarHidden = true
            XCTAssertEqual(page.tabBarHeight, 0)
            tabs.isTabBarHidden = false
        }
        #endif
        tabs.tabBar.isHidden = true
        XCTAssertEqual(page.tabBarHeight, 0)
        XCTAssertEqual(tabs.tabBarHeight, 0)
    }
}
