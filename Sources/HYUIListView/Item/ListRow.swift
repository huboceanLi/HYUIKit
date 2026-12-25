import UIKit

/// 一种行的注册。每种样式创建一次，列表只在同一份注册内复用视图。
public final class HYListRow<Model> {
    let content: ListRowContent<Model, UIView>

    /// 高度按实际内容宽度测量。prepareForReuse 在旧视图退回池之前执行，用于取消任务和清理状态。
    public init<View: UIView>(
        height: @escaping (Model, CGFloat) -> CGFloat = { _, _ in 52 },
        makeView: @escaping () -> View,
        prepareForReuse: @escaping (View) -> Void = { _ in },
        configure: @escaping (View, Model) -> Void
    ) {
        content = ListRowContent<Model, UIView>(
            height: height, makeView: makeView,
            configure: { view, model in
                guard let view = view as? View else { return }
                configure(view, model)
            },
            prepareForReuse: { view in
                guard let view = view as? View else { return }
                prepareForReuse(view)
            })
    }
}

/// 单类型列表也使用同一份创建、测量和绑定逻辑，但无需分配复用池。
final class ListRowContent<Model, Content: UIView> {
    let height: (Model, CGFloat) -> CGFloat
    let makeView: () -> Content
    let configure: (Content, Model) -> Void
    let prepareForReuse: (Content) -> Void

    init(
        height: @escaping (Model, CGFloat) -> CGFloat,
        makeView: @escaping () -> Content,
        configure: @escaping (Content, Model) -> Void,
        prepareForReuse: @escaping (Content) -> Void = { _ in }
    ) {
        self.height = height
        self.makeView = makeView
        self.configure = configure
        self.prepareForReuse = prepareForReuse
    }
}

/// 每个列表独享，限制总数而非每种类型各存一份。存入注册本身，避免对象地址重用后认错类型。
final class ListRowPool<Model, Content: UIView> {
    typealias Registration = ListRowContent<Model, Content>
    private var idle: [(registration: Registration, view: Content)] = []
    private let limit: Int

    init(limit: Int) {
        self.limit = min(64, max(0, limit))
    }

    func dequeue(_ registration: Registration) -> Content {
        guard let index = idle.lastIndex(where: { $0.registration === registration }) else {
            return registration.makeView()
        }
        return idle.remove(at: index).view
    }

    func retire(_ view: Content, registration: Registration, swipe: ListSwipeRow?) {
        // 一笔事务可能先移除又插入节点。等旧展示回调结束后再清理，避免同一视图同时代表两行。
        DispatchQueue.main.async { [weak self] in
            swipe?.unbind()
            view.removeFromSuperview()
            registration.prepareForReuse(view)
            guard let self, self.limit > 0 else { return }
            if self.idle.count == self.limit { self.idle.removeFirst() }
            self.idle.append((registration, view))
        }
    }
}
