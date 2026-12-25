/// 删除使用旧快照索引，插入使用新索引，更新同时保留两个坐标。
struct ListChanges {
    var removed: [Int] = []
    var inserted: [Int] = []
    var updated: [(old: Int, new: Int)] = []
    var isEmpty: Bool { removed.isEmpty && inserted.isEmpty && updated.isEmpty }

    init() {}

    init<Model: Identifiable & Equatable>(
        from old: [Model], to new: [Model], reconfigureAll: Bool = false,
        shouldUpdate: (Model) -> Bool = { _ in false }
    ) {
        if old.isEmpty {
            inserted = Array(new.indices)
            return
        }
        if new.isEmpty {
            removed = Array(old.indices)
            return
        }

        var positions = [Model.ID: Int](minimumCapacity: old.count)
        for (index, model) in old.enumerated() {
            positions[model.id] = index
        }
        // 常见的追加、删除和局部更新只做线性扫描。-1 表示该位置需要插入新节点。
        var previousIndices = [Int]()
        previousIndices.reserveCapacity(new.count)
        var last = -1
        var reordered = false
        for model in new {
            let index = positions[model.id] ?? -1
            previousIndices.append(index)
            if index >= 0 {
                if index < last { reordered = true }
                last = index
            }
        }
        if reordered { Self.keepOrderedRows(&previousIndices) }

        var retained = Array(repeating: false, count: old.count)
        for (index, previous) in previousIndices.enumerated() {
            guard previous >= 0 else {
                inserted.append(index)
                continue
            }
            retained[previous] = true
            if reconfigureAll || old[previous] != new[index] || shouldUpdate(new[index]) {
                updated.append((previous, index))
            }
        }
        removed = old.indices.filter { !retained[$0] }
    }

    // 用最长递增子序列保留尽可能多的原节点。末行移到首位时，只有该行需要删插。
    // tails 保存每个长度下末尾旧下标最小的候选行，predecessors 用来还原整条路径。
    private static func keepOrderedRows(_ indices: inout [Int]) {
        var tails: [Int] = []
        var predecessors = Array(repeating: -1, count: indices.count)
        var end = -1
        for (row, previous) in indices.enumerated() where previous >= 0 {
            var lower = 0
            var upper = tails.count
            while lower < upper {
                let middle = (lower + upper) / 2
                if indices[tails[middle]] < previous {
                    lower = middle + 1
                } else {
                    upper = middle
                }
            }
            if lower > 0 { predecessors[row] = tails[lower - 1] }
            if lower == tails.count {
                tails.append(row)
                // 相同长度优先保留较早达到的结果，避免无意义的节点切换。
                end = row
            } else {
                tails[lower] = row
            }
        }
        for row in indices.indices.reversed() {
            if row == end {
                end = predecessors[row]
            } else {
                indices[row] = -1
            }
        }
    }
}
