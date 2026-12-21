import Foundation
import CoreGraphics
import XCTest
import HYUICore
import HYUIDesign

final class DesignTests: XCTestCase {
    /// 验证项目增量配置保留相邻字段，且越界值与拼错的固定键会导致加载失败。
    func testOnlySpecifiedFieldsChange() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("HYUIConfig.json")
        try ##"{"components":{"alert":{"buttonLayout":"vertical"}}}"##.write(to: file, atomically: true, encoding: .utf8)
        let design = try HYDesign.load(from: dir)
        XCTAssertEqual(design.components.alert.buttonLayout, .vertical)
        XCTAssertEqual(design.components.alert.actions.height, 48)
        XCTAssertEqual(try HYDesign.defaults().components.alert.buttonLayout, .automatic)
        for invalid in [##"{"components":{"alert":{"maxHeightRatio":2}}}"##, ##"{"components":{"toast":{"maxCount":0}}}"##, ##"{"bogus":4}"##] {
            try invalid.write(to: file, atomically: true, encoding: .utf8)
            XCTAssertThrowsError(try HYDesign.load(from: dir))
        }
    }

    /// 只替换浅色值后，语义角色应立即得到新值，深色和其他提示配置继续继承。
    func testSemanticColorAndIncrementalOverride() throws {
        let data = Data(##"{"colors":{"Brand_1":{"light":"#212121"}},"components":{"toast":{"duration":2}}}"##.utf8)
        let patched = try HYDesign.load(overrides: data)
        let base = try HYDesign.defaults()
        XCTAssertEqual(patched.palette["primary"]?.dark, base.palette["primary"]?.dark)
        XCTAssertEqual(patched.palette["primary"]?.light, "#212121")
        XCTAssertEqual(patched.components.toast.duration, 2)
        XCTAssertEqual(patched.components.toast.maxCount, base.components.toast.maxCount)
        XCTAssertNotEqual(patched.palette["primary"]?.light, base.palette["primary"]?.light)
    }

    /// 从不同资源目录加载两套示例主题，检查配置和颜色映射互不污染。
    func testThemeIsolation() throws {
        let base = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let a = try HYDesign.load(from: base.appendingPathComponent("Example/Design/Amber"))
        let b = try HYDesign.load(from: base.appendingPathComponent("Example/Design/Forest"))
        XCTAssertEqual(a.components.alert.buttonLayout, .horizontal)
        XCTAssertEqual(b.components.alert.buttonLayout, .vertical)
        XCTAssertEqual(a.palette["primary"]?.light, a.palette["Brand_1"]?.light)
        XCTAssertEqual(a.palette["primary"]?.light, "#A0440B")
        XCTAssertEqual(b.palette["primary"]?.light, "#23673E")
        XCTAssertNotEqual(a.palette["primary"]?.light, b.palette["primary"]?.light)
    }

    /// 模拟快速连点、失败重试和重复关闭，验证提交和结束回调各自的进入条件。
    func testActionIsSingleFlight() {
        var state = HYActionState()
        XCTAssertTrue(state.begin())
        XCTAssertFalse(state.begin())
        state.retry()
        XCTAssertTrue(state.begin())
        XCTAssertTrue(state.close())
        state.retry()
        XCTAssertFalse(state.begin())
        XCTAssertFalse(state.close())
        XCTAssertTrue(state.finish())
        XCTAssertFalse(state.finish())
    }

    /// 外屏横放仍按紧凑宽度排版，内屏展开后才按常规窗口的方向选择单列或双列。
    func testAdaptiveColumns() {
        let wide = CGRect(x: 0, y: 0, width: 860, height: 640)
        let tall = CGRect(x: 0, y: 0, width: 640, height: 860)
        let outer = HYViewport(bounds: wide, available: wide, regularWidth: false)
        XCTAssertEqual(outer.style, .compact)
        XCTAssertFalse(outer.supportsColumns)
        XCTAssertTrue(HYViewport(bounds: wide, available: wide, regularWidth: true).supportsColumns)
        let keyboard = CGRect(x: 0, y: 0, width: 640, height: 380)
        let typing = HYViewport(bounds: tall, available: keyboard, regularWidth: true)
        XCTAssertEqual(typing.style, .regularPortrait)
        XCTAssertEqual(typing.frame, keyboard)
        XCTAssertFalse(typing.supportsColumns)
    }

    /// 半折叠状态保留一个连续区域。折痕失活后，重新计算会恢复整个可用范围。
    func testActiveReservedRegions() {
        let bounds = CGRect(x: 0, y: 0, width: 860, height: 640)
        let book = CGRect(x: 420, y: 0, width: 20, height: 640)
        let camera = CGRect(x: 0, y: 0, width: 30, height: 18)
        let vertical = HYViewport(bounds: bounds, available: bounds, regularWidth: true, reserved: [book, camera])
        XCTAssertLessThanOrEqual(vertical.frame.width, 420)
        XCTAssertTrue(vertical.frame.intersection(camera).isEmpty)
        XCTAssertTrue(vertical.frame.intersection(book).isEmpty)
        XCTAssertFalse(vertical.supportsColumns)
        let fold = CGRect(x: 0, y: 310, width: 860, height: 20)
        let bottom = HYViewport(bounds: bounds, available: bounds, regularWidth: true, reserved: [fold], preferBottom: true)
        XCTAssertEqual(bottom.frame.minY, fold.maxY)
        XCTAssertEqual(HYViewport(bounds: bounds, available: bounds, regularWidth: true).frame, bounds)
    }
}
