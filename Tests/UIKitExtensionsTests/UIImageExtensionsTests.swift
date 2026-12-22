import UIKit
import UIKitExtensions
import XCTest

final class UIImageExtensionsTests: XCTestCase {
    func testRenderingModesKeepOriginalPixels() throws {
        let icon = try makeIcon([64, 0, 0, 64])
        let template = icon.templateImage()
        let original = template.originalImage()

        XCTAssertEqual(template.renderingMode, .alwaysTemplate)
        XCTAssertEqual(original.renderingMode, .alwaysOriginal)
        XCTAssertEqual(try rgba(original), [64, 0, 0, 64])
    }

    func testTintCombinesColorAndImageAlpha() throws {
        let icon = try makeIcon([255, 0, 0, 255, 128, 0, 0, 128, 0, 0, 0, 0])
        let tinted = icon.templateImage().tinted(with: UIColor.blue.withAlphaComponent(0.5))

        XCTAssertEqual(tinted.renderingMode, .alwaysOriginal)
        let pixels = try rgba(tinted)
        let expected = [0, 0, 128, 128, 0, 0, 64, 64, 0, 0, 0, 0]
        XCTAssertEqual(pixels.count, expected.count)
        for (actual, value) in zip(pixels, expected) {
            XCTAssertEqual(Int(actual), value, accuracy: 1)
        }
    }

    func testNormalizationPreservesColorsAndRelativeCoverage() throws {
        let icon = try makeIcon([0, 0, 0, 0, 0, 40, 0, 40, 80, 0, 0, 80])
        let normalized = icon.normalizedAlpha()

        XCTAssertEqual(try rgba(normalized), [0, 0, 0, 0, 0, 128, 0, 128, 255, 0, 0, 255])
        XCTAssertEqual(try rgba(icon), [0, 0, 0, 0, 0, 40, 0, 40, 80, 0, 0, 80])
        XCTAssertTrue(normalized.normalizedAlpha() === normalized)
    }

    func testNormalizationKeepsImageMetadata() throws {
        let icon = try makeIcon([0, 0, 60, 60, 0, 0, 0, 0], scale: 2, orientation: .rightMirrored)
            .templateImage()
        let normalized = icon.normalizedAlpha()

        XCTAssertEqual(normalized.scale, 2)
        XCTAssertEqual(normalized.imageOrientation, .rightMirrored)
        XCTAssertEqual(normalized.size, icon.size)
        XCTAssertEqual(normalized.renderingMode, .alwaysTemplate)
        XCTAssertEqual(try rgba(normalized), [0, 0, 255, 255, 0, 0, 0, 0])
    }

    func testNormalizationSkipsTransparentOpaqueAndUnsupportedImages() throws {
        let transparent = try makeIcon([0, 0, 0, 0])
        let opaque = try makeIcon([255, 0, 0, 255, 0, 0, 70, 70])
        let symbol = try XCTUnwrap(UIImage(systemName: "star"))
        let animation = try XCTUnwrap(UIImage.animatedImage(with: [transparent, transparent], duration: 1))
        for image in [transparent, opaque, symbol, animation, UIImage()] {
            XCTAssertTrue(image.normalizedAlpha() === image)
        }
    }

    // 使用单行预乘 RGBA 数据，避免依赖资源文件、屏幕倍率和设备外观。
    private let format = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue

    private func makeIcon(
        _ bytes: [UInt8], scale: CGFloat = 1, orientation: UIImage.Orientation = .up
    ) throws -> UIImage {
        let provider = try XCTUnwrap(CGDataProvider(data: Data(bytes) as CFData))
        let bitmap = try XCTUnwrap(CGImage(
            width: bytes.count / 4, height: 1, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: bytes.count, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: format), provider: provider, decode: nil,
            shouldInterpolate: false, intent: .defaultIntent
        ))
        return UIImage(cgImage: bitmap, scale: scale, orientation: orientation)
    }

    private func rgba(_ image: UIImage) throws -> [UInt8] {
        let bitmap = try XCTUnwrap(image.cgImage)
        let context = try XCTUnwrap(CGContext(
            data: nil, width: bitmap.width, height: 1, bitsPerComponent: 8,
            bytesPerRow: bitmap.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: format
        ))
        context.setBlendMode(.copy)
        context.draw(bitmap, in: CGRect(x: 0, y: 0, width: bitmap.width, height: 1))
        return try withExtendedLifetime(context) {
            let data = try XCTUnwrap(context.data)
            return Array(UnsafeRawBufferPointer(start: data, count: bitmap.width * 4))
        }
    }
}
