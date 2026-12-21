import Foundation
import UIKit

public final class HYListViewTapGestureRecognizer: UITapGestureRecognizer {
    public func cancel() {
        self.state = .failed
    }
}
