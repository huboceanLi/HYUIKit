import Foundation

/// 串行执行列表事务。下一笔推迟到主队列，避免同步完成的事务递归进入布局。
final class HYListViewTransactionQueue {
    typealias Transaction = (@escaping () -> Void) -> Void

    private var pending: [Transaction] = []
    var transactionCompleted: () -> Void = {}

    func addTransaction(_ transaction: @escaping Transaction) {
        precondition(Thread.isMainThread)
        pending.append(transaction)
        if pending.count == 1 {
            startNext()
        }
    }

    private func startNext() {
        guard let transaction = pending.first else { return }
        transaction { [weak self] in
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.transactionCompleted()
                self.pending.removeFirst()
                self.startNext()
            }
        }
    }
}
