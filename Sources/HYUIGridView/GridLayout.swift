import UIKit

/// 纵向网格的列数和高度规则。比例为宽除以高，无效比例回退到正方形。
public enum HYGridLayout: Equatable {
    /// 固定列数，至少一列。
    case columns(Int, aspectRatio: CGFloat = 1)
    /// 根据容器可用宽度和列间距自动换列，最窄时保留一列。
    case adaptive(minimumWidth: CGFloat, aspectRatio: CGFloat = 1)
    /// 固定列数和高度，适合工具面板。
    case fixed(columns: Int, height: CGFloat)
}

/// 分组的全宽标题或尾注。仅在进入视口时创建。
public final class HYGridSupplementary {
    let height: CGFloat
    let makeView: () -> UIView

    /// 高度以点为单位。不同分组应分别返回新的视图。
    public init(height: CGFloat, makeView: @escaping () -> UIView) {
        self.height = height.gridLength
        self.makeView = makeView
    }
}

/// 一组连续的数据，所有组中的业务 ID 必须全局唯一。
public struct HYGridSection<Model> {
    let items: [Model]
    let header: HYGridSupplementary?
    let footer: HYGridSupplementary?

    /// 组头和组尾均可省略。
    public init(
        items: [Model], header: HYGridSupplementary? = nil, footer: HYGridSupplementary? = nil
    ) {
        self.items = items
        self.header = header
        self.footer = footer
    }
}

extension CGFloat {
    fileprivate var gridLength: CGFloat { isFinite ? Swift.min(1_000_000, Swift.max(0, self)) : 0 }
}

/// 每组只保存范围与垂直起点，避免为所有单元分配布局对象。
struct GridGeometry {
    struct Group {
        let range: Range<Int>
        let top: CGFloat
        let start: CGFloat
        let end: CGFloat
        let bottom: CGFloat
    }

    let columns: Int
    let width: CGFloat
    let height: CGFloat
    let stride: CGFloat
    let spacing: CGFloat
    let left: CGFloat
    let available: CGFloat
    let rtl: Bool
    let scale: CGFloat
    let pinned: Bool
    let groups: [Group]
    let contentHeight: CGFloat

    init<Model>(
        width: CGFloat, scale: CGFloat, rtl: Bool, layout: HYGridLayout,
        insets: NSDirectionalEdgeInsets, itemSpacing: CGFloat, lineSpacing: CGFloat,
        sections: [HYGridSection<Model>], pinned: Bool
    ) {
        self.scale = max(1, scale)
        self.rtl = rtl
        self.pinned = pinned
        let leading = insets.leading.gridLength
        let trailing = insets.trailing.gridLength
        left = rtl ? trailing : leading
        available = max(0, width.gridLength - leading - trailing)
        let gap = itemSpacing.gridLength
        let count: Int
        let ratio: CGFloat
        var fixed: CGFloat?
        switch layout {
        case .columns(let value, let aspect):
            count = value
            ratio = aspect
        case .adaptive(let minimum, let aspect):
            count = Int((available + gap) / (max(1, minimum.gridLength) + gap))
            ratio = aspect
        case .fixed(let value, let height):
            count = value
            fixed = height.gridLength
            ratio = 1
        }
        // 极窄窗口先压缩间距，单列至少有一个点，避免除零和无界节点分配。
        columns = max(1, min(count, Int(available)))
        let spaces = CGFloat(columns - 1)
        spacing = min(gap, max(0, available - CGFloat(columns)) / max(1, spaces))
        self.width = (available - spaces * spacing) / CGFloat(columns)
        let aspect = ratio.isFinite && ratio > 0 ? ratio : 1
        height = max(1, fixed ?? min(1_000_000, self.width / aspect))
        let line = lineSpacing.gridLength
        stride = height + line
        var offset = 0
        var y = insets.top.gridLength
        var result: [Group] = []
        for section in sections {
            let start = y + (section.header?.height ?? 0)
            let rows = (section.items.count + columns - 1) / columns
            let end = start + max(0, CGFloat(rows) * stride - line)
            let bottom = end + (section.footer?.height ?? 0)
            let range = offset..<(offset + section.items.count)
            result.append(Group(range: range, top: y, start: start, end: end, bottom: bottom))
            offset = range.upperBound
            y = bottom + line
        }
        groups = result
        contentHeight = (result.last?.bottom ?? 0) + insets.bottom.gridLength
    }

    // 行与组均按顺序排列，二分直接定位首个可能相交的分组。
    func firstGroup(where matches: (Group) -> Bool) -> Int {
        var lower = 0
        var upper = groups.count
        while lower < upper {
            let mid = lower + (upper - lower) / 2
            if matches(groups[mid]) { upper = mid } else { lower = mid + 1 }
        }
        return lower
    }

    func group(at index: Int) -> Group {
        groups[firstGroup { $0.range.upperBound > index }]
    }

    func frame(at index: Int, in group: Group) -> CGRect {
        let local = index - group.range.lowerBound
        let x = CGFloat(local % columns) * (width + spacing)
        let y = group.start + CGFloat(local / columns) * stride
        // 分别对齐两端，避免多列累积舍入误差。
        let start = (x * scale).rounded() / scale
        let end = ((x + width) * scale).rounded() / scale
        return CGRect(
            x: left + (rtl ? available - end : start), y: y, width: end - start, height: height)
    }

    func visibleGroups(in rect: CGRect) -> Range<Int> {
        guard !rect.isEmpty, available > 0 else { return 0..<0 }
        let start = firstGroup { $0.bottom > rect.minY }
        var end = start
        while end < groups.count && groups[end].top < rect.maxY { end += 1 }
        return start..<end
    }

    func visibleItems(in rect: CGRect, groups range: Range<Int>) -> Range<Int> {
        guard let first = range.first, let last = range.last else { return 0..<0 }
        let head = groups[first]
        let tail = groups[last]
        let top = pinned ? min(head.bottom, rect.minY + head.start - head.top) : rect.minY
        let firstRow = max(0, Int(floor((top - head.start - height) / stride)) + 1)
        let endRow = max(0, Int(ceil((rect.maxY - tail.start) / stride)))
        let start = min(head.range.upperBound, head.range.lowerBound + firstRow * columns)
        let end = min(tail.range.upperBound, tail.range.lowerBound + endRow * columns)
        return start..<max(start, end)
    }
}
