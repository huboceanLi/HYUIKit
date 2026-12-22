import UIKit

/// 手动布局时读写父视图坐标系中的位置和尺寸，单位为点。
/// 使用 Auto Layout 时请修改约束。存在旋转或缩放变换时，请直接使用 `bounds` 和 `center`。
@MainActor
public extension UIView {
    /// `frame` 原点的横坐标，修改时保留纵坐标和尺寸。
    var x: CGFloat {
        get { frame.origin.x }
        set { frame.origin.x = newValue }
    }

    /// `frame` 原点的纵坐标，修改时保留横坐标和尺寸。
    var y: CGFloat {
        get { frame.origin.y }
        set { frame.origin.y = newValue }
    }

    /// `frame` 的原点。一次移动两个坐标，保持尺寸不变。
    var origin: CGPoint {
        get { frame.origin }
        set { frame.origin = newValue }
    }

    /// `frame` 的宽度，修改时保持左上角位置不变。
    var width: CGFloat {
        get { frame.size.width }
        set { frame.size.width = newValue }
    }

    /// `frame` 的高度，修改时保持左上角位置不变。
    var height: CGFloat {
        get { frame.size.height }
        set { frame.size.height = newValue }
    }

    /// `frame` 的尺寸，修改时保持原点不变。
    var size: CGSize {
        get { frame.size }
        set { frame.size = newValue }
    }

    /// 上边缘的纵坐标。赋值时平移视图，保持高度不变。
    var top: CGFloat {
        get { frame.minY }
        set { y = newValue }
    }

    /// 下边缘的纵坐标。赋值时平移视图，保持高度不变。
    var bottom: CGFloat {
        get { frame.maxY }
        set { y = newValue - height }
    }

    /// 左边缘的横坐标。左右边缘始终按物理方向计算，与文字方向无关。
    var left: CGFloat {
        get { frame.minX }
        set { x = newValue }
    }

    /// 右边缘的横坐标。赋值时平移视图，保持宽度不变。
    var right: CGFloat {
        get { frame.maxX }
        set { x = newValue - width }
    }

    /// 中心点的横坐标，修改时保留中心点的纵坐标。
    var centerX: CGFloat {
        get { center.x }
        set { center.x = newValue }
    }

    /// 中心点的纵坐标，修改时保留中心点的横坐标。
    var centerY: CGFloat {
        get { center.y }
        set { center.y = newValue }
    }
}
