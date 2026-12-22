#if DEBUG && canImport(TransitionKit) && canImport(HYUIListView)
    import UIKit
    import XCTest
    @testable import HYGallery

    @MainActor
    final class TransitionDemoTests: XCTestCase {
        func testOrbitCanScrubPauseAndReset() throws {
            let page = OrbitTransitionGallery(context: .shared)
            let window = try present(page)
            defer { window.isHidden = true }
            let launch = try XCTUnwrap(find("orbit.launch", in: page.view) as? UIButton)
            let timeline = try XCTUnwrap(find("orbit.timeline", in: page.view) as? UISlider)
            XCTAssertNotNil(launch.configuration?.image)
            timeline.value = 0.49
            timeline.sendActions(for: .valueChanged)
            capture(page, name: "Orbit")
            XCTAssertEqual(launch.accessibilityLabel, "继续飞行")
            if !UIAccessibility.isReduceMotionEnabled {
                launch.sendActions(for: .touchUpInside)
                XCTAssertEqual(launch.accessibilityLabel, "暂停")
                launch.sendActions(for: .touchUpInside)
                XCTAssertEqual(launch.accessibilityLabel, "继续飞行")
            }
            timeline.value = 0.84
            timeline.sendActions(for: .valueChanged)
            capture(page, name: "Starburst")
            timeline.value = 1
            timeline.sendActions(for: .valueChanged)
            XCTAssertEqual(launch.accessibilityLabel, "再次发射")
            let reset = try XCTUnwrap(page.navigationItem.rightBarButtonItem)
            UIApplication.shared.sendAction(
                try XCTUnwrap(reset.action), to: reset.target, from: reset, for: nil)
            XCTAssertEqual(timeline.value, 0)
            XCTAssertEqual(launch.accessibilityLabel, "发射纸飞机")
        }

        func testRecordOpensPausesAndReturnsToList() async throws {
            let page = RecordTransitionGallery(context: .shared)
            let window = try present(page)
            defer { window.isHidden = true }
            let play = try XCTUnwrap(find("records.play", in: page.view) as? UIButton)
            let close = try XCTUnwrap(find("records.close", in: page.view) as? UIButton)
            let row = try XCTUnwrap(find("records.row.0", in: page.view) as? UIButton)
            XCTAssertTrue(play.superview?.isHidden == true)
            row.sendActions(for: .primaryActionTriggered)
            XCTAssertTrue(play.superview?.isHidden == false)
            if !UIAccessibility.isReduceMotionEnabled {
                XCTAssertEqual(play.accessibilityLabel, "暂停")
                play.sendActions(for: .touchUpInside)
                XCTAssertEqual(play.accessibilityLabel, "播放")
                play.sendActions(for: .touchUpInside)
                XCTAssertEqual(play.accessibilityLabel, "暂停")
            }
            let sleeve = try XCTUnwrap(find("records.sleeve", in: page.view) as? UIImageView)
            for _ in 0..<40 {
                if sleeve.layer.animation(forKey: "position") == nil { break }
                try await Task.sleep(nanoseconds: 50_000_000)
            }
            XCTAssertGreaterThan(sleeve.bounds.width, 100)
            let firstCover = sleeve.image
            capture(page, name: "Vinyl")
            close.sendActions(for: .touchUpInside)
            for _ in 0..<40 where play.superview?.isHidden == false {
                try await Task.sleep(nanoseconds: 50_000_000)
            }
            XCTAssertTrue(play.superview?.isHidden == true)
            let next = try XCTUnwrap(find("records.row.1", in: page.view) as? UIButton)
            next.sendActions(for: .primaryActionTriggered)
            XCTAssertFalse(sleeve.image === firstCover)
            XCTAssertTrue(play.superview?.isHidden == false)
        }

        private func present(_ page: UIViewController) throws -> UIWindow {
            let scene = try XCTUnwrap(
                UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            window.rootViewController = UINavigationController(rootViewController: page)
            window.isHidden = false
            window.layoutIfNeeded()
            page.view.layoutIfNeeded()
            return window
        }

        private func find(_ identifier: String, in view: UIView) -> UIView? {
            if view.accessibilityIdentifier == identifier { return view }
            for subview in view.subviews {
                if let match = find(identifier, in: subview) { return match }
            }
            return nil
        }

        private func capture(_ page: UIViewController, name: String) {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(bounds: page.view.bounds, format: format).image {
                _ in
                page.view.drawHierarchy(in: page.view.bounds, afterScreenUpdates: true)
            }
            let attachment = XCTAttachment(image: image)
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
#endif
