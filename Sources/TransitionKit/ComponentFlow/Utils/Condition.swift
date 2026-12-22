import Foundation

/// 条件成立时才构建内容，否则返回 nil。
public func condition<R>(_ f: @autoclosure () -> Bool, _ pass: () -> R) -> R? {
    if f() {
        return pass()
    } else {
        return nil
    }
}
