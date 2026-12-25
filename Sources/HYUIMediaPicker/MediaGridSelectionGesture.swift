// Adapted 2026-12-22 for the HYUIKit collection grid from Telegram-iOS (GPL-2.0-or-later).
// See Licenses/NOTICE.md for the upstream path and revision.
import Foundation
import UIKit
import UIKit.UIGestureRecognizerSubclass

final class MediaGridSelectionGesture: UIGestureRecognizer {
    var itemAt: (CGPoint) -> (Int, Bool)? = { _ in return nil }
    var updateSelection: (Int, Bool) -> Void = { _, _ in }
    var onEnd: () -> Void = {}

    private(set) var isProcessing = false
    private var selecting = false
    private var initialLocation: CGPoint?

    init() {
        super.init(target: nil, action: nil)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)

        guard let touch = touches.first, event.touches(for: self)?.count == 1 else {
            self.state = self.isProcessing ? .cancelled : .failed
            return
        }
        self.initialLocation = touch.location(in: self.view)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)

        guard let touch = touches.first, let initialLocation = self.initialLocation else {
            self.state = .failed
            return
        }

        let location = touch.location(in: self.view)
        let translation = CGPoint(x: location.x - initialLocation.x, y: location.y - initialLocation.y)

        var additionalLocation: CGPoint?
        if !self.isProcessing {
            if abs(translation.y) > 5.0 {
                self.state = .failed
            } else if abs(translation.x) > 8.0 {
                guard let (_, selected) = self.itemAt(initialLocation) ?? self.itemAt(location) else {
                    self.state = .failed
                    return
                }
                self.isProcessing = true
                self.state = .began
                self.selecting = !selected
                additionalLocation = initialLocation
            }
        }

        if self.isProcessing {
            if additionalLocation == nil { self.state = .changed }
            if let additionalLocation {
                if let (item, selected) = self.itemAt(additionalLocation), selected != self.selecting {
                    self.updateSelection(item, self.selecting)
                }
            }

            if let (item, selected) = self.itemAt(location), selected != self.selecting {
                self.updateSelection(item, self.selecting)
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)

        self.state = self.isProcessing ? .ended : .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)

        self.state = self.isProcessing ? .cancelled : .failed
    }

    override func reset() {
        super.reset()

        if self.isProcessing { self.onEnd() }
        self.isProcessing = false
        self.initialLocation = nil
    }
}
