// Adapted 2026-12-22 from Telegram-iOS (GPL-2.0-or-later). See Licenses/NOTICE.md.
// Keep geometry in display coordinates and render adjustments with Core Image.
import Foundation
import CoreGraphics

let mediaCropMinimumFrameSide: CGFloat = 44

enum EditorToolKey: Int32, CaseIterable {
    case enhance
    case brightness
    case contrast
    case saturation
    case warmth
    case fade
    case highlights
    case shadows
    case vignette
    case grain
    case sharpen
    case blur
    case curves
    case tint

    static let adjustmentToolsKeys: [EditorToolKey] = [
        .enhance,
        .brightness,
        .contrast,
        .saturation,
        .warmth,
        .fade,
        .highlights,
        .shadows,
        .vignette,
        .grain,
        .sharpen,
        .blur,
        .curves,
        .tint
    ]
}

func mediaEditorAdjustmentToolRange(_ key: EditorToolKey) -> (minValue: Float, maxValue: Float, startValue: Float) {
    switch key {
    case .brightness, .contrast, .saturation, .warmth, .highlights, .shadows, .vignette, .curves, .tint:
        return (-1.0, 1.0, 0.0)
    default:
        return (0.0, 1.0, 0.0)
    }
}

enum MediaCropOrientation: Int32 {
    case up
    case down
    case left
    case right

    var rotation: CGFloat {
        switch self {
        case .up:
            return 0.0
        case .down:
            return .pi
        case .left:
            return .pi / 2.0
        case .right:
            return -.pi / 2.0
        }
    }

    var isSideward: Bool {
        switch self {
        case .left, .right:
            return true
        default:
            return false
        }
    }

    var rotatedCCW: MediaCropOrientation {
        switch self {
        case .up:
            return .left
        case .left:
            return .down
        case .down:
            return .right
        case .right:
            return .up
        }
    }
}

enum MediaCropAspectPreset: Equatable {
    case original
    case square
    case ratio(Int, Int)
}

let mediaCropAspectPresets: [MediaCropAspectPreset] = [
    .original,
    .square,
    .ratio(3, 2),
    .ratio(5, 3),
    .ratio(4, 3),
    .ratio(5, 4),
    .ratio(7, 5),
    .ratio(16, 9)
]

enum MediaCropHandle {
    case topLeft
    case top
    case topRight
    case right
    case bottomRight
    case bottom
    case bottomLeft
    case left
}

private func mediaCropOrientedComponents(_ first: Int, _ second: Int, displayedSize: CGSize) -> (width: Int, height: Int) {
    if displayedSize.width >= displayedSize.height {
        return (first, second)
    } else {
        return (second, first)
    }
}

func mediaCropPresetTitle(_ preset: MediaCropAspectPreset, displayedSize: CGSize, strings: (original: String, square: String)) -> String {
    switch preset {
    case .original:
        return strings.original
    case .square:
        return strings.square
    case let .ratio(first, second):
        let components = mediaCropOrientedComponents(first, second, displayedSize: displayedSize)
        return "\(components.width):\(components.height)"
    }
}

private func mediaCropConstrainedByWidth(_ rect: CGRect, aspectRatio: CGFloat) -> CGRect {
    var rect = rect
    rect.size.height = rect.size.width * aspectRatio
    return rect
}

private func mediaCropConstrainedByHeight(_ rect: CGRect, aspectRatio: CGFloat) -> CGRect {
    var rect = rect
    rect.size.width = rect.size.height / aspectRatio
    return rect
}

func mediaCropResizedFrame(_ frame: CGRect, handle: MediaCropHandle, translation: CGPoint, aspectRatio: CGFloat?) -> CGRect {
    var rect = frame
    let followsHeight = abs(translation.x) < abs(translation.y)

    switch handle {
    case .topLeft:
        rect = CGRect(x: frame.minX + translation.x, y: frame.minY + translation.y, width: frame.width - translation.x, height: frame.height - translation.y)
        if let aspectRatio {
            var constrained = followsHeight ? mediaCropConstrainedByHeight(rect, aspectRatio: aspectRatio) : mediaCropConstrainedByWidth(rect, aspectRatio: aspectRatio)
            constrained.origin.x -= constrained.width - rect.width
            constrained.origin.y -= constrained.height - rect.height
            rect = constrained
        }
    case .topRight:
        rect = CGRect(x: frame.minX, y: frame.minY + translation.y, width: frame.width + translation.x, height: frame.height - translation.y)
        if let aspectRatio {
            var constrained = followsHeight ? mediaCropConstrainedByHeight(rect, aspectRatio: aspectRatio) : mediaCropConstrainedByWidth(rect, aspectRatio: aspectRatio)
            constrained.origin.y -= constrained.height - rect.height
            rect = constrained
        }
    case .bottomLeft:
        rect = CGRect(x: frame.minX + translation.x, y: frame.minY, width: frame.width - translation.x, height: frame.height + translation.y)
        if let aspectRatio {
            var constrained = followsHeight ? mediaCropConstrainedByHeight(rect, aspectRatio: aspectRatio) : mediaCropConstrainedByWidth(rect, aspectRatio: aspectRatio)
            constrained.origin.x -= constrained.width - rect.width
            rect = constrained
        }
    case .bottomRight:
        rect = CGRect(x: frame.minX, y: frame.minY, width: frame.width + translation.x, height: frame.height + translation.y)
        if let aspectRatio {
            rect = followsHeight ? mediaCropConstrainedByHeight(rect, aspectRatio: aspectRatio) : mediaCropConstrainedByWidth(rect, aspectRatio: aspectRatio)
        }
    case .top:
        rect = CGRect(x: frame.minX, y: frame.minY + translation.y, width: frame.width, height: frame.height - translation.y)
        if let aspectRatio {
            rect = mediaCropConstrainedByHeight(rect, aspectRatio: aspectRatio)
        }
    case .left:
        rect = CGRect(x: frame.minX + translation.x, y: frame.minY, width: frame.width - translation.x, height: frame.height)
        if let aspectRatio {
            rect = mediaCropConstrainedByWidth(rect, aspectRatio: aspectRatio)
        }
    case .bottom:
        rect = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height + translation.y)
        if let aspectRatio {
            rect = mediaCropConstrainedByHeight(rect, aspectRatio: aspectRatio)
        }
    case .right:
        rect = CGRect(x: frame.minX, y: frame.minY, width: frame.width + translation.x, height: frame.height)
        if let aspectRatio {
            rect = mediaCropConstrainedByWidth(rect, aspectRatio: aspectRatio)
        }
    }

    if rect.size.width < mediaCropMinimumFrameSide {
        rect.size.width = mediaCropMinimumFrameSide
    }
    if rect.size.height < mediaCropMinimumFrameSide {
        rect.size.height = mediaCropMinimumFrameSide
    }

    if let aspectRatio {
        if aspectRatio > 1.0 {
            if rect.size.width <= mediaCropMinimumFrameSide {
                rect.size.width = mediaCropMinimumFrameSide
                rect.size.height = rect.size.width * aspectRatio
            }
        } else {
            if rect.size.height <= mediaCropMinimumFrameSide {
                rect.size.height = mediaCropMinimumFrameSide
                rect.size.width = rect.size.height / aspectRatio
            }
        }
    }

    return rect
}
