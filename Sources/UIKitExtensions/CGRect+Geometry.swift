import CoreGraphics

/// 矩形的位置和尺寸可独立修改。移动边缘或中心点时保留原始尺寸，包括宽高的正负号。
public extension CGRect {
    /// 原点的横坐标。宽度为负时，原点位于右边缘。
    var originX: CGFloat {
        get { origin.x }
        set { origin.x = newValue }
    }

    /// 原点的纵坐标。高度为负时，原点位于下边缘。
    var originY: CGFloat {
        get { origin.y }
        set { origin.y = newValue }
    }

    /// 有符号的原始宽度，修改时保留原点和高度。
    var signedWidth: CGFloat {
        get { size.width }
        set { size.width = newValue }
    }

    /// 有符号的原始高度，修改时保留原点和宽度。
    var signedHeight: CGFloat {
        get { size.height }
        set { size.height = newValue }
    }

    /// 左边缘的横坐标。赋值时水平平移整个矩形。
    var left: CGFloat {
        get { minX }
        set { origin.x = newValue - min(0, size.width) }
    }

    /// 右边缘的横坐标。赋值时水平平移整个矩形。
    var right: CGFloat {
        get { maxX }
        set { origin.x = newValue - max(0, size.width) }
    }

    /// 上边缘的纵坐标，按 UIKit 向下为正的坐标系计算。
    var top: CGFloat {
        get { minY }
        set { origin.y = newValue - min(0, size.height) }
    }

    /// 下边缘的纵坐标。赋值时垂直平移整个矩形。
    var bottom: CGFloat {
        get { maxY }
        set { origin.y = newValue - max(0, size.height) }
    }

    /// 中心点的横坐标，修改时保留纵坐标。
    var centerX: CGFloat {
        get { midX }
        set { origin.x = newValue - size.width / 2 }
    }

    /// 中心点的纵坐标，修改时保留横坐标。
    var centerY: CGFloat {
        get { midY }
        set { origin.y = newValue - size.height / 2 }
    }

    /// 矩形中心点。可用 `icon.center = container.center` 将两个矩形居中对齐。
    var center: CGPoint {
        get { CGPoint(x: midX, y: midY) }
        set {
            centerX = newValue.x
            centerY = newValue.y
        }
    }

    /// 返回仅替换指定分量的新矩形，未传入或为 `nil` 的分量沿用原值。
    /// 例如 `let row = bounds.replacing(y: 12, height: 44)` 会保留原点的横坐标和宽度。
    func replacing(
        x: CGFloat? = nil, y: CGFloat? = nil, width: CGFloat? = nil, height: CGFloat? = nil
    ) -> CGRect {
        CGRect(x: x ?? origin.x, y: y ?? origin.y, width: width ?? size.width, height: height ?? size.height)
    }
}
