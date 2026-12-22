import UIKit
import HYUIDesign
import XCTest
@_spi(HYMedia) @testable import HYUIImageEditor

final class ImageEditorTests: XCTestCase {
    private func sample() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 120, height: 80), format: format).image { renderer in
            UIColor.red.setFill()
            renderer.fill(CGRect(x: 0, y: 0, width: 60, height: 80))
            UIColor.blue.setFill()
            renderer.fill(CGRect(x: 60, y: 0, width: 60, height: 80))
        }
    }

    func testRotationMirrorAndMarksFollowCrop() {
        var state = EditorState()
        state.crop = CGRect(x: 0.25, y: 0, width: 0.75, height: 0.5)
        state.marks = [EditorMark(points: [CGPoint(x: 0.75, y: 0.25)], color: .white, width: 0.1)]
        let original = state
        state.rotate()
        XCTAssertEqual(state.crop, CGRect(x: 0, y: 0, width: 0.5, height: 0.75))
        XCTAssertEqual(state.marks[0].points[0], CGPoint(x: 0.25, y: 0.25))
        state.mirror()
        XCTAssertEqual(state.marks[0].points[0].x, 0.75)
        state.mirror()
        for _ in 0..<3 { state.rotate() }
        XCTAssertEqual(original, state)
    }

    func testLockedRatioAndMinimumHandle() {
        var state = EditorState()
        let size = CGSize(width: 600, height: 400)
        state.setRatio(1, in: size)
        XCTAssertEqual(state.crop.width * size.width, state.crop.height * size.height, accuracy: 0.01)
        let rect = mediaCropResizedFrame(CGRect(x: 10, y: 10, width: 140, height: 140),
            handle: .bottomRight, translation: CGPoint(x: -125, y: -90), aspectRatio: 1)
        XCTAssertEqual(rect.width, rect.height)
        XCTAssertGreaterThanOrEqual(rect.width, mediaCropMinimumFrameSide)
    }

    func testUndoRedoAndIndependentDrafts() {
        var draft = HYImageEditor.Draft()
        XCTAssertFalse(draft.isEdited)
        var history = EditorHistory(draft.state)
        draft.state.adjust(.contrast, to: 4)
        XCTAssertEqual(draft.state.values[.contrast], 1)
        history.commit(draft.state)
        history.undo()
        XCTAssertEqual(history.current, EditorState())
        history.redo()
        XCTAssertEqual(history.current, draft.state)
        history.undo()
        draft.state.adjust(.contrast, to: 0)
        draft.state.mirror()
        history.commit(draft.state)
        XCTAssertFalse(history.canRedo)
        XCTAssertTrue(draft.isEdited)
        XCTAssertFalse(HYImageEditor.Draft().isEdited)
    }

    func testRenderOrientationCropAndSizeLimit() throws {
        let image = sample()
        let renderer = try XCTUnwrap(EditorRenderer(image: image, limit: 60))
        var state = EditorState()
        XCTAssertTrue(renderer.render(state, preview: false) === image)
        state.rotate()
        let rotated = try XCTUnwrap(renderer.render(state, preview: false))
        XCTAssertEqual(rotated.size, CGSize(width: 40, height: 60))
        state.setRatio(1, in: state.size(for: renderer.size))
        let cropped = try XCTUnwrap(renderer.render(state, preview: false))
        XCTAssertEqual(cropped.size, CGSize(width: 60, height: 60))
        let source = UIImage(cgImage: try XCTUnwrap(image.cgImage), scale: 2, orientation: .rightMirrored)
        XCTAssertEqual(EditorRenderer(image: source, limit: 2048)?.size, CGSize(width: 80, height: 120))
    }

    func testAllAdjustmentFiltersCanRenderWithAnnotations() throws {
        let renderer = try XCTUnwrap(EditorRenderer(image: sample(), limit: 2048))
        var state = EditorState()
        for key in EditorToolKey.adjustmentToolsKeys { state.adjust(key, to: 0.3) }
        state.marks = [
            EditorMark(points: [.zero, CGPoint(x: 1, y: 1)], color: .white, width: 0.2, brush: .blur),
            EditorMark(points: [.zero, CGPoint(x: 0.8, y: 1)], color: .red, width: 0.1, brush: .neon),
            EditorMark(points: [.zero, CGPoint(x: 1, y: 1)], color: .yellow, width: 0.04, brush: .arrow),
            EditorMark(points: [CGPoint(x: 0.4, y: 0.6)], color: .white, width: 0.1, text: "HY")
        ]
        XCTAssertNotNil(renderer.render(state, preview: true))
        XCTAssertNotNil(renderer.render(state, preview: false))
    }

    func testPerspectiveCoversOutputAndPreservesDimensions() throws {
        let renderer = try XCTUnwrap(EditorRenderer(image: sample(), limit: 2048))
        let size = renderer.size
        let original = EditorAlignment().corners(in: size)
        XCTAssertEqual(original, [.zero, CGPoint(x: 120, y: 0), CGPoint(x: 120, y: 80), CGPoint(x: 0, y: 80)])
        var state = EditorState()
        state.alignment = EditorAlignment(angle: -31, vertical: 30, horizontal: -30)
        let corners = state.alignment.corners(in: size)
        for i in corners.indices {
            let a = corners[i], b = corners[(i + 1) % corners.count]
            for p in original {
                let cross = (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
                XCTAssertGreaterThanOrEqual(cross, -0.001)
            }
        }
        XCTAssertEqual(try XCTUnwrap(renderer.render(state, preview: false)).size, size)
    }

    @MainActor
    func testToolConfirmationAndCancellation() throws {
        let renderer = try XCTUnwrap(EditorRenderer(image: sample(), limit: 4096))
        let page = EditorController(renderer: renderer, draft: .init(), source: HYDesignContext())
        page.loadViewIfNeeded()
        let bar = try XCTUnwrap(page.view.subviews.compactMap { $0 as? MediaToolbar }.first)
        let canvas = try XCTUnwrap(page.view.subviews.compactMap { $0 as? EditorCanvas }.first)
        XCTAssertEqual(canvas.mode, .overview)
        bar.onTool?(.crop)
        XCTAssertEqual(canvas.mode, .crop)
        var state = canvas.state
        state.rotate()
        canvas.onCommit?(state)
        bar.onClose?()
        XCTAssertEqual(canvas.state, EditorState())
        bar.onTool?(.adjust)
        XCTAssertEqual(canvas.mode, .adjust)
        state = canvas.state
        state.adjust(.tint, to: 0.5)
        canvas.onCommit?(state)
        bar.onDone?()
        XCTAssertEqual(canvas.mode, .overview)
        bar.onTool?(.paint)
        XCTAssertEqual(canvas.mode, .draw)
        bar.onClose?()
        XCTAssertEqual(canvas.state, state)
    }

    @MainActor
    func testContextAndResizingKeepDraft() throws {
        let source = HYDesignContext()
        var draft = HYImageEditor.Draft()
        draft.state.mirror()
        let renderer = try XCTUnwrap(EditorRenderer(image: sample(), limit: 4096))
        let page = EditorController(renderer: renderer, draft: draft, source: source)
        page.loadViewIfNeeded()
        let canvas = try XCTUnwrap(page.view.subviews.compactMap { $0 as? EditorCanvas }.first)
        source.update { $0.localization = HYLocalization("ar") }
        for size in [CGSize(width: 320, height: 600), CGSize(width: 760, height: 330)] {
            page.view.frame = CGRect(origin: .zero, size: size)
            page.view.setNeedsLayout()
            page.view.layoutIfNeeded()
            XCTAssertEqual(canvas.state, draft.state)
            XCTAssertTrue(canvas.translatesAutoresizingMaskIntoConstraints)
            XCTAssertGreaterThan(canvas.bounds.width, 0)
            XCTAssertGreaterThan(canvas.bounds.height, 0)
        }
        XCTAssertEqual(page.view.semanticContentAttribute, .forceRightToLeft)
    }

    @MainActor
    func testUnavailableAndRepeatedDismissal() {
        var calls = 0
        HYImageEditor.show(sample(), from: UIViewController()) { result in
            calls += 1
            guard case .unavailable = result else { return XCTFail("Expected unavailable") }
        }
        XCTAssertEqual(calls, 1)
        let stack = EditorNavigation()
        stack.completion = { result in
            calls += 1
            guard case .cancelled = result else { return XCTFail("Expected cancellation") }
        }
        stack.viewDidDisappear(false)
        stack.viewDidDisappear(false)
        XCTAssertEqual(calls, 2)
    }
}
