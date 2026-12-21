import Foundation
import HYAsyncDisplayKit
import HYUIKitRuntimeUtils
import UIKit

/// 生成列表滚动条使用的可拉伸圆形图片。
///
/// Telegram 原实现来自 `Display/GenerateImage.swift`。这里仅保留 `HYListViewProtocol`
/// 使用的圆形版本，避免为一个三像素滚动条引入整个旧 `HYDisplay` 图形工具集。
///
/// 使用示例：
/// ```swift
/// let image = hyListViewGenerateStretchableFilledCircleImage(diameter: 3.0, color: .gray)
/// ```
///
/// - Parameters:
///   - diameter: 圆形图片直径。
///   - color: 圆形填充颜色。
/// - Returns: 可以横向和纵向拉伸的圆形图片；尺寸无效时返回 `nil`。
func hyListViewGenerateStretchableFilledCircleImage(diameter: CGFloat, color: UIColor?) -> UIImage?
{
    guard diameter > 0.0 else {
        return nil
    }

    let format = UIGraphicsImageRendererFormat.default()
    format.opaque = false
    let renderer = UIGraphicsImageRenderer(
        size: CGSize(width: diameter, height: diameter), format: format)
    let image = renderer.image { context in
        let bounds = CGRect(origin: .zero, size: CGSize(width: diameter, height: diameter))
        context.cgContext.clear(bounds)
        context.cgContext.setFillColor((color ?? .clear).cgColor)
        context.cgContext.fillEllipse(in: bounds)
    }

    let integerRadius = Int(diameter / 2.0)
    let integerDiameter = Int(diameter)
    let cap: Int
    if integerDiameter == 3 {
        cap = 1
    } else if integerDiameter == 2 {
        cap = 3
    } else if integerRadius == 1 {
        cap = 2
    } else {
        cap = integerRadius
    }
    return image.stretchableImage(withLeftCapWidth: cap, topCapHeight: cap)
}

/// 在 UIKit 原始坐标系中生成一张列表内部使用的小图片。
///
/// Telegram 的重排手柄使用 `Display.generateImage(rotatedContext:)` 绘制。本方法只保留
/// 该调用需要的能力，绘制闭包收到图片尺寸和 UIKit 已配置好的图形上下文。
///
/// 使用示例：
/// ```swift
/// let image = hyListViewGenerateImage(size: CGSize(width: 30.0, height: 45.0)) { size, context in
///     context.fill(CGRect(origin: .zero, size: size))
/// }
/// ```
///
/// - Parameters:
///   - size: 输出图片的点尺寸。
///   - drawing: 执行实际绘制的闭包。
/// - Returns: 绘制完成的图片；尺寸无效时返回 `nil`。
func hyListViewGenerateImage(
    size: CGSize,
    drawing: (_ size: CGSize, _ context: CGContext) -> Void
) -> UIImage? {
    guard size.width > 0.0, size.height > 0.0 else {
        return nil
    }

    let format = UIGraphicsImageRendererFormat.default()
    format.opaque = false
    let renderer = UIGraphicsImageRenderer(size: size, format: format)
    return renderer.image { rendererContext in
        drawing(size, rendererContext.cgContext)
    }
}

/// 创建与 Telegram `Display` 一致的弹簧基础动画。
///
/// 使用示例：
/// ```swift
/// let animation = hyListViewMakeSpringAnimation("position.y", duration: 0.3)
/// ```
///
/// - Parameters:
///   - keyPath: Core Animation 动画属性路径。
///   - duration: 动画时长，单位为秒。
/// - Returns: 已配置弹簧时间函数的基础动画。
func hyListViewMakeSpringAnimation(_ keyPath: String, duration: Double) -> CABasicAnimation {
    return makeSpringAnimationImpl(keyPath, duration)
}

/// 创建带初速度和阻尼参数的弹簧动画。
///
/// - Parameters:
///   - keyPath: Core Animation 动画属性路径。
///   - initialVelocity: 弹簧初速度。
///   - damping: 弹簧阻尼。
/// - Returns: 配置完成的弹簧动画。
func hyListViewMakeSpringBounceAnimation(
    _ keyPath: String,
    initialVelocity: CGFloat,
    damping: CGFloat
) -> CASpringAnimation {
    return makeSpringBounceAnimationImpl(keyPath, initialVelocity, damping)
}

/// 计算 Telegram 弹簧动画在指定进度处的归一化值。
///
/// - Parameters:
///   - animation: 需要采样的基础动画。
///   - progress: 从 `0` 到 `1` 的动画进度。
/// - Returns: 当前进度对应的动画值。
func hyListViewSpringAnimationValue(
    animation: CABasicAnimation,
    progress: CGFloat
) -> CGFloat {
    return springAnimationValueAtImpl(animation, progress)
}

/// HYListViewProtocol 条目在 VoiceOver 获得焦点时接收通知的协议。
protocol HYListViewAccessibilityFocusableNode: AnyObject {
    /// 通知节点中的无障碍元素已经获得焦点。
    ///
    /// 使用示例：由 `HYListViewItemNode` 的 UIKit 无障碍回调自动调用。
    func accessibilityElementDidBecomeFocused()
}

/// 当前屏幕一个物理像素对应的点数，用于滚动速度取整。
let hyListViewScreenPixel = 1.0 / UIScreen.main.scale

/// 将点值向下对齐到当前屏幕物理像素。
///
/// 使用示例：`let value = hyListViewFloorToScreenPixels(offset)`。
///
/// - Parameter value: 需要对齐的点值。
/// - Returns: 不大于输入值的物理像素边界。
func hyListViewFloorToScreenPixels(_ value: CGFloat) -> CGFloat {
    floor(value * UIScreen.main.scale) / UIScreen.main.scale
}

/// 将点值向上对齐到当前屏幕物理像素。
///
/// 使用示例：`let value = hyListViewCeilToScreenPixels(offset)`。
///
/// - Parameter value: 需要对齐的点值。
/// - Returns: 不小于输入值的物理像素边界。
func hyListViewCeilToScreenPixels(_ value: CGFloat) -> CGFloat {
    ceil(value * UIScreen.main.scale) / UIScreen.main.scale
}

/// 求三次贝塞尔曲线在指定横坐标处的纵坐标。
///
/// 使用示例：`let progress = hyListViewBezierPoint(0.42, 0, 0.58, 1, 0.5)`。
///
/// - Parameters:
///   - x1: 第一个控制点横坐标。
///   - y1: 第一个控制点纵坐标。
///   - x2: 第二个控制点横坐标。
///   - y2: 第二个控制点纵坐标。
///   - x: 需要求值的横坐标。
/// - Returns: 曲线对应的纵坐标。
func hyListViewBezierPoint(
    _ x1: CGFloat,
    _ y1: CGFloat,
    _ x2: CGFloat,
    _ y2: CGFloat,
    _ x: CGFloat
) -> CGFloat {
    /// 计算三次贝塞尔多项式的一次系数。
    func coefficientA(_ first: CGFloat, _ second: CGFloat) -> CGFloat {
        1 - 3 * second + 3 * first
    }

    /// 计算三次贝塞尔多项式的二次系数。
    func coefficientB(_ first: CGFloat, _ second: CGFloat) -> CGFloat {
        3 * second - 6 * first
    }

    /// 计算三次贝塞尔多项式的三次系数。
    func coefficientC(_ first: CGFloat) -> CGFloat {
        3 * first
    }

    /// 使用参数值计算曲线单轴坐标。
    func coordinate(_ value: CGFloat, _ first: CGFloat, _ second: CGFloat) -> CGFloat {
        ((coefficientA(first, second) * value + coefficientB(first, second)) * value
            + coefficientC(first)) * value
    }

    /// 计算指定参数处的单轴斜率。
    func slope(_ value: CGFloat, _ first: CGFloat, _ second: CGFloat) -> CGFloat {
        3 * coefficientA(first, second) * value * value
            + 2 * coefficientB(first, second) * value
            + coefficientC(first)
    }

    var parameter = x
    // Telegram 使用四次牛顿迭代，在稳定精度与聊天滚动动画开销之间取平衡。
    for _ in 0..<4 {
        let currentSlope = slope(parameter, x1, x2)
        if currentSlope == 0 { break }
        parameter -= (coordinate(parameter, x1, x2) - x) / currentSlope
    }
    let value = coordinate(parameter, y1, y2)
    return value >= 0.997 ? 1 : value
}

/// 发布版本不求值调试字符串，避免滚动时构造日志。
func hyListTrace(_ message: @autoclosure () -> String) {
    #if DEBUG
        print("[HYListView] " + message())
    #endif
}
