import Foundation
import HYAsyncDisplayKit
import UIKit

open class HYListViewFloatingHeaderNode: ASDisplayNode {
    open func updateLayout(
        width: CGFloat, leftInset: CGFloat, rightInset: CGFloat,
        transition: HYContainedViewLayoutTransition
    ) -> CGFloat {
        return 0.0
    }
}
