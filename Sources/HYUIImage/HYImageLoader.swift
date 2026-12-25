import ImageIO
import UIKit

/// 同一地址的不同渲染尺寸有独立缓存。maximumPixelSize 为零时保留原始分辨率。
public struct HYImageRequest: Hashable, Sendable {
    /// 支持本地文件和 URLSession 可读地址。
    public let url: URL
    /// 最长边像素上限。传入实际展示尺寸可避免列表为缩略图解码原图。
    public let maximumPixelSize: Int
    /// 允许内置解码器读取小型动图。大图保留首帧，可注入流式解码器。
    public let allowsAnimation: Bool

    public init(url: URL, maximumPixelSize: Int = 0, allowsAnimation: Bool = true) {
        self.url = url
        self.maximumPixelSize = max(0, maximumPixelSize)
        self.allowsAnimation = allowsAnimation
    }
}

/// 业务可提供鉴权、专用缓存或自定义解码器。任务取消后应尽快停止后台工作。
public protocol HYImageLoading: Sendable {
    func image(for request: HYImageRequest) async throws -> UIImage
}

/// 默认加载器。相同请求合并，最后一个订阅者取消后才取消共享工作。
public actor HYImageLoader: HYImageLoading {
    /// 默认的进程内缓存。不同账号可使用独立实例，隔离 URLSession 和内存缓存。
    public static let shared = HYImageLoader()

    private struct Flight {
        let id = UUID()
        let task: Task<UIImage, Error>
        var subscribers: [UUID: CheckedContinuation<UIImage, Error>] = [:]
    }

    private final class Key: NSObject {
        let request: HYImageRequest
        init(_ request: HYImageRequest) { self.request = request }
        override var hash: Int { request.hashValue }
        override func isEqual(_ object: Any?) -> Bool {
            (object as? Key)?.request == request
        }
    }

    private let session: URLSession
    private let cache = NSCache<Key, UIImage>()
    private var flights: [HYImageRequest: Flight] = [:]

    /// memoryLimit 为字节数，设为零关闭解码缓存。网络缓存由 session 管理。
    public init(session: URLSession = .shared, memoryLimit: Int = 48 * 1024 * 1024) {
        self.session = session
        cache.totalCostLimit = max(0, memoryLimit)
    }

    /// 清除已解码图片。正在执行的请求继续完成。
    public func clearCache() { cache.removeAllObjects() }

    public func image(for request: HYImageRequest) async throws -> UIImage {
        try Task.checkCancellation()
        // 同一路径的本地文件可能被编辑器覆盖，不做跨请求内存缓存。
        if !request.url.isFileURL, let image = cache.object(forKey: Key(request)) {
            return image
        }
        let subscriber = UUID()
        let image: UIImage = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if flights[request] == nil { start(request) }
                flights[request]?.subscribers[subscriber] = continuation
            }
        } onCancel: {
            Task { await self.cancel(request, subscriber: subscriber) }
        }
        // 完成和取消可能同时排入 actor。即使完成先取出订阅，也不要向已取消的调用者交付。
        try Task.checkCancellation()
        return image
    }

    private func start(_ request: HYImageRequest) {
        let task = Task.detached(priority: .userInitiated) { [session] in
            let data: Data
            if request.url.isFileURL {
                data = try Data(contentsOf: request.url, options: .mappedIfSafe)
            } else {
                let (body, response) = try await session.data(from: request.url)
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    throw URLError(.badServerResponse)
                }
                data = body
            }
            try Task.checkCancellation()
            return try Self.decode(data, request: request)
        }
        let flight = Flight(task: task)
        flights[request] = flight
        let id = flight.id
        Task {
            let result = await task.result
            guard flights[request]?.id == id, let finished = flights.removeValue(forKey: request)
            else { return }
            if case .success(let image) = result, !request.url.isFileURL, cache.totalCostLimit > 0 {
                let frames = image.images ?? [image]
                var seen = Set<ObjectIdentifier>()
                let cost = frames.reduce(0) { total, frame in
                    guard let cg = frame.cgImage, seen.insert(ObjectIdentifier(cg)).inserted else {
                        return total
                    }
                    return total + cg.bytesPerRow * cg.height
                }
                if cost <= cache.totalCostLimit {
                    cache.setObject(image, forKey: Key(request), cost: cost)
                }
            }
            for client in finished.subscribers.values { client.resume(with: result) }
        }
    }

    private func cancel(_ request: HYImageRequest, subscriber: UUID) {
        guard let client = flights[request]?.subscribers.removeValue(forKey: subscriber) else {
            return
        }
        if flights[request]?.subscribers.isEmpty == true {
            flights.removeValue(forKey: request)?.task.cancel()
        }
        client.resume(throwing: CancellationError())
    }

    private static func decode(_ data: Data, request: HYImageRequest) throws -> UIImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let meta = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = meta[kCGImagePropertyPixelWidth] as? Int,
            let height = meta[kCGImagePropertyPixelHeight] as? Int
        else {
            throw URLError(.cannotDecodeContentData)
        }
        let limit =
            request.maximumPixelSize > 0
            ? min(request.maximumPixelSize, max(width, height)) : max(width, height)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: limit,
        ]
        let count = CGImageSourceGetCount(source)
        // 不把多页文档当作动画。限制解码后帧总量，避免一次性展开过多位图。
        let animated =
            request.allowsAnimation && count > 1 && count <= 120
            && (meta[kCGImagePropertyGIFDictionary] != nil
                || meta[kCGImagePropertyWebPDictionary] != nil)
        var frames: [UIImage] = []
        var delays: [TimeInterval] = []
        var cost = 0
        for index in 0..<(animated ? count : 1) {
            try Task.checkCancellation()
            guard
                let frame = CGImageSourceCreateThumbnailAtIndex(
                    source, index, options as CFDictionary)
            else {
                throw URLError(.cannotDecodeContentData)
            }
            let image = UIImage(cgImage: frame)
            cost += frame.bytesPerRow * frame.height
            if !animated || cost > 24 * 1024 * 1024 { return frames.first ?? image }
            let info = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = info?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let webP = info?[kCGImagePropertyWebPDictionary] as? [CFString: Any]
            let delay =
                (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
                ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double)
                ?? (webP?[kCGImagePropertyWebPDelayTime] as? Double) ?? 0.1
            delays.append(delay.isFinite && delay >= 0.02 ? min(delay, 3600) : 0.1)
            frames.append(image)
        }
        // UIImage 等时播放每一个数组元素。按原时长重复引用位图，不复制像素。
        // 以至少 10 ms 为时间粒度，长动画最多分配约 600 个引用。
        let duration = delays.reduce(0, +)
        let step = max(0.01, duration / 600)
        var timeline: [UIImage] = []
        for (frame, delay) in zip(frames, delays) {
            let repeats = max(1, Int((delay / step).rounded()))
            timeline.append(contentsOf: repeatElement(frame, count: repeats))
        }
        guard let result = UIImage.animatedImage(with: timeline, duration: duration) else {
            throw URLError(.cannotDecodeContentData)
        }
        return result
    }
}
