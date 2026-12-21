import Foundation

/// The descriptors published by the items immediately before and after some item.
///
/// `nil` on a side means *there is no neighbor on that side*. A non-nil descriptor from which a
/// consumer cannot recover its facet means *there is a neighbor, and it publishes nothing relevant*.
/// Those two cases are distinguishable on purpose — `ContactsPeerItem`, among others, depends on it.
public struct HYListViewItemNeighbors: Equatable {
    public var previous: HYAnyEquatable?
    public var next: HYAnyEquatable?

    public init(previous: HYAnyEquatable?, next: HYAnyEquatable?) {
        self.previous = previous
        self.next = next
    }

    public static let none = HYListViewItemNeighbors(previous: nil, next: nil)
}

/// Identifies a set of item types that participate in each other's header runs.
///
/// Before neighbor descriptors this was encoded as a concrete-type cast — `previousItem as?
/// CallListCallItem` meant "is my neighbor one of the types whose headers group with mine". Naming
/// the family directly says the same thing without coupling to a class.
///
/// A consumer that groups with *any* header-bearing neighbor (the former `as? HYListViewItemWithHeader`
/// idiom) ignores this and reads `headerId` alone.
public struct HYListViewItemHeaderFamily: Hashable {
    public let rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }
}

/// Facet for items that participate in header-run detection (first/last in a header group).
public protocol HYHeaderNeighborFacet {
    var headerId: HYListViewItemNode.HeaderId? { get }
    /// `nil` for items that belong to no narrow family. Items in different families never group,
    /// even when their header ids happen to match.
    var headerFamily: HYListViewItemHeaderFamily? { get }
}

/// Ready-made payload for items whose neighbors read nothing but the header facet.
public struct HYHeaderNeighborDescriptor: Equatable, HYHeaderNeighborFacet {
    public let headerId: HYListViewItemNode.HeaderId?
    public let headerFamily: HYListViewItemHeaderFamily?

    public init(headerId: HYListViewItemNode.HeaderId?, headerFamily: HYListViewItemHeaderFamily?) {
        self.headerId = headerId
        self.headerFamily = headerFamily
    }
}
