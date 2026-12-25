#if DEBUG && canImport(TransitionKit) && canImport(HYUIListView)
    import HYUIDesign
    import TransitionKit
    import UIKitExtensions
    import UIKit
    import XCTest
    @testable import HYGallery

    @MainActor
    final class TransitionDemoTests: XCTestCase {
        func testCombinedPodsKeepRectangleCenterReadableAndWritable() {
            var rect = CGRect(x: 20, y: 40, width: 60, height: 80)
            XCTAssertEqual(rect.center, CGPoint(x: 50, y: 80))
            rect.center = .zero
            XCTAssertEqual(rect.origin, CGPoint(x: -30, y: -40))
        }

        func testOrbitCanScrubPauseAndReset() async throws {
            let page = OrbitTransitionGallery()
            let context = HYDesignContext(localization: .init("zh-Hans"))
            page.view.hyDesignContext = context
            let window = try await present(page)
            defer { window.isHidden = true }
            let launch = try XCTUnwrap(find("orbit.launch", in: page.view) as? UIButton)
            let timeline = try XCTUnwrap(find("orbit.timeline", in: page.view) as? UISlider)
            XCTAssertNotNil(launch.configuration?.image)
            timeline.value = 0.49
            timeline.sendActions(for: .valueChanged)
            capture(page, name: "Orbit")
            context.update { $0.localization = .init("en"); $0.fontScale = 1.25 }
            XCTAssertEqual(launch.accessibilityLabel, "Resume flight")
            XCTAssertEqual(page.title, "Orbit Messenger")
            XCTAssertEqual(timeline.value, 0.49)
            context.update { $0.localization = .init("zh-Hans") }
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
            let page = RecordTransitionGallery()
            let context = HYDesignContext(localization: .init("zh-Hans"))
            page.view.hyDesignContext = context
            let window = try await present(page)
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
            context.update { $0.localization = .init("ar") }
            page.view.layoutIfNeeded()
            XCTAssertEqual(page.view.semanticContentAttribute, .forceRightToLeft)
            XCTAssertEqual(close.accessibilityLabel, "طي")
            XCTAssertTrue(firstCover === sleeve.image)
            XCTAssertFalse(play.superview?.isHidden ?? true)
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

        func testRefreshListLoadsBeforePresentationAndLaysOutEqualButtons() async throws {
            let page = RefreshListGallery()
            // 缩放转场在页面入栈前就会访问目标视图。
            page.loadViewIfNeeded()
            let window = try await present(page)
            defer { window.isHidden = true }
            let refresh = try XCTUnwrap(find("list.refresh.reload", in: page.view) as? UIButton)
            let more = try XCTUnwrap(find("list.refresh.more", in: page.view) as? UIButton)
            XCTAssertGreaterThan(refresh.bounds.width, 0)
            XCTAssertEqual(refresh.bounds.width, more.bounds.width, accuracy: 0.5)
            let list = try XCTUnwrap(find("list.refresh", in: page.view))
            XCTAssertGreaterThan(list.bounds.height, 0)
            for direction: UISemanticContentAttribute in [.forceLeftToRight, .forceRightToLeft] {
                page.view.semanticContentAttribute = direction
                page.view.setNeedsLayout()
                page.view.layoutIfNeeded()
                XCTAssertEqual(refresh.frame.minX < more.frame.minX, direction == .forceLeftToRight)
                XCTAssertFalse(refresh.frame.intersects(more.frame))
                XCTAssertLessThanOrEqual(more.frame.maxY, list.frame.minY)
            }
        }

        func testReorderInheritsWindowAndKeepsMode() async throws {
            let page = ReorderListGallery()
            let context = HYDesignContext(localization: .init("en"))
            let window = try await present(page, context: context)
            defer { window.isHidden = true }
            let mode = try XCTUnwrap(find("list.reorder.mode", in: page.view) as? UISegmentedControl)
            XCTAssertEqual(page.title, "Drag to reorder")
            XCTAssertEqual(mode.titleForSegment(at: 1), "Some")
            let first = try XCTUnwrap(find("list.reorder.row.0", in: page.view))
            XCTAssertEqual(first.accessibilityCustomActions?.last?.name, "Move down")
            mode.selectedSegmentIndex = 2
            mode.sendActions(for: .valueChanged)
            context.update { $0.localization = .init("ar"); $0.appearance = .dark }
            page.view.layoutIfNeeded()
            XCTAssertEqual(mode.selectedSegmentIndex, 2)
            XCTAssertEqual(mode.titleForSegment(at: 2), "الكل")
            XCTAssertEqual(page.view.overrideUserInterfaceStyle, .dark)
            XCTAssertEqual(page.view.semanticContentAttribute, .forceRightToLeft)
        }

        func testTripKeepsDestinationOnLanguageChange() async throws {
            let page = TransitionListGallery()
            let context = HYDesignContext(localization: .init("en"))
            let window = try await present(page, context: context)
            defer { window.isHidden = true }
            let row = try XCTUnwrap(find("trip.row.0", in: page.view) as? UIButton)
            let summary = try XCTUnwrap(find("trip.summary", in: page.view) as? UILabel)
            row.sendActions(for: .primaryActionTriggered)
            XCTAssertEqual(summary.text, "Lakeside Park · Stop 1")
            let original = summary.font.pointSize
            context.update { $0.localization = .init("zh-Hans"); $0.fontScale = 1.6 }
            XCTAssertEqual(summary.text, "湖滨公园 · 第 1 站")
            XCTAssertGreaterThan(summary.font.pointSize, original)
        }

        func testManualTransitionKeepsProgressWhenChangingLanguage() async throws {
            let page = TransitionGallery()
            let context = HYDesignContext(localization: .init("zh-Hans"))
            let window = try await present(page, context: context)
            defer { window.isHidden = true }
            let scene = try XCTUnwrap(find("scenePicker", in: page.view) as? UISegmentedControl)
            let slider = try XCTUnwrap(find("transitionProgress", in: page.view) as? UISlider)
            let status = try XCTUnwrap(find("transitionStatus", in: page.view) as? UILabel)
            scene.selectedSegmentIndex = 3
            scene.sendActions(for: .valueChanged)
            slider.value = 0.37
            slider.sendActions(for: .valueChanged)
            context.update { $0.localization = .init("en"); $0.fontScale = 1.25 }
            page.view.layoutIfNeeded()
            XCTAssertEqual(scene.selectedSegmentIndex, 3)
            XCTAssertEqual(slider.value, 0.37)
            XCTAssertEqual(slider.accessibilityLabel, "Animation progress")
            XCTAssertEqual(status.text, "Progress 37%")
        }

        private func present(
            _ page: UIViewController, context: HYDesignContext? = nil
        ) async throws -> UIWindow {
            let scene = try XCTUnwrap(
                UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            context?.attach(to: window)
            await showForTesting(UINavigationController(rootViewController: page), in: window)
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
