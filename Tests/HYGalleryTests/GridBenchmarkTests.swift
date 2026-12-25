#if DEBUG && canImport(HYUIGridView)
    import UIKit
    import XCTest
    @testable import HYGallery

    @MainActor
    final class GridBenchmarkTests: XCTestCase {
        func testGridDemoAndBenchmarkResize() throws {
            for page: UIViewController in [GridGallery(), GridBenchmarkGallery()] {
                page.loadViewIfNeeded()
                for width: CGFloat in [1024, 320, 700] {
                    page.view.frame = CGRect(x: 0, y: 0, width: width, height: 480)
                    page.view.layoutIfNeeded()
                    for child in page.view.subviews
                    where child.accessibilityIdentifier?.hasPrefix("grid.") == true {
                        XCTAssertTrue(page.view.bounds.contains(child.frame))
                        XCTAssertGreaterThan(child.bounds.height, 0)
                    }
                }
                if page is GridGallery {
                    let grid = try XCTUnwrap(
                        page.view.subviews.first { $0.accessibilityIdentifier == "grid.gallery" })
                    let mode = try XCTUnwrap(
                        page.view.subviews.compactMap { $0 as? UISegmentedControl }.first)
                    mode.selectedSegmentIndex = 2
                    mode.sendActions(for: .valueChanged)
                    grid.layoutIfNeeded()
                    XCTAssertFalse(grid.subviews.isEmpty)
                    #if canImport(HYUIListView)
                        let toggle = try XCTUnwrap(page.navigationItem.rightBarButtonItem)
                        let action = try XCTUnwrap(toggle.action)
                        let list = try XCTUnwrap(
                            page.view.subviews.first {
                                $0.accessibilityIdentifier == "grid.list"
                            })
                        UIApplication.shared.sendAction(
                            action, to: toggle.target, from: toggle, for: nil)
                        XCTAssertTrue(grid.isHidden)
                        XCTAssertFalse(list.isHidden)
                        UIApplication.shared.sendAction(
                            action, to: toggle.target, from: toggle, for: nil)
                        XCTAssertFalse(grid.isHidden)
                        XCTAssertTrue(list.isHidden)
                    #endif
                }
            }
        }

        func testSameViewportAndWorkload() async throws {
            let scene = try XCTUnwrap(
                UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            let page = UIViewController()
            await showForTesting(page, in: window)
            defer { window.isHidden = true }
            let host = UIView(frame: CGRect(x: 0, y: 0, width: 360, height: 540))
            page.view.addSubview(host)
            let benchmark = GridBenchmark()
            // 首轮预热，随后交替顺序，避免把框架初始化全部计给第一个容器。
            for round in 0...4 {
                for grid in [round.isMultiple(of: 2), !round.isMultiple(of: 2)] {
                    let result = await benchmark.run(in: host, useGrid: grid)
                    XCTAssertEqual(result.mismatches, 0, result.name)
                    XCTAssertGreaterThan(result.bound, 700)
                    XCTAssertLessThan(result.created, 150)
                    print(
                        "GRID PERF \(round) \(result.summary.replacingOccurrences(of: "\n", with: " "))"
                    )
                }
            }
        }
    }
#endif
