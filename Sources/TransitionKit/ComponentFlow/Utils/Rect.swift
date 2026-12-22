import UIKit

/// 为单独接入 TransitionKit 的调用方保留矩形中心点读取能力。
public protocol TransitionRectGeometry {}

extension CGRect: TransitionRectGeometry {}

// Swift 优先使用具体类型的成员。组合接入 UIKitExtensions 时读取和写入均使用它的实现。
extension TransitionRectGeometry where Self == CGRect {
    /// 矩形中心点，使用标准化后的中点坐标。
    public var center: CGPoint {
        let rect: CGRect = self
        return CGPoint(x: rect.midX, y: rect.midY)
    }
}
