#if HY_TABBAR_PRIVATE_LENS && !targetEnvironment(macCatalyst)
import UIKit

/// 仅供显式启用私有接口的构建使用。类和方法签名可能随系统变化，任何不匹配都回退到公开材质。
/// 系统负责玻璃折射和抬起，图标裁切和镜片的位置始终由 HYTabBarLensView 控制。
@MainActor
final class HYTabBarNativeLens {
    let view: UIView
    private let liftedContent = UIView()
    private let punchout = UIView()
    private static let liftName = "setLifted:animated:alongsideAnimations:completion:"
    private var raised = false

    init?(in container: UIView, background: UIView) {
        guard #available(iOS 26, *), let type = NSClassFromString("_UILiquidLensView") as? UIView.Type else {
            return nil
        }
        let signatures: [(String, [String])] = [
            ("initWithRestingBackground:", ["@"]),
            ("setLiftedContainerView:", ["@"]), ("setLiftedContentView:", ["@"]),
            ("setOverridePunchoutView:", ["@"]), ("setRestingBackgroundColor:", ["@"]),
            ("setLiftedContentMode:", ["iq"]), ("setStyle:", ["iq"]),
            ("setWarpsContentBelow:", ["B"]), (Self.liftName, ["B", "B", "@?", "@?"])
        ]
        guard signatures.allSatisfy({ Self.matches(type, name: $0.0, arguments: $0.1) }),
              let warpMethod = class_getInstanceMethod(type, NSSelectorFromString("setWarpsContentBelow:")),
              let object = type as AnyObject as? NSObjectProtocol,
              let allocated = object.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue() as? NSObjectProtocol,
              let lens = allocated.perform(NSSelectorFromString("initWithRestingBackground:"),
                                           with: UIView())?.takeRetainedValue() as? UIView else { return nil }
        view = lens
        view.isUserInteractionEnabled = false
        liftedContent.isUserInteractionEnabled = false
        // 避免系统开孔直接改变普通图标的透明度。两种渲染路径共用同一个反向遮罩。
        punchout.isHidden = true
        container.addSubview(punchout)
        container.addSubview(liftedContent)
        container.addSubview(view)
        view.perform(NSSelectorFromString("setLiftedContainerView:"), with: background)
        view.perform(NSSelectorFromString("setLiftedContentView:"), with: liftedContent)
        view.perform(NSSelectorFromString("setOverridePunchoutView:"), with: punchout)
        view.perform(NSSelectorFromString("setRestingBackgroundColor:"), with: UIColor.clear)
        setMode("setLiftedContentMode:")
        setMode("setStyle:")
        // iPadOS 26 上关闭下层折射，保留浮起效果。
        let warp: Bool
        if #available(iOS 27, *) { warp = true } else { warp = container.traitCollection.userInterfaceIdiom != .pad }
        let selector = NSSelectorFromString("setWarpsContentBelow:")
        typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
        unsafeBitCast(method_getImplementation(warpMethod), to: Setter.self)(view, selector, warp)
    }

    private static func matches(_ type: AnyClass, name: String, arguments: [String]) -> Bool {
        guard let method = class_getInstanceMethod(type, NSSelectorFromString(name)),
              method_getNumberOfArguments(method) == UInt32(arguments.count + 2) else { return false }
        let result = method_copyReturnType(method)
        defer { free(result) }
        guard String(cString: result).hasPrefix(name.hasPrefix("init") ? "@" : "v") else { return false }
        for (index, allowed) in arguments.enumerated() {
            guard let pointer = method_copyArgumentType(method, UInt32(index + 2)) else { return false }
            defer { free(pointer) }
            let encoding = String(cString: pointer)
            if allowed == "@?" {
                guard encoding.hasPrefix("@?") else { return false }
            } else {
                guard let first = encoding.first, allowed.contains(first), !encoding.hasPrefix("@?") else { return false }
            }
        }
        return true
    }

    private func setMode(_ name: String) {
        let selector = NSSelectorFromString(name)
        guard let method = class_getInstanceMethod(type(of: view), selector),
              let encoding = method_copyArgumentType(method, 2) else { return }
        defer { free(encoding) }
        if String(cString: encoding).hasPrefix("i") {
            typealias Setter = @convention(c) (AnyObject, Selector, Int32) -> Void
            unsafeBitCast(method_getImplementation(method), to: Setter.self)(view, selector, 1)
        } else {
            typealias Setter = @convention(c) (AnyObject, Selector, Int) -> Void
            unsafeBitCast(method_getImplementation(method), to: Setter.self)(view, selector, 1)
        }
    }

    func update(frame: CGRect, raised: Bool, animated: Bool) {
        liftedContent.frame = view.superview?.bounds ?? .zero
        view.bounds.size = frame.size
        view.center = CGPoint(x: frame.midX, y: frame.midY)
        guard self.raised != raised else { return }
        self.raised = raised
        let selector = NSSelectorFromString(Self.liftName)
        typealias Block = @convention(block) () -> Void
        typealias Lift = @convention(c) (AnyObject, Selector, Bool, Bool, Block?, Block?) -> Void
        guard let implementation = view.method(for: selector) else { return }
        unsafeBitCast(implementation, to: Lift.self)(view, selector, raised, animated, nil, nil)
    }

    func remove() {
        view.removeFromSuperview()
        liftedContent.removeFromSuperview()
        punchout.removeFromSuperview()
    }
}
#endif
