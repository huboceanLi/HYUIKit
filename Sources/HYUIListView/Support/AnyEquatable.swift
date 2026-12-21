import Foundation

private struct NoNeighborInfluence: Equatable {
}

/// 封装任意可比较值，用于判断相邻行是否需要重新布局。
public struct HYAnyEquatable: Equatable {
    private let value: Any
    private let isEqualTo: (Any) -> Bool

    /// 保存影响相邻行布局的值，比较时要求值类型一致。
    public init<T: Equatable>(_ value: T) {
        self.value = value
        self.isEqualTo = { other in
            guard let other = other as? T else {
                return false
            }
            return other == value
        }
    }

    public static func == (lhs: HYAnyEquatable, rhs: HYAnyEquatable) -> Bool {
        return lhs.isEqualTo(rhs.value)
    }

    /// 将原始值还原为指定类型，类型不符时返回 nil。
    public func base<T>(_ type: T.Type) -> T? {
        return self.value as? T
    }

    /// 不影响邻居的条目共用此值，避免触发额外布局。
    public static let noNeighborInfluence = HYAnyEquatable(NoNeighborInfluence())
}
