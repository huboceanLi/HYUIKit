import UIKit
import XCTest

extension XCTestCase {
    /// 等 UIKit 确认页面已经展示，再操作或关闭窗口。页面上的循环动画不参与等待。
    @MainActor
    func showForTesting(_ page: UIViewController, in window: UIWindow, asKey: Bool = false) async {
        let appeared = expectation(description: "测试窗口完成首次展示")
        let host = TestWindowHost()
        host.onAppear = { appeared.fulfill() }
        host.addChild(page)
        host.view.addSubview(page.view)
        page.didMove(toParent: host)
        window.rootViewController = host
        if asKey {
            window.makeKeyAndVisible()
        } else {
            window.isHidden = false
        }
        await fulfillment(of: [appeared], timeout: 3)
    }
}

private final class TestWindowHost: UIViewController {
    var onAppear: (() -> Void)?

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        children.first?.view.frame = view.bounds
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        onAppear?()
        onAppear = nil
    }
}
