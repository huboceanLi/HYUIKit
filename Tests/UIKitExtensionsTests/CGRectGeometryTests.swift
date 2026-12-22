import CoreGraphics
import UIKitExtensions
import XCTest

final class CGRectGeometryTests: XCTestCase {
    func testOriginAndSizeCanChangeIndependently() {
        var rect = CGRect.zero
        rect.originX = -8
        rect.originY = 6
        rect.signedWidth = 32
        rect.signedHeight = 12
        XCTAssertEqual(rect, CGRect(x: -8, y: 6, width: 32, height: 12))
        XCTAssertEqual(rect.originX, -8)
        XCTAssertEqual(rect.originY, 6)
        XCTAssertEqual(rect.signedWidth, 32)
        XCTAssertEqual(rect.signedHeight, 12)
        XCTAssertEqual(rect.width, 32)
        XCTAssertEqual(rect.height, 12)
    }

    func testEdgesMoveWithoutResizing() {
        var rect = CGRect(x: 4, y: 8, width: 24, height: 16)
        rect.right = 40
        rect.bottom = 30
        XCTAssertEqual(rect.left, 16)
        XCTAssertEqual(rect.top, 14)
        rect.left = -6
        rect.top = 10
        XCTAssertEqual(rect.right, 18)
        XCTAssertEqual(rect.bottom, 26)
        XCTAssertEqual(rect.size, CGSize(width: 24, height: 16))
    }

    func testCenterKeepsFractionalCoordinates() {
        var rect = CGRect(x: 0, y: 0, width: 11, height: 9)
        XCTAssertEqual(rect.center, CGPoint(x: 5.5, y: 4.5))
        rect.centerX = 8
        XCTAssertEqual(rect.centerY, 4.5)
        rect.centerY = -2
        XCTAssertEqual(rect.centerX, 8)
        XCTAssertEqual(rect.origin, CGPoint(x: 2.5, y: -6.5))
        rect.center = .zero
        XCTAssertEqual(rect, CGRect(x: -5.5, y: -4.5, width: 11, height: 9))
    }

    func testMovingReversedEdgesKeepsSignedDimensions() {
        var rect = CGRect(x: 16, y: 20, width: -12, height: -8)
        rect.left = 2
        rect.top = 6
        XCTAssertEqual(rect.origin, CGPoint(x: 14, y: 14))
        rect.right = 20
        rect.bottom = 40
        XCTAssertEqual(rect.left, 8)
        XCTAssertEqual(rect.top, 32)
        rect.center = CGPoint(x: 10, y: 20)
        XCTAssertEqual(rect.origin, CGPoint(x: 16, y: 24))
        XCTAssertEqual(rect.signedWidth, -12)
        XCTAssertEqual(rect.signedHeight, -8)
    }

    func testReplacingOnlyChangesSuppliedComponents() {
        let rect = CGRect(x: 2, y: 6, width: 40, height: 24)
        let row = rect.replacing(y: 0, height: 16)
        XCTAssertEqual(row, CGRect(x: 2, y: 0, width: 40, height: 16))
        XCTAssertEqual(row.replacing(x: 4, width: 0), CGRect(x: 4, y: 0, width: 0, height: 16))
        XCTAssertEqual(rect.replacing(), rect)
        XCTAssertEqual(rect, CGRect(x: 2, y: 6, width: 40, height: 24))
    }
}
