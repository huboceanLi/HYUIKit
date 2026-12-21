import UIKit

// UIKit 弱持有代理。将协议适配放在独立文件，避免给支持后台测量的整个节点类型推断主线程隔离。
extension HYListViewNode: UIScrollViewDelegate, UIGestureRecognizerDelegate {}
