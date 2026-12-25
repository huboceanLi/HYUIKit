import HYUIImage
import UIKit
import XCTest

/// 故意忽略任务取消，模拟迟到的第三方回调。测试主动控制开始和完成顺序。
private actor ControlledLoader: HYImageLoading {
    private var pending: [CheckedContinuation<UIImage, Never>] = []
    private var started: CheckedContinuation<Void, Never>?

    func image(for request: HYImageRequest) async throws -> UIImage {
        await withCheckedContinuation { continuation in
            pending.append(continuation)
            started?.resume()
            started = nil
        }
    }

    func waitForRequest() async {
        if pending.isEmpty {
            await withCheckedContinuation { started = $0 }
        }
    }

    func complete(_ image: UIImage) {
        pending.removeFirst().resume(returning: image)
    }
}

@MainActor
final class ImageRequestTests: XCTestCase {
    func testLateCompletionAfterReuseCannotReplaceImage() async {
        let loader = ControlledLoader()
        let view = HYImageView()
        view.loader = loader
        let request = HYImageRequest(url: URL(fileURLWithPath: "/image"))
        let replacement = UIImage()
        view.setImage(request)
        await loader.waitForRequest()
        view.prepareForReuse()
        view.image = replacement
        await loader.complete(UIImage())
        let current = expectation(description: "第二次请求完成")
        var completions = 0
        view.onResult = { _ in
            completions += 1
            current.fulfill()
        }
        view.setImage(request, placeholder: replacement)
        view.setImage(request)
        await loader.waitForRequest()
        XCTAssertTrue(view.image === replacement)
        let finalImage = UIImage()
        await loader.complete(finalImage)
        await fulfillment(of: [current], timeout: 2)
        XCTAssertEqual(completions, 1)
        XCTAssertTrue(view.image === finalImage)
        XCTAssertNil(view.currentRequest)
    }

    func testLocalThumbnailIsDownsampledWithoutChangingAspectRatio() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 160, height: 80))
        let data = renderer.pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 160, height: 80))
        }
        try data.write(to: url)
        let image = try await HYImageLoader.shared.image(for: .init(url: url, maximumPixelSize: 40))
        XCTAssertEqual(image.size, CGSize(width: 40, height: 20))
    }
}
