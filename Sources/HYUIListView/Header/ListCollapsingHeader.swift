import UIKit

/// 独立的占位行和业务行不共用标识。真正的顶部视图留在容器中，翻页时不会跟着横移。
struct ListHeaderSpace: Identifiable, Equatable {
    let id = 0
    let height: CGFloat

    func makeItem() -> HYListViewItem {
        HostedListItem(
            model: self, header: nil,
            row: ListRowContent(
                height: { space, _ in space.height },
                makeView: { UIView() }, configure: { _, _ in }))
    }
}

/// 普通列表和分段列表共享的顶部布局。仅在输入变化时测量，滚动期间只移动已有视图。
final class ListCollapsingHeader: UIView {
    private(set) var content: UIView?
    private(set) var travel: CGFloat = 0
    private(set) var pinned: CGFloat = 0
    private(set) var offset: CGFloat = 0
    private var explicitHeight: CGFloat?
    private var requestedPinned: CGFloat = 0
    private var measuredSize: CGSize?
    var onProgress: ((CGFloat) -> Void)?
    var progress: CGFloat { travel > 0 ? offset / travel : 0 }

    func configure(_ view: UIView?, height: CGFloat?, pinnedHeight: CGFloat) {
        if content !== view {
            content?.removeFromSuperview()
            content = view
            if let view { addSubview(view) }
        }
        clipsToBounds = true
        isHidden = view == nil
        explicitHeight = height
        requestedPinned = pinnedHeight.isFinite ? max(0, pinnedHeight) : 0
        invalidate()
    }

    func invalidate() {
        measuredSize = nil
        superview?.setNeedsLayout()
    }

    func measure(in size: CGSize) {
        guard measuredSize != size else { return }
        measuredSize = size
        let previous = progress
        let height = content.map { measuredHeight(of: $0, width: size.width) } ?? 0
        // 即使窗口很矮，也留出一行可拖动的区域。
        pinned = min(requestedPinned, height, max(0, size.height - 44))
        travel = height - pinned
        offset = travel * previous
        frame = CGRect(x: 0, y: 0, width: size.width, height: height - offset)
        content?.frame = CGRect(x: 0, y: -offset, width: size.width, height: height)
        if progress != previous { onProgress?(progress) }
    }

    private func measuredHeight(of view: UIView, width: CGFloat) -> CGFloat {
        if let explicitHeight, explicitHeight.isFinite { return max(0, explicitHeight) }
        // 这里只测量业务传入的自适应内容，不为页头或列表安装约束。
        let size = CGSize(width: width, height: UIView.layoutFittingCompressedSize.height)
        let height = view.systemLayoutSizeFitting(
            size, withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height
        if height.isFinite, height > 0 { return ceil(height) }
        let fitted = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
            .height
        if fitted.isFinite, fitted > 0, fitted < .greatestFiniteMagnitude { return ceil(fitted) }
        return max(0, view.bounds.height)
    }

    func move(to distance: CGFloat) {
        let next = min(travel, max(0, distance))
        guard offset != next else { return }
        offset = next
        frame.size.height = pinned + travel - offset
        content?.frame.origin.y = -offset
        onProgress?(progress)
    }
}
