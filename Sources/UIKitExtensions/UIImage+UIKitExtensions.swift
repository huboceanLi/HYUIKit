import UIKit

// MARK: - 图标渲染

extension UIImage {
    /// 将图标作为模板显示。原图的透明度决定覆盖范围，颜色跟随控件的 `tintColor`。
    /// 适合随主题或交互状态变色的单色图标。原图自带的半透明效果会保留。
    public func templateImage() -> UIImage {
        withRenderingMode(.alwaysTemplate)
    }

    /// 按图片当前的颜色显示，避免控件的 `tintColor` 覆盖多色图标或已经染好的图片。
    /// 切换渲染模式无法还原染色前的像素。
    public func originalImage() -> UIImage {
        withRenderingMode(.alwaysOriginal)
    }

    /// 按原图轮廓染成指定颜色，返回使用 `.alwaysOriginal` 的图片。
    /// 适合分别设置按钮各状态的图标。需要随控件变色时，使用 `templateImage()`。
    /// - Parameter color: 填充色。对普通位图，颜色的透明度与原图逐像素的透明度相乘。
    public func tinted(with color: UIColor) -> UIImage {
        // 系统符号和动画保留原生渲染能力。静态图在像素空间合成，避免模板延迟染色。
        guard !isSymbolImage, images == nil, let source = cgImage,
            let context = Self.rgbaContext(for: source)
        else { return withTintColor(color, renderingMode: .alwaysOriginal) }
        let rect = CGRect(x: 0, y: 0, width: source.width, height: source.height)
        context.draw(source, in: rect)
        context.setBlendMode(.sourceIn)
        context.setFillColor(color.cgColor)
        context.fill(rect)
        guard let result = context.makeImage() else {
            return withTintColor(color, renderingMode: .alwaysOriginal)
        }
        return UIImage(cgImage: result, scale: scale, orientation: imageOrientation).originalImage()
    }

    private static func rgbaContext(for source: CGImage) -> CGContext? {
        let format =
            CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        return CGContext(
            data: nil, width: source.width, height: source.height, bitsPerComponent: 8,
            bytesPerRow: source.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: format)
    }

    /// 将静态位图中最大的不透明度提升到 100%，按相同比例调整其他像素，保留抗锯齿边缘。
    ///
    /// 用于修正整体偏淡的图标，避免资源和主题色的透明度叠加。若半透明是设计效果，应跳过此步。
    /// 例如 `icon.normalizedAlpha().templateImage()` 可让控件控制图标的最终颜色。
    /// - Returns: 保留缩放比例、方向和渲染模式的图片。全透明、已含不透明像素、动画、
    ///   系统符号或无法读取位图时返回原图。
    public func normalizedAlpha() -> UIImage {
        guard images == nil, !isSymbolImage, let source = cgImage else { return self }
        switch source.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return self
        default: break
        }

        // 固定为预乘 RGBA8，避免依赖源图片的通道顺序和行对齐方式。
        let width = source.width
        let height = source.height
        guard let context = Self.rgbaContext(for: source), let data = context.data else {
            return self
        }
        context.setBlendMode(.copy)
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))

        let pixels = UnsafeMutableRawBufferPointer(start: data, count: context.bytesPerRow * height)
        var maximum = 0
        for offset in stride(from: 3, to: pixels.count, by: 4) {
            maximum = max(maximum, Int(pixels[offset]))
            if maximum == 255 { return self }
        }
        guard maximum > 0 else { return self }

        // RGB 已预乘 Alpha，四个通道同步放大才能保持原有颜色。整数除法前加半个分母以四舍五入。
        for index in pixels.indices {
            pixels[index] = UInt8(clamping: (Int(pixels[index]) * 255 + maximum / 2) / maximum)
        }
        guard let result = context.makeImage() else { return self }
        return UIImage(cgImage: result, scale: scale, orientation: imageOrientation)
            .withRenderingMode(renderingMode)
    }
}
