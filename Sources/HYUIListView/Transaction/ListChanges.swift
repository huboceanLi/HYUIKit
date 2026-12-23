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
        var retained = Array(repeating: false, count: old.count)
        var lastRetained = -1

        // 顺序未变的行保留原节点。逆序移动的行按删除、插入处理，避免大批换序的二次方差异计算。
        for (index, model) in new.enumerated() {
            guard let previous = positions[model.id], previous > lastRetained else {
                inserted.append(index)
                continue
            }
            retained[previous] = true
            lastRetained = previous
            if reconfigureAll || old[previous] != model || shouldUpdate(model) {
                updated.append((previous, index))
            }
        }
        removed = old.indices.filter { !retained[$0] }
    }
}
