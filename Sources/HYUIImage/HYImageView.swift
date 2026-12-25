import HYUIDesign
import UIKit

/// 支持直接赋图、异步请求和复用的图片容器。根据业务生命周期手动暂停动图，离窗时自动暂停。
public final class HYImageView: UIView {
    /// 展示图片的视图。可在初始化时传入自定义 UIImageView 子类。
    public let imageView: UIImageView
    /// 直接赋值会取消旧请求，读取返回完整动图或当前占位图。
    public var image: UIImage? {
        get { displayed }
        set {
            cancelLoading()
            display(newValue)
        }
    }
    /// 失败时没有配置此图则保留占位图。
    public var failureImage: UIImage?
    /// 加载器可在应用、页面或单个视图之间共享。替换时取消该视图的在途请求。
    public var loader: any HYImageLoading = HYImageLoader.shared {
        didSet { cancelLoading() }
    }
    /// 成功后淡入时长，默认不开启动画。减弱动态效果时自动跳过。
    public var fadeDuration: TimeInterval = 0
    /// 仅通知当前请求的成功或失败。取消和已过期的结果均不通知。
    public var onResult: ((Result<UIImage, Error>) -> Void)?
    /// 当前尚未结束的请求。
    public private(set) var currentRequest: HYImageRequest?

    private var task: Task<Void, Never>?
    private var displayed: UIImage?
    private var wantsPlayback = true

    public init(imageView suppliedView: UIImageView? = nil) {
        let imageView = suppliedView ?? UIImageView()
        self.imageView = imageView
        super.init(frame: .zero)
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        addSubview(imageView)
        hyDesignSource().bind(self, key: "HYImage") { view, snapshot, _ in
            view.imageView.tintColor = snapshot.design.color(.primary)
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(updatePlayback),
            name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    deinit { task?.cancel() }

    /// 普通网络或本地 URL。传 nil 清空在途请求并显示占位图。
    public func setImage(url: URL?, placeholder: UIImage? = nil) {
        guard let url else {
            image = placeholder
            return
        }
        setImage(.init(url: url), placeholder: placeholder)
    }

    /// 对同一在途请求重复绑定不会重启任务。自定义尺寸通过 request 指定。
    public func setImage(_ request: HYImageRequest, placeholder: UIImage? = nil) {
        guard request != currentRequest else { return }
        cancelLoading()
        currentRequest = request
        display(placeholder)
        task = Task { [weak self, loader] in
            let result: Result<UIImage, Error>
            do {
                result = .success(try await loader.image(for: request))
            } catch {
                result = .failure(error)
            }
            // 即使加载器忽略取消，A → B → A 时旧任务也不能提交。
            guard let self, !Task.isCancelled else { return }
            self.task = nil
            self.currentRequest = nil
            switch result {
            case .success(let image):
                if self.fadeDuration.isFinite, self.fadeDuration > 0, self.window != nil,
                    UIView.areAnimationsEnabled, !UIAccessibility.isReduceMotionEnabled
                {
                    let fade = CATransition()
                    fade.type = .fade
                    fade.duration = self.fadeDuration
                    self.imageView.layer.add(fade, forKey: "HYImage.fade")
                }
                self.display(image)
            case .failure:
                if let failure = self.failureImage { self.display(failure) }
            }
            self.onResult?(result)
        }
    }

    /// 取消请求，保留当前图像。
    public func cancelLoading() {
        imageView.layer.removeAnimation(forKey: "HYImage.fade")
        task?.cancel()
        task = nil
        currentRequest = nil
    }

    /// 清理上一行的任务、图片和回调，保留加载器与展示样式。
    public func prepareForReuse() {
        cancelLoading()
        onResult = nil
        wantsPlayback = true
        display(nil)
    }

    /// 允许动图在挂入窗口后播放。
    public func startAnimating() {
        wantsPlayback = true
        updatePlayback()
    }
    /// 列表预加载范围内的不可见行可以主动暂停。
    public func stopAnimating() {
        wantsPlayback = false
        updatePlayback()
    }

    private func display(_ image: UIImage?) {
        displayed = image
        updatePlayback()
        invalidateIntrinsicContentSize()
    }

    @objc private func updatePlayback() {
        let play =
            wantsPlayback && window != nil && !isHidden && !UIAccessibility.isReduceMotionEnabled
        imageView.image = play ? displayed : (displayed?.images?.first ?? displayed)
    }

    public override var isHidden: Bool {
        didSet { if oldValue != isHidden { updatePlayback() } }
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        updatePlayback()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        imageView.frame = bounds
    }

    public override var intrinsicContentSize: CGSize { displayed?.size ?? .zero }
    public override func sizeThatFits(_ size: CGSize) -> CGSize {
        let source = intrinsicContentSize
        guard source.width > 0, source.height > 0 else { return .zero }
        let scale = max(0, min(1, size.width / source.width, size.height / source.height))
        return CGSize(width: source.width * scale, height: source.height * scale)
    }
}
