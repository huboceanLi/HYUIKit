import Foundation
import UIKit

extension CGSize {
    public func centered(in rect: CGRect) -> CGRect {
        return CGRect(
            origin: CGPoint(
                x: rect.minX + floor((rect.width - self.width) / 2.0),
                y: rect.minY + floor((rect.height - self.height) / 2.0)), size: self)
    }

    public func centered(around position: CGPoint) -> CGRect {
        return CGRect(
            origin: CGPoint(x: position.x - self.width / 2.0, y: position.y - self.height / 2.0),
            size: self)
    }

    public func leftCentered(in rect: CGRect) -> CGRect {
        return CGRect(
            origin: CGPoint(x: rect.minX, y: rect.minY + floor((rect.height - self.height) / 2.0)),
            size: self)
    }

    public func rightCentered(in rect: CGRect) -> CGRect {
        return CGRect(
            origin: CGPoint(
                x: rect.maxX - self.width, y: rect.minY + floor((rect.height - self.height) / 2.0)),
            size: self)
    }

    public func topCentered(in rect: CGRect) -> CGRect {
        return CGRect(
            origin: CGPoint(x: rect.minX + floor((rect.width - self.width) / 2.0), y: 0.0),
            size: self)
    }

    public func bottomCentered(in rect: CGRect) -> CGRect {
        return CGRect(
            origin: CGPoint(
                x: rect.minX + floor((rect.width - self.width) / 2.0), y: rect.maxY - self.height),
            size: self)
    }
}
