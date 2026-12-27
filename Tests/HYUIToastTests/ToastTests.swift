import XCTest
import UIKit
@testable import HYUIToast

final class ToastTests: XCTestCase {
    @MainActor
    private func cards(in host: UIView) -> [ToastCard] {
        host.subviews.flatMap { $0.subviews.compactMap { $0 as? ToastCard } }
    }

    @MainActor
    func testAdaptiveHeightBelongsToEachRequest() throws {
        let first = UIView()
        let other = UIView()
        defer {
            HYToast.hide(in: first)
            HYToast.hide(in: other)
        }
        HYToast.show("ខ្ញុំ", in: first, duration: 0, adjustsLineHeightForContent: false)
        HYToast.show("ខ្ញុំ", in: other, duration: 0)
        let firstCard = try XCTUnwrap(cards(in: first).first)
        let otherCard = try XCTUnwrap(cards(in: other).first)
        XCTAssertFalse(try XCTUnwrap(firstCard.subviews.compactMap { $0 as? HYAdaptiveLabel }.first).adjustsLineHeightForContent)
        XCTAssertTrue(try XCTUnwrap(otherCard.subviews.compactMap { $0 as? HYAdaptiveLabel }.first).adjustsLineHeightForContent)
    }

    @MainActor
    func testContextUpdatesVisibleCardInPlace() throws {
        let context = HYDesignContext()
        let host = UIView()
        defer { HYToast.hide(in: host) }
        host.hyDesignContext = context
        HYToast.show("成功", in: host, duration: 0, action: .init("关闭") {})
        let card = try XCTUnwrap(cards(in: host).first)
        let message = try XCTUnwrap(card.subviews.compactMap { $0 as? UILabel }.first)
        let size = message.font.pointSize
        context.update {
            $0.fontScale = 1.5
            $0.localization = .init("ar", strings: ["成功": "نجاح", "关闭": "إغلاق"])
        }
        XCTAssertTrue(cards(in: host).first === card)
        XCTAssertEqual(card.semanticContentAttribute, .forceRightToLeft)
        XCTAssertEqual(message.text, "نجاح")
        XCTAssertGreaterThan(message.font.pointSize, size)
        XCTAssertEqual(card.subviews.compactMap { $0 as? UIButton }.first?.currentTitle, "إغلاق")
        host.hyDesignContext = HYDesignContext(localization: .init("en", strings: ["成功": "Success"]))
        XCTAssertEqual(message.text, "Success")
    }

    @MainActor
    func testDefaultCardStyleAndSpacing() throws {
        let design = try HYDesign.defaults()
        XCTAssertEqual(design.palette["toastTint"]?.light, "#D9212121")
        XCTAssertEqual(design.palette["toastTint"]?.dark, "#33FFFFFF")
        XCTAssertEqual(design.palette["toastText"]?.light, "#FFFFFF")
        XCTAssertEqual(design.palette["toastText"]?.dark, "#FFFFFF")

        let host = UIView()
        defer { HYToast.hide(in: host) }
        let icon = UIView()
        HYToast.show("已移除", in: host, design: design, icon: .custom { icon }, action: .init("撤销") {})
        let card = try XCTUnwrap(cards(in: host).first)
        card.semanticContentAttribute = .forceLeftToRight
        card.frame = CGRect(x: 0, y: 0, width: 320, height: card.measure().height(320))
        card.layoutIfNeeded()
        let text = try XCTUnwrap(card.subviews.compactMap { $0 as? UILabel }.first)
        let button = try XCTUnwrap(card.subviews.compactMap { $0 as? UIButton }.first)
        XCTAssertEqual(text.frame.height, 48)
        XCTAssertEqual(icon.frame, CGRect(x: 12, y: 12, width: 24, height: 24))
        XCTAssertEqual(text.frame.minX - icon.frame.maxX, 8)
        XCTAssertEqual(text.font, UIFont.systemFont(ofSize: 14, weight: .regular))
        XCTAssertFalse(text.adjustsFontForContentSizeCategory)
        XCTAssertEqual(text.lineBreakMode, .byWordWrapping)
        let title = try XCTUnwrap(button.titleLabel)
        XCTAssertEqual(title.font, UIFont.systemFont(ofSize: 15, weight: .regular))
        XCTAssertFalse(title.adjustsFontForContentSizeCategory)
        if card.traitCollection.preferredContentSizeCategory.isAccessibilityCategory {
            XCTAssertEqual(button.frame.minY, text.frame.maxY)
        } else {
            XCTAssertEqual(card.bounds.height, 48)
            XCTAssertEqual(button.frame.minX - text.frame.maxX, 8)
            XCTAssertEqual(card.bounds.width - button.frame.maxX, 12)
        }
    }

    @MainActor
    func testCircularCornersWithDefaultAndCustomRadius() throws {
        let host = UIView()
        defer { HYToast.hide(in: host) }
        let base = try HYDesign.defaults()
        HYToast.success("保存成功", in: host, design: base)
        let card = try XCTUnwrap(cards(in: host).first)
        XCTAssertTrue(card.clipsToBounds)
        XCTAssertEqual(card.layer.cornerCurve, .circular)
        XCTAssertEqual(card.layer.cornerRadius, 20)

        let custom = try base.applying(overrides: Data(#"{"components":{"toast":{"cornerRadius":8}}}"#.utf8))
        HYToast.show("自定义圆角", in: host, design: custom, policy: .replace)
        let replacement = try XCTUnwrap(cards(in: host).first)
        XCTAssertEqual(replacement.layer.cornerCurve, .circular)
        XCTAssertEqual(replacement.layer.cornerRadius, 8)
    }

    /// 分离同一文案在两个容器中的生命周期。等待中的重复消息也只入队一次。
    @MainActor
    func testQueueIsolationAndCleanup() throws {
        let first = UIView(), second = UIView()
        let data = Data(#"{"components":{"toast":{"maxCount":1}}}"#.utf8)
        let design = try HYDesign.load(overrides: data)
        for text in ["第一条", "第二条", "第二条", "第三条"] {
            HYToast.show(text, in: first, design: design)
        }
        HYToast.success("第一条", in: second)
        XCTAssertEqual(cards(in: first).map { $0.request.message }, ["第一条"])
        cards(in: first).first?.onDismiss?()
        XCTAssertEqual(cards(in: first).map { $0.request.message }, ["第二条"])
        cards(in: first).first?.onDismiss?()
        XCTAssertEqual(cards(in: first).map { $0.request.message }, ["第三条"])
        HYToast.hide(in: first)
        XCTAssertTrue(first.subviews.isEmpty)
        XCTAssertEqual(cards(in: second).count, 1)
        HYToast.hide(in: second)
    }

    /// 旧提示的延迟回调不应移除替换后的提示。点击操作时允许回调重入。
    @MainActor
    func testReplacementAndActionAreSingleShot() throws {
        let host = UIView()
        HYToast.show("旧消息", in: host)
        let old = try XCTUnwrap(cards(in: host).first)
        let staleCallback = old.onDismiss
        var count = 0
        HYToast.show("已删除", in: host, duration: 0, icon: .success, policy: .replace,
                     action: .init("撤销") { [weak host] in
            count += 1
            if let host { HYToast.show("已恢复", in: host, policy: .replace) }
        })
        staleCallback?()
        let card = try XCTUnwrap(cards(in: host).first)
        XCTAssertEqual(card.request.message, "已删除")
        card.present()
        let button = try XCTUnwrap(card.subviews.compactMap { $0 as? UIButton }.first)
        button.sendActions(for: .touchUpInside)
        button.sendActions(for: .touchUpInside)
        XCTAssertEqual(count, 1)
        XCTAssertEqual(cards(in: host).map { $0.request.message }, ["已恢复"])
        HYToast.hide(in: host)
    }

    /// 空白请求不打断当前显示，普通字符串调用和图文调用共享默认队列。
    @MainActor
    func testCompatibleCalls() {
        let host = UIView()
        HYToast.show("已保存", in: host)
        HYToast.warning("即将过期", in: host)
        HYToast.show("  ", in: host, policy: .replace)
        XCTAssertEqual(cards(in: host).count, 2)
        HYToast.hide(in: host)
        XCTAssertTrue(host.subviews.isEmpty)
    }
}
