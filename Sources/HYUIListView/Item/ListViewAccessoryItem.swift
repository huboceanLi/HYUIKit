import Foundation

public protocol HYListViewAccessoryItem {
    func isEqualToItem(_ other: HYListViewAccessoryItem) -> Bool
    func node(synchronous: Bool) -> HYListViewAccessoryItemNode
}
