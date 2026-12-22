import UIKit
import CoreImage

/// 原始 CIImage 仅建立一次。预览和导出复用同一条处理链，底图与矢量层分开。
final class EditorRenderer {
    private static let context = CIContext(options: [.cacheIntermediates: false])
    private let input: CIImage
    private let limit: Int
    let original: UIImage
    var size: CGSize { input.extent.size }

    init?(image: UIImage, limit: Int) {
        guard let raw = image.cgImage.map({ CIImage(cgImage: $0) }) ?? image.ciImage,
              !raw.extent.isEmpty, !raw.extent.isInfinite,
              raw.extent.width.isFinite, raw.extent.height.isFinite else { return nil }
        let exif: Int32
        switch image.imageOrientation {
        case .up: exif = 1
        case .upMirrored: exif = 2
        case .down: exif = 3
        case .downMirrored: exif = 4
        case .leftMirrored: exif = 5
        case .right: exif = 6
        case .rightMirrored: exif = 7
        case .left: exif = 8
        @unknown default: exif = 1
        }
        let normalized = raw.transformed(by: CGAffineTransform(translationX: -raw.extent.minX, y: -raw.extent.minY))
        input = normalized.oriented(forExifOrientation: exif)
        original = image
        self.limit = min(8192, max(1, limit))
    }

    func render(_ state: EditorState, preview: Bool) -> UIImage? {
        if !preview && state == EditorState() { return original }
        var image = input
        switch state.orientation {
        case .up: break
        case .left: image = image.oriented(forExifOrientation: 8)
        case .down: image = image.oriented(forExifOrientation: 3)
        case .right: image = image.oriented(forExifOrientation: 6)
        }
        if state.mirrored { image = image.oriented(forExifOrientation: 2) }
        let size = image.extent.size
        let crop = preview ? EditorState.full : state.crop
        let scale = min(1, CGFloat(preview ? 1440 : limit) / max(size.width * crop.width, size.height * crop.height))
        if scale < 1 { image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) }
        let extent = image.extent
        let rect = CGRect(x: (extent.minX + crop.minX * extent.width).rounded(),
                          y: (extent.minY + (1 - crop.maxY) * extent.height).rounded(),
                          width: max(1, (extent.width * crop.width).rounded()),
                          height: max(1, (extent.height * crop.height).rounded()))
        image = state.alignment.apply(to: image)
        image = adjusted(image, values: state.values)
        guard let cg = Self.context.createCGImage(image.clampedToExtent(), from: rect) else { return nil }
        let base = UIImage(cgImage: cg)
        guard !preview, !state.marks.isEmpty else { return base }
        let needsBlur = state.marks.contains { $0.brush == .blur }
        let blurred = needsBlur ? Self.blurred(base) : nil
        guard !needsBlur || blurred != nil else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: base.size, format: format).image { renderer in
            base.draw(at: .zero)
            let frame = CGRect(x: extent.minX - rect.minX, y: rect.maxY - extent.maxY,
                               width: extent.width, height: extent.height)
            Self.draw(state.marks, in: frame, context: renderer.cgContext, blurred: blurred,
                      blurFrame: CGRect(origin: .zero, size: base.size))
        }
    }

    private func adjusted(_ input: CIImage, values: [EditorToolKey: Float]) -> CIImage {
        guard !values.isEmpty else { return input }
        func value(_ key: EditorToolKey) -> CGFloat { CGFloat(values[key] ?? 0) }
        var image = input
        let size = max(input.extent.width, input.extent.height)
        let enhance = value(.enhance)
        if enhance > 0 {
            image = image.applyingFilter("CIVibrance", parameters: ["inputAmount": enhance * 0.8])
        }
        let fade = value(.fade)
        image = image.applyingFilter("CIColorControls", parameters: [
            kCIInputBrightnessKey: value(.brightness) * 0.4 + fade * 0.06,
            kCIInputContrastKey: 1 + value(.contrast) * 0.8 - fade * 0.25 + enhance * 0.15,
            kCIInputSaturationKey: 1 + value(.saturation)
        ])
        if values[.warmth] != nil || values[.tint] != nil {
            image = image.applyingFilter("CITemperatureAndTint", parameters: [
                "inputNeutral": CIVector(x: 6500 + value(.warmth) * 3000, y: value(.tint) * 125),
                "inputTargetNeutral": CIVector(x: 6500, y: 0)
            ])
        }
        if values[.highlights] != nil || values[.shadows] != nil {
            image = image.applyingFilter("CIHighlightShadowAdjust", parameters: [
                "inputHighlightAmount": 1 + value(.highlights), "inputShadowAmount": value(.shadows)
            ])
        }
        if values[.curves] != nil {
            let delta = value(.curves) * 0.18
            image = image.applyingFilter("CIToneCurve", parameters: [
                "inputPoint1": CIVector(x: 0.25, y: 0.25 - delta),
                "inputPoint3": CIVector(x: 0.75, y: 0.75 + delta)
            ])
        }
        if values[.vignette] != nil {
            image = image.applyingFilter("CIVignette", parameters: [
                kCIInputIntensityKey: value(.vignette) * 2, kCIInputRadiusKey: 1.2
            ])
        }
        if values[.grain] != nil, let noise = CIFilter(name: "CIRandomGenerator")?.outputImage {
            let alpha = value(.grain) * 0.3
            let overlay = noise.cropped(to: input.extent).applyingFilter("CIColorControls",
                parameters: [kCIInputSaturationKey: 0]).applyingFilter("CIColorMatrix",
                parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: alpha)])
            image = overlay.applyingFilter("CISoftLightBlendMode", parameters: [kCIInputBackgroundImageKey: image])
        }
        if values[.sharpen] != nil {
            image = image.applyingFilter("CISharpenLuminance", parameters: [kCIInputSharpnessKey: value(.sharpen)])
        }
        if values[.blur] != nil {
            image = image.clampedToExtent().applyingGaussianBlur(sigma: size * value(.blur) * 0.012)
                .cropped(to: input.extent)
        }
        return image
    }

    /// 每张底图至多生成一张模糊图，笔触移动期间只更新裁切路径。
    static func blurred(_ base: UIImage) -> UIImage? {
        guard let cg = base.cgImage else { return nil }
        let image = CIImage(cgImage: cg)
        let soft = image.clampedToExtent().applyingGaussianBlur(sigma: max(base.size.width, base.size.height) * 0.018)
        return context.createCGImage(soft, from: image.extent).map { UIImage(cgImage: $0) }
    }

    static func draw(_ marks: [EditorMark], in frame: CGRect, context: CGContext,
                     blurred: UIImage?, blurFrame: CGRect) {
        guard !marks.isEmpty else { return }
        // 单独的透明层让橡皮擦只作用于笔迹，保留照片本身。
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        for mark in marks where mark.text == nil {
            let points = mark.points.map { frame.point($0) }
            guard let start = points.first, let end = points.last else { continue }
            context.saveGState()
            let width = max(0.5, mark.width * min(frame.width, frame.height))
            let color = mark.brush == .marker ? mark.color.withAlphaComponent(0.42) : mark.color
            context.setStrokeColor(color.cgColor)
            if mark.brush == .eraser { context.setBlendMode(.clear) }
            context.setLineWidth(width)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.move(to: start)
            if mark.brush == .arrow {
                context.addLine(to: end)
                let angle = atan2(end.y - start.y, end.x - start.x)
                let length = min(width * 4, hypot(end.x - start.x, end.y - start.y) * 0.4)
                for side: CGFloat in [-0.55, 0.55] {
                    context.move(to: end)
                    context.addLine(to: CGPoint(x: end.x - length * cos(angle + side), y: end.y - length * sin(angle + side)))
                }
            } else {
                for point in points.dropFirst() { context.addLine(to: point) }
                if points.count == 1 { context.addLine(to: start) }
            }
            switch mark.brush {
            case .blur:
                context.replacePathWithStrokedPath()
                context.clip()
                blurred?.draw(in: blurFrame)
            case .neon:
                let path = context.path
                context.setShadow(offset: .zero, blur: width * 1.8, color: color.cgColor)
                context.strokePath()
                if let path {
                    context.addPath(path)
                    context.setStrokeColor(UIColor.white.cgColor)
                    context.setLineWidth(width * 0.5)
                    context.strokePath()
                }
            default:
                context.strokePath()
            }
            context.restoreGState()
        }
        context.endTransparencyLayer()
        for mark in marks where mark.text != nil {
            guard let text = mark.text as NSString?, let position = mark.points.first else { continue }
            let center = frame.point(position)
            let size = mark.width * min(frame.width, frame.height)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: size, weight: .bold), .foregroundColor: mark.color
            ]
            let measured = text.size(withAttributes: attributes)
            context.saveGState()
            context.translateBy(x: center.x, y: center.y)
            context.rotate(by: mark.angle)
            context.setShadow(offset: CGSize(width: 0, height: size * 0.04), blur: size * 0.08,
                              color: UIColor.black.withAlphaComponent(0.65).cgColor)
            text.draw(at: CGPoint(x: -measured.width / 2, y: -measured.height / 2), withAttributes: attributes)
            context.restoreGState()
        }
    }
}

extension CGRect {
    func point(_ fraction: CGPoint) -> CGPoint {
        CGPoint(x: minX + fraction.x * width, y: minY + fraction.y * height)
    }

    func relative(to frame: CGRect) -> CGRect {
        CGRect(x: (minX - frame.minX) / frame.width, y: (minY - frame.minY) / frame.height,
               width: width / frame.width, height: height / frame.height)
    }

    func mapped(into frame: CGRect) -> CGRect {
        CGRect(origin: frame.point(origin), size: CGSize(width: width * frame.width, height: height * frame.height))
    }
}
