import AVFoundation
import HYUIKitRuntimeUtils
import UIKit

extension UIView {
    public static func animationDurationFactor() -> Double {
        return animationDurationFactorImpl()
    }
}

public func makeSpringAnimation(_ keyPath: String, duration: Double) -> CABasicAnimation {
    return makeSpringAnimationImpl(keyPath, duration)
}

public func makeSpringBounceAnimation(
    _ keyPath: String, _ initialVelocity: CGFloat, _ damping: CGFloat
) -> CASpringAnimation {
    return makeSpringBounceAnimationImpl(keyPath, initialVelocity, damping)
}

public func springAnimationValueAt(_ animation: CABasicAnimation, _ t: CGFloat) -> CGFloat {
    return springAnimationValueAtImpl(animation, t)
}

public func makeCustomZoomBlurEffect(isLight: Bool) -> UIBlurEffect? {
    return makeCustomZoomBlurEffectImpl(isLight)
}

public func applySmoothRoundedCorners(_ layer: CALayer) {
    applySmoothRoundedCornersImpl(layer)
}

/// 主屏幕的默认渲染倍率。
public let uiScreenScale = UIScreen.main.scale
public func floorToScreenPixels(_ value: CGFloat) -> CGFloat {
    return floor(value * uiScreenScale) / uiScreenScale
}
public func ceilToScreenPixels(_ value: CGFloat) -> CGFloat {
    return ceil(value * uiScreenScale) / uiScreenScale
}

/// 主屏幕上一个物理像素对应的点数。
public let uiScreenPixel = 1.0 / uiScreenScale

extension UIColor {
    public convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xff) / 255.0, green: CGFloat((rgb >> 8) & 0xff) / 255.0,
            blue: CGFloat(rgb & 0xff) / 255.0, alpha: 1.0)
    }

    public convenience init(rgb: UInt32, alpha: CGFloat) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xff) / 255.0, green: CGFloat((rgb >> 8) & 0xff) / 255.0,
            blue: CGFloat(rgb & 0xff) / 255.0, alpha: alpha)
    }

    public convenience init(argb: UInt32) {
        self.init(
            red: CGFloat((argb >> 16) & 0xff) / 255.0, green: CGFloat((argb >> 8) & 0xff) / 255.0,
            blue: CGFloat(argb & 0xff) / 255.0, alpha: CGFloat((argb >> 24) & 0xff) / 255.0)
    }

    public convenience init?(hexString: String) {
        let cleanedString = hexString.hasPrefix("#") ? hexString.dropFirst() : hexString[...]
        guard let value = UInt32(cleanedString, radix: 16) else {
            return nil
        }

        if hexString.count > 7 {
            self.init(argb: value)
        } else {
            self.init(rgb: value)
        }
    }

    public var alpha: CGFloat {
        var alpha: CGFloat = 0.0
        if self.getRed(nil, green: nil, blue: nil, alpha: &alpha) {
            return alpha
        } else if self.getWhite(nil, alpha: &alpha) {
            return alpha
        } else {
            return 0.0
        }
    }

    public var rgb: UInt32 {
        var red: CGFloat = 0.0
        var green: CGFloat = 0.0
        var blue: CGFloat = 0.0
        if self.getRed(&red, green: &green, blue: &blue, alpha: nil) {
            let r: UInt32 = UInt32(max(0.0, red) * 255.0)
            let g: UInt32 = UInt32(max(0.0, green) * 255.0)
            let b: UInt32 = UInt32(max(0.0, blue) * 255.0)
            return (r << 16) | (g << 8) | b
        } else if self.getWhite(&red, alpha: nil) {
            let w: UInt32 = UInt32(max(0.0, red) * 255.0)
            return (w << 16) | (w << 8) | w
        } else {
            return 0
        }
    }

    public var argb: UInt32 {
        var red: CGFloat = 0.0
        var green: CGFloat = 0.0
        var blue: CGFloat = 0.0
        var alpha: CGFloat = 0.0
        if self.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
            let a: UInt32 = UInt32(alpha * 255.0)
            let r: UInt32 = UInt32(max(0.0, red) * 255.0)
            let g: UInt32 = UInt32(max(0.0, green) * 255.0)
            let b: UInt32 = UInt32(max(0.0, blue) * 255.0)
            return (a << 24) | (r << 16) | (g << 8) | b
        } else if self.getWhite(&red, alpha: &alpha) {
            let a: UInt32 = UInt32(max(0.0, alpha) * 255.0)
            let w: UInt32 = UInt32(max(0.0, red) * 255.0)
            return (a << 24) | (w << 16) | (w << 8) | w
        } else {
            return 0
        }
    }

    public var hsb: (h: CGFloat, s: CGFloat, b: CGFloat) {
        var hue: CGFloat = 0.0
        var saturation: CGFloat = 0.0
        var brightness: CGFloat = 0.0
        if self.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil) {
            return (hue, saturation, brightness)
        } else {
            return (0.0, 0.0, 0.0)
        }
    }

    public var components: (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat) {
        var red: CGFloat = 0.0
        var green: CGFloat = 0.0
        var blue: CGFloat = 0.0
        var alpha: CGFloat = 0.0
        if self.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
            return (red, green, blue, alpha)
        } else if self.getWhite(&red, alpha: &alpha) {
            return (red, red, red, alpha)
        } else {
            return (0.0, 0.0, 0.0, 0.0)
        }
    }

    public var lightness: CGFloat {
        var red: CGFloat = 0.0
        var green: CGFloat = 0.0
        var blue: CGFloat = 0.0
        if self.getRed(&red, green: &green, blue: &blue, alpha: nil) {
            return 0.2126 * red + 0.7152 * green + 0.0722 * blue
        } else if self.getWhite(&red, alpha: nil) {
            return red
        } else {
            return 0.0
        }
    }

    public func contrastRatio(with other: UIColor) -> CGFloat {
        let l1 = self.lightness
        let l2 = other.lightness
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    public var brightness: CGFloat {
        var hue: CGFloat = 0.0
        var saturation: CGFloat = 0.0
        var brightness: CGFloat = 0.0
        var alpha: CGFloat = 0.0
        self.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return brightness
    }

    public var saturation: CGFloat {
        var hue: CGFloat = 0.0
        var saturation: CGFloat = 0.0
        var brightness: CGFloat = 0.0
        var alpha: CGFloat = 0.0
        self.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return saturation
    }

    public func withMultipliedBrightnessBy(_ factor: CGFloat) -> UIColor {
        var hue: CGFloat = 0.0
        var saturation: CGFloat = 0.0
        var brightness: CGFloat = 0.0
        var alpha: CGFloat = 0.0
        self.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)

        return UIColor(
            hue: hue, saturation: saturation, brightness: max(0.0, min(1.0, brightness * factor)),
            alpha: alpha)
    }

    public func adjustedPerceivedBrightness(_ factor: CGFloat) -> UIColor {
        let f = max(0, factor)
        let base = self
        guard
            let cs = CGColorSpace(name: CGColorSpace.extendedSRGB),
            let cg = base.cgColor.converted(to: cs, intent: .defaultIntent, options: nil),
            let c = cg.components, c.count >= 3
        else { return base }

        func toLin(_ x: CGFloat) -> CGFloat {
            x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
        }
        func toSRGB(_ x: CGFloat) -> CGFloat {
            x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055
        }
        func clamp(_ x: CGFloat) -> CGFloat { min(max(x, 0), 1) }

        var r = toLin(c[0])
        var g = toLin(c[1])
        var b = toLin(c[2])
        if f >= 1 {
            // mix toward white: t = 1 - 1/f (so f=1 → t=0, f→∞ → t→1)
            let t = 1 - 1 / f
            r = r + (1 - r) * t
            g = g + (1 - g) * t
            b = b + (1 - b) * t
        } else {
            // scale toward black
            r *= f
            g *= f
            b *= f
        }

        return UIColor(
            red: clamp(toSRGB(r)),
            green: clamp(toSRGB(g)),
            blue: clamp(toSRGB(b)),
            alpha: cg.alpha)
    }

    public func withMultiplied(hue: CGFloat, saturation: CGFloat, brightness: CGFloat) -> UIColor {
        var hueValue: CGFloat = 0.0
        var saturationValue: CGFloat = 0.0
        var brightnessValue: CGFloat = 0.0
        var alphaValue: CGFloat = 0.0
        self.getHue(
            &hueValue, saturation: &saturationValue, brightness: &brightnessValue,
            alpha: &alphaValue)

        return UIColor(
            hue: max(0.0, min(1.0, hueValue * hue)),
            saturation: max(0.0, min(1.0, saturationValue * saturation)),
            brightness: max(0.0, min(1.0, brightnessValue * brightness)), alpha: alphaValue)
    }

    public func desaturatedHSL(by amount: CGFloat) -> UIColor {
        let amount = max(0, min(1, amount))
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        guard self.getRed(&r, green: &g, blue: &b, alpha: &a) else { return self }

        let maxC = max(r, g, b)
        let minC = min(r, g, b)
        let delta = maxC - minC

        var h: CGFloat = 0
        let l: CGFloat = (maxC + minC) / 2
        var s: CGFloat = 0

        if delta != 0 {
            s = delta / (1 - abs(2 * l - 1))
            if maxC == r {
                h = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
            } else if maxC == g {
                h = ((b - r) / delta) + 2
            } else {
                h = ((r - g) / delta) + 4
            }
            h /= 6
            if h < 0 { h += 1 }
        }

        let s2 = s * (1 - amount)

        func hue2rgb(_ p: CGFloat, _ q: CGFloat, _ t: CGFloat) -> CGFloat {
            var t = t
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1 / 6 { return p + (q - p) * 6 * t }
            if t < 1 / 2 { return q }
            if t < 2 / 3 { return p + (q - p) * (2 / 3 - t) * 6 }
            return p
        }

        let q: CGFloat = l < 0.5 ? l * (1 + s2) : l + s2 - l * s2
        let p: CGFloat = 2 * l - q

        let r2 = hue2rgb(p, q, h + 1 / 3)
        let g2 = hue2rgb(p, q, h)
        let b2 = hue2rgb(p, q, h - 1 / 3)

        return UIColor(red: r2, green: g2, blue: b2, alpha: a)
    }

    public func desaturated() -> UIColor {
        return desaturatedHSL(by: 1.0)
    }

    public func mixedWith(_ other: UIColor, alpha: CGFloat) -> UIColor {
        let alpha = min(1.0, max(0.0, alpha))
        let oneMinusAlpha = 1.0 - alpha

        var r1: CGFloat = 0.0
        var r2: CGFloat = 0.0
        var g1: CGFloat = 0.0
        var g2: CGFloat = 0.0
        var b1: CGFloat = 0.0
        var b2: CGFloat = 0.0
        var a1: CGFloat = 0.0
        var a2: CGFloat = 0.0
        if self.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
            && other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        {
            let r = r1 * oneMinusAlpha + r2 * alpha
            let g = g1 * oneMinusAlpha + g2 * alpha
            let b = b1 * oneMinusAlpha + b2 * alpha
            let a = a1 * oneMinusAlpha + a2 * alpha
            return UIColor(red: r, green: g, blue: b, alpha: a)
        }
        return self
    }

    public func multipliedWith(_ other: UIColor) -> UIColor {
        var r1: CGFloat = 0.0
        var r2: CGFloat = 0.0
        var g1: CGFloat = 0.0
        var g2: CGFloat = 0.0
        var b1: CGFloat = 0.0
        var b2: CGFloat = 0.0
        var a1: CGFloat = 0.0
        var a2: CGFloat = 0.0
        if self.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
            && other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        {
            let r = r1 * r2
            let g = g1 * g2
            let b = b1 * b2
            return UIColor(red: r, green: g, blue: b, alpha: 1.0)
        }
        return self
    }

    public func blitOver(_ other: UIColor, alpha: CGFloat) -> UIColor {
        let alpha = min(1.0, max(0.0, alpha))

        var r1: CGFloat = 0.0
        var r2: CGFloat = 0.0
        var g1: CGFloat = 0.0
        var g2: CGFloat = 0.0
        var b1: CGFloat = 0.0
        var b2: CGFloat = 0.0
        var a1: CGFloat = 0.0
        var a2: CGFloat = 0.0
        if self.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
            && other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        {
            let resultingAlpha = max(0.0, min(1.0, alpha * a1))
            let oneMinusResultingAlpha = 1.0 - resultingAlpha

            let r = r1 * resultingAlpha + r2 * oneMinusResultingAlpha
            let g = g1 * resultingAlpha + g2 * oneMinusResultingAlpha
            let b = b1 * resultingAlpha + b2 * oneMinusResultingAlpha
            let a: CGFloat = 1.0
            return UIColor(red: r, green: g, blue: b, alpha: a)
        }
        return self
    }

    public func blendOver(background: UIColor) -> UIColor {
        let base = background
        let blend = self

        func overlayChannel(baseChannel: CGFloat, blendChannel: CGFloat) -> CGFloat {
            if baseChannel < 0.5 {
                return 2 * baseChannel * blendChannel
            } else {
                return 1 - 2 * (1 - baseChannel) * (1 - blendChannel)
            }
        }

        var baseRed: CGFloat = 0
        var baseGreen: CGFloat = 0
        var baseBlue: CGFloat = 0
        var baseAlpha: CGFloat = 0
        base.getRed(&baseRed, green: &baseGreen, blue: &baseBlue, alpha: &baseAlpha)

        var blendRed: CGFloat = 0
        var blendGreen: CGFloat = 0
        var blendBlue: CGFloat = 0
        var blendAlpha: CGFloat = 0
        blend.getRed(&blendRed, green: &blendGreen, blue: &blendBlue, alpha: &blendAlpha)

        var red = overlayChannel(baseChannel: baseRed, blendChannel: blendRed)
        var green = overlayChannel(baseChannel: baseGreen, blendChannel: blendGreen)
        var blue = overlayChannel(baseChannel: baseBlue, blendChannel: blendBlue)

        red = max(0.0, min(1.0, red))
        green = max(0.0, min(1.0, green))
        blue = max(0.0, min(1.0, blue))

        return UIColor(red: red, green: green, blue: blue, alpha: blendAlpha).blitOver(
            background, alpha: 1.0)
    }

    public func withMultipliedAlpha(_ alpha: CGFloat) -> UIColor {
        var r1: CGFloat = 0.0
        var g1: CGFloat = 0.0
        var b1: CGFloat = 0.0
        var a1: CGFloat = 0.0
        if self.getRed(&r1, green: &g1, blue: &b1, alpha: &a1) {
            return UIColor(red: r1, green: g1, blue: b1, alpha: max(0.0, min(1.0, a1 * alpha)))
        }
        return self
    }

    public func interpolateTo(_ color: UIColor, fraction: CGFloat) -> UIColor? {
        let f = min(max(0, fraction), 1)

        var r1: CGFloat = 0.0
        var r2: CGFloat = 0.0
        var g1: CGFloat = 0.0
        var g2: CGFloat = 0.0
        var b1: CGFloat = 0.0
        var b2: CGFloat = 0.0
        var a1: CGFloat = 0.0
        var a2: CGFloat = 0.0
        if self.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
            && color.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        {
            let r: CGFloat = CGFloat(r1 + (r2 - r1) * f)
            let g: CGFloat = CGFloat(g1 + (g2 - g1) * f)
            let b: CGFloat = CGFloat(b1 + (b2 - b1) * f)
            let a: CGFloat = CGFloat(a1 + (a2 - a1) * f)

            return UIColor(red: r, green: g, blue: b, alpha: a)
        } else {
            return self
        }
    }

    private var colorComponents: (r: Int32, g: Int32, b: Int32) {
        var r: CGFloat = 0.0
        var g: CGFloat = 0.0
        var b: CGFloat = 0.0
        if self.getRed(&r, green: &g, blue: &b, alpha: nil) {
            return (
                Int32(max(0.0, r) * 255.0), Int32(max(0.0, g) * 255.0), Int32(max(0.0, b) * 255.0)
            )
        } else if self.getWhite(&r, alpha: nil) {
            return (
                Int32(max(0.0, r) * 255.0), Int32(max(0.0, r) * 255.0), Int32(max(0.0, r) * 255.0)
            )
        }
        return (0, 0, 0)
    }

    public func distance(to other: UIColor) -> Int32 {
        let e1 = self.colorComponents
        let e2 = other.colorComponents
        let rMean = (e1.r + e2.r) / 2
        let r = e1.r - e2.r
        let g = e1.g - e2.g
        let b = e1.b - e2.b
        return ((512 + rMean) * r * r) >> 8 + 4 * g * g + ((767 - rMean) * b * b) >> 8
    }

    public static func average(of colors: [UIColor]) -> UIColor {
        var sr: CGFloat = 0.0
        var sg: CGFloat = 0.0
        var sb: CGFloat = 0.0
        var sa: CGFloat = 0.0

        for color in colors {
            var r: CGFloat = 0.0
            var g: CGFloat = 0.0
            var b: CGFloat = 0.0
            var a: CGFloat = 0.0
            color.getRed(&r, green: &g, blue: &b, alpha: &a)
            sr += r
            sg += g
            sb += b
            sa += a
        }

        return UIColor(
            red: sr / CGFloat(colors.count), green: sg / CGFloat(colors.count),
            blue: sb / CGFloat(colors.count), alpha: sa / CGFloat(colors.count))
    }
}

extension CGSize {
    public func fitted(_ size: CGSize) -> CGSize {
        var fittedSize = self
        if fittedSize.width > size.width {
            fittedSize = CGSize(
                width: size.width,
                height: floor((fittedSize.height * size.width / max(fittedSize.width, 1.0))))
        }
        if fittedSize.height > size.height {
            fittedSize = CGSize(
                width: floor((fittedSize.width * size.height / max(fittedSize.height, 1.0))),
                height: size.height)
        }
        return fittedSize
    }

    public func cropped(_ size: CGSize) -> CGSize {
        return CGSize(width: min(size.width, self.width), height: min(size.height, self.height))
    }

    public func fittedToArea(_ area: CGFloat) -> CGSize {
        if self.height < 1.0 || self.width < 1.0 {
            return CGSize()
        }
        let aspect = self.width / self.height
        let height = sqrt(area / aspect)
        let width = aspect * height
        return CGSize(width: floor(width), height: floor(height))
    }

    public func aspectFilled(_ size: CGSize) -> CGSize {
        let scale = max(size.width / max(1.0, self.width), size.height / max(1.0, self.height))
        return CGSize(width: floor(self.width * scale), height: floor(self.height * scale))
    }

    public func aspectFitted(_ size: CGSize) -> CGSize {
        let scale = min(size.width / max(1.0, self.width), size.height / max(1.0, self.height))
        return CGSize(width: floor(self.width * scale), height: floor(self.height * scale))
    }

    public func aspectFittedOrSmaller(_ size: CGSize) -> CGSize {
        let scale = min(
            1.0, min(size.width / max(1.0, self.width), size.height / max(1.0, self.height)))
        return CGSize(width: floor(self.width * scale), height: floor(self.height * scale))
    }

    public func aspectFittedWithOverflow(_ size: CGSize, leeway: CGFloat) -> CGSize {
        let scale = min(size.width / max(1.0, self.width), size.height / max(1.0, self.height))
        var result = CGSize(width: floor(self.width * scale), height: floor(self.height * scale))
        if result.width < size.width && result.width > size.width - leeway {
            result.height += size.width - result.width
            result.width = size.width
        }
        if result.height < size.height && result.height > size.height - leeway {
            result.width += size.height - result.height
            result.height = size.height
        }
        return result
    }

    public func fittedToWidthOrSmaller(_ width: CGFloat) -> CGSize {
        let scale = min(1.0, width / max(1.0, self.width))
        return CGSize(width: floor(self.width * scale), height: floor(self.height * scale))
    }

    public func multipliedByScreenScale() -> CGSize {
        let scale = uiScreenScale
        return CGSize(width: self.width * scale, height: self.height * scale)
    }

    public func dividedByScreenScale() -> CGSize {
        let scale = uiScreenScale
        return CGSize(width: self.width / scale, height: self.height / scale)
    }

    public var integralFloor: CGSize {
        return CGSize(width: floor(self.width), height: floor(self.height))
    }
}
// 这三种效果依赖系统的可选滤镜。类或工厂方法不可用时，调用方仍可执行其余转场。
private func transitionFilter(named name: String) -> NSObject? {
    let selector = NSSelectorFromString("filterWithName:")
    guard let factory = NSClassFromString("CAFilter") as? NSObject.Type,
        factory.responds(to: selector)
    else { return nil }
    return factory.perform(selector, with: name)?.takeUnretainedValue() as? NSObject
}

extension CALayer {
    public static func blur() -> NSObject? {
        return makeBlurFilter()
    }

    public static func variableBlur() -> NSObject? {
        return transitionFilter(named: "variableBlur")
    }

    public static func luminanceToAlpha() -> NSObject? {
        return makeLuminanceToAlphaFilter()
    }

    public static func colorInvert() -> NSObject? {
        return makeColorInvertFilter()
    }

    public static func monochrome() -> NSObject? {
        return makeMonochromeFilter()
    }

    public static func displacementMap() -> NSObject? {
        guard #available(iOS 26.0, *) else { return nil }
        return transitionFilter(named: "displacementMap")
    }

    public static func colorMatrix() -> NSObject? {
        return transitionFilter(named: "colorMatrix")
    }
}

extension CALayer {
    public var layerTintColor: CGColor? {
        get {
            if let value = self.value(forKey: "contentsMultiplyColor"),
                CFGetTypeID(value as CFTypeRef) == CGColor.typeID
            {
                let result = value as! CGColor
                return result
            } else {
                return nil
            }
        }
        set(value) {
            self.setValue(value, forKey: "contentsMultiplyColor")
        }
    }
}
