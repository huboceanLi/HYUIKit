import HYUIPager
import Testing
import UIKit

@MainActor
struct PagerTests {
    private func page(_ id: Int) -> HYPage<Int> {
        HYPage(id: id, title: String(id), makeView: { UIView() })
    }

    @Test("视图与控制器混排，按需创建，翻页和离开只触发一次可见性通知")
    func lifetime() {
        let pager = HYPager<Int>()
        var child: UIViewController?
        var events: [String] = []
        pager.onWillDisplay = { id, _ in events.append("+\(id)") }
        pager.onDidEndDisplaying = { id, _ in events.append("-\(id)") }
        pager.apply([
            page(0),
            HYPage(
                id: 1, title: "1",
                makeController: {
                    let controller = UIViewController()
                    child = controller
                    return controller
                }), page(2),
        ])
        pager.view.frame = CGRect(x: 0, y: 0, width: 340, height: 480)
        pager.view.layoutIfNeeded()
        pager.beginAppearanceTransition(true, animated: false)
        pager.endAppearanceTransition()
        #expect(child == nil)
        pager.select(id: 1, animated: false)
        #expect(child?.parent === pager)
        pager.select(id: 1, animated: false)
        pager.select(id: 2, animated: false)
        #expect(child?.parent === pager)
        #expect(child?.view.superview == nil)
        pager.cacheLimit = 1
        #expect(child?.parent == nil)
        pager.beginAppearanceTransition(false, animated: false)
        pager.endAppearanceTransition()
        #expect(events == ["+0", "-0", "+1", "-1", "+2", "-2"])
    }

    @Test("提交重复 ID、无效目标时保持原状态，同一 ID 调换顺序保留控制器")
    func identity() {
        let pager = HYPager<Int>()
        let child = UIViewController()
        let host = HYPage(id: 3, title: "3", makeController: { child })
        pager.apply([page(1), page(2), host], selecting: 3)
        pager.view.frame = CGRect(x: 0, y: 0, width: 420, height: 640)
        pager.view.layoutIfNeeded()
        #expect(child.parent === pager)
        #expect(!pager.apply([page(1), page(1)]))
        #expect(!pager.apply([page(1)], selecting: 2))
        #expect(!pager.select(id: 42))
        #expect(pager.selectedID == 3)
        pager.apply([host, page(2)])
        pager.view.layoutIfNeeded()
        #expect(child.parent === pager)
        #expect(child.view.frame.minX == 0)
        pager.apply([])
        #expect(child.parent == nil)
        #expect(pager.selectedID == nil)
    }

    @Test("约束宿主缩放时保留当前 RTL 页，可替换和恢复自定义指示器")
    func resizing() {
        let pager = HYPager<Int>()
        let indicator = UIView(frame: CGRect(x: 0, y: 0, width: 14, height: 5))
        pager.indicatorView = indicator
        let child = UIViewController()
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 480))
        let root: UIView = pager.view
        root.semanticContentAttribute = .forceRightToLeft
        root.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            root.topAnchor.constraint(equalTo: host.topAnchor),
            root.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        pager.apply([.init(id: 0, title: "0", makeController: { child }), page(1)])
        for width: CGFloat in [300, 720, 220] {
            host.frame.size.width = width
            host.layoutIfNeeded()
            root.layoutIfNeeded()
            #expect(root.frame == host.bounds)
            #expect(child.view.frame.minX == width)
            #expect(indicator.frame.height == 5)
            #expect(pager.selectedID == 0)
        }
        pager.indicatorView = nil
        #expect(indicator.superview == nil)
    }

    @Test("横向交互只创建跨越的两页，减速后提交选择")
    func scrolling() throws {
        let pager = HYPager<Int>()
        var completed: [Int] = []
        var positions: [CGFloat] = []
        var loaded: [Int] = []
        pager.onProgress = { positions.append($0) }
        pager.onSelectionChange = { completed.append($0) }
        pager.apply(
            (0..<20).map { id in
                HYPage(
                    id: id, title: String(id),
                    makeView: {
                        loaded.append(id)
                        return UIView()
                    })
            })
        pager.view.frame = CGRect(x: 0, y: 0, width: 320, height: 480)
        pager.view.layoutIfNeeded()
        let scroll = try #require(
            pager.view.subviews.compactMap { $0 as? UIScrollView }.first(where: {
                $0.isPagingEnabled
            }))
        scroll.contentOffset.x = 160
        #expect(positions.last == 0.5)
        #expect(completed.isEmpty)
        scroll.contentOffset.x = 320
        scroll.delegate?.scrollViewDidEndDecelerating?(scroll)
        #expect(loaded == [0, 1])
        #expect(completed == [1])
    }
}
