import UIKit
#if HY_TOAST_LOTTIE && canImport(Lottie)
    import Lottie
#endif

/// 内置动画由 Toast 独立交付。单装其他组件时无需附带动画文件。
@MainActor
enum ToastIcon {
    private static let resources: Bundle? = {
        for host in [Bundle(for: ToastCard.self), Bundle.main] {
            if let url = host.url(forResource: "HYUIToastResources", withExtension: "bundle"),
               let bundle = Bundle(url: url) { return bundle }
        }
        return nil
    }()

    static func make(_ icon: HYToast.Icon) -> UIView {
        switch icon {
        case .success: return animation("HYToastSuccess", in: resources, fallback: "checkmark.circle")
        case .error: return animation("HYToastError", in: resources, fallback: "xmark.circle")
        case .warning: return animation("HYToastWarning", in: resources, fallback: "exclamationmark.triangle")
        case .image(let value):
            let view = image(value)
            view.contentMode = .scaleAspectFill
            view.clipsToBounds = true
            view.layer.cornerRadius = 2
            return view
        case .lottie(let name, let bundle): return animation(name, in: bundle, fallback: "info.circle")
        case .custom(let create): return create()
        }
    }

    private static func image(_ value: UIImage?) -> UIImageView {
        let view = UIImageView(image: value)
        view.contentMode = .scaleAspectFit
        view.tintColor = .white
        return view
    }

    private static func animation(_ name: String, in bundle: Bundle?, fallback: String) -> UIView {
        #if HY_TOAST_LOTTIE && canImport(Lottie)
            guard let bundle, let animation = LottieAnimation.named(name, bundle: bundle) else {
                return image(UIImage(systemName: fallback))
            }
            let view = LottieAnimationView(animation: animation)
            view.contentMode = .scaleAspectFit
            view.animationSpeed = 1.2
            view.loopMode = .playOnce
            return view
        #else
            return image(UIImage(systemName: fallback))
        #endif
    }

    static func start(_ view: UIView?, animated: Bool) {
        #if HY_TOAST_LOTTIE && canImport(Lottie)
            guard let view = view as? LottieAnimationView else { return }
            if animated { view.play() } else { view.currentProgress = 1 }
        #endif
    }
}
