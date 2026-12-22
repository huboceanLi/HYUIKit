import UIKit

/// 列表首屏骨架配置。使用内置模板或按行提供形状，列表自动铺满可见区域。
public struct HYListSkeleton {
    /// 高光移动方向。
    public enum Direction {
        /// 水平扫光，RTL 时从右向左。
        case horizontal
        /// 从上向下扫光。
        case vertical
        /// 带倾角的水平扫光，RTL 时镜像。
        case diagonal
    }

    /// 整个列表共享的动画。开启减弱动态效果时始终静止。
    public enum Animation {
        /// 单次扫光时长以秒计，非正值或非有限值回退到 1.5 秒。
        case shimmer(direction: Direction = .diagonal, duration: TimeInterval = 1.5)
        /// 形状明暗交替。完整周期以秒计，非正值或非有限值回退到 1.5 秒。
        case pulse(duration: TimeInterval = 1.5)
        /// 仅绘制底色。
        case none
    }

    /// 一行内的占位形状，坐标以该行左上角为原点。绘制范围限制在行内。
    public enum Shape {
        /// 在给定区域内绘制椭圆，正方形区域得到圆形。
        case circle(CGRect)
        /// 圆角矩形，圆角半径单位为点，设为 0 得到矩形。
        case roundedRect(CGRect, cornerRadius: CGFloat)

        fileprivate func append(to path: CGMutablePath, rowSize: CGSize, y: CGFloat) {
            let frame: CGRect
            switch self {
            case .circle(let rect), .roundedRect(let rect, _):
                frame = rect
            }
            guard frame.minX.isFinite, frame.minY.isFinite, frame.width.isFinite,
                frame.height.isFinite, !frame.isEmpty
            else { return }
            let local = frame.intersection(CGRect(origin: .zero, size: rowSize))
            guard !local.isNull, !local.isEmpty else { return }
            let rect = local.offsetBy(dx: 0, dy: y)
            switch self {
            case .circle:
                path.addEllipse(in: rect)
            case .roundedRect(_, let radius):
                let limit = min(rect.width, rect.height) / 2
                let r = radius.isFinite ? min(max(0, radius), limit) : 0
                path.addRoundedRect(in: rect, cornerWidth: r, cornerHeight: r)
            }
        }
    }

    /// 当前骨架行的布局输入。自定义布局按实际阅读方向安排形状。
    public struct Context {
        /// 从 0 开始的行号，与业务数据无关。
        public let index: Int
        /// 当前可用宽度和完整行高，单位为点。
        public let size: CGSize
        /// 列表的有效阅读方向。
        public let layoutDirection: UIUserInterfaceLayoutDirection
        /// 列表当前的字号、外观等环境信息。
        public let traitCollection: UITraitCollection
    }

    /// 占位形状的底色，默认跟随系统外观。
    public var fillColor: UIColor = .tertiarySystemFill
    /// 扫光中心颜色，默认使用半透明白色。
    public var highlightColor: UIColor = .white.withAlphaComponent(0.4)
    /// 默认斜向扫光，每次 1.5 秒。
    public var animation: Animation = .shimmer()

    private let height: CGFloat?
    private let defaultHeight: CGFloat
    private let shapes: @MainActor (Context) -> [Shape]

    private init(
        height: CGFloat?, defaultHeight: CGFloat, shapes: @escaping @MainActor (Context) -> [Shape]
    ) {
        self.height = height
        self.defaultHeight = defaultHeight
        self.shapes = shapes
    }

    /// 圆形头像和文字。省略行高时随字号缩放，默认两行高 76 点，头像直径 48 点。
    /// 指定行高使用固定点数，非正值或非有限值回退到默认值。文字行数限制为 1...6。
    public static func avatarAndText(
        rowHeight: CGFloat? = nil, avatarSize: CGFloat = 48, lines: Int = 2
    ) -> Self {
        template(height: rowHeight, imageSize: avatarSize, round: true, lines: lines)
    }

    /// 纯文字。省略行高时随字号缩放，默认两行高 56 点。文字行数限制为 1...6。
    public static func text(rowHeight: CGFloat? = nil, lines: Int = 2) -> Self {
        template(height: rowHeight, imageSize: nil, round: false, lines: lines)
    }

    /// 圆角缩略图和文字。省略行高时随字号缩放，默认三行高 88 点，缩略图边长 64 点。
    public static func thumbnailAndText(
        rowHeight: CGFloat? = nil, thumbnailSize: CGFloat = 64, lines: Int = 3
    ) -> Self {
        template(height: rowHeight, imageSize: thumbnailSize, round: false, lines: lines)
    }

    /// 按行绘制自定义形状。固定行高单位为点，非正值或非有限值回退到 52 点。
    /// 闭包在主线程布局时执行，列表持有闭包，请按需弱引用宿主。
    public static func custom(
        rowHeight: CGFloat, shapes: @escaping @MainActor (Context) -> [Shape]
    ) -> Self {
        Self(height: rowHeight, defaultHeight: 52, shapes: shapes)
    }

    private static func template(
        height: CGFloat?, imageSize: CGFloat?, round: Bool, lines: Int
    ) -> Self {
        let count = min(6, max(1, lines))
        let minimum: CGFloat = imageSize == nil ? 0 : (round ? 76 : 88)
        let base = max(minimum, 20 + CGFloat(count) * 18)
        return Self(height: height, defaultHeight: base) { context in
            let width = context.size.width
            let height = context.size.height
            let inset = min(16, width * 0.08)
            let rtl = context.layoutDirection == .rightToLeft
            func frame(_ leading: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
                CGRect(x: rtl ? width - leading - w : leading, y: y, width: w, height: h)
            }

            var result: [Shape] = []
            var start = inset
            if let imageSize {
                let preferred = imageSize.isFinite && imageSize > 0 ? imageSize : (round ? 48 : 64)
                let side = min(preferred, height * 0.8, width * 0.32)
                let rect = frame(start, (height - side) / 2, side, side)
                result.append(round ? .circle(rect) : .roundedRect(rect, cornerRadius: 8))
                start += side + min(12, width * 0.06)
            }
            let step = min(height / CGFloat(count + 1), 18 * height / base)
            let bar = step * 0.55
            let top = (height - CGFloat(count - 1) * step - bar) / 2
            for line in 0..<count {
                let fraction: CGFloat = line == 0 ? 0.52 : (line == count - 1 ? 0.72 : 0.92)
                let length = (width - start - inset) * fraction
                let rect = frame(start, top + CGFloat(line) * step, length, bar)
                result.append(.roundedRect(rect, cornerRadius: bar / 2))
            }
            return result
        }
    }

    @MainActor
    func path(
        size: CGSize, direction: UIUserInterfaceLayoutDirection, traits: UITraitCollection
    ) -> CGPath {
        let path = CGMutablePath()
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else {
            return path
        }
        let rowHeight: CGFloat
        if let height, height.isFinite, height > 0 {
            rowHeight = max(1, height)
        } else {
            rowHeight = UIFontMetrics.default.scaledValue(
                for: defaultHeight, compatibleWith: traits)
        }
        let rowSize = CGSize(width: size.width, height: rowHeight)
        var y: CGFloat = 0
        var index = 0
        while y < size.height {
            let context = Context(
                index: index, size: rowSize, layoutDirection: direction, traitCollection: traits)
            for shape in shapes(context) {
                shape.append(to: path, rowSize: rowSize, y: y)
            }
            y += rowHeight
            index += 1
        }
        return path
    }
}
