import Foundation
import CoreGraphics

/// 纯几何计算。只返回能看到的队首消息，避免竖排后跑出键盘上方的连续区域。
enum ToastLayout {
    // 卡片测量、子视图排版和队列可用高度共用同一组尺寸。
    static let padding: CGFloat = 12
    static let iconSize: CGFloat = 24
    static let contentSpacing: CGFloat = 8
    static let minimumHeight = iconSize + 2 * padding

    struct Item {
        let naturalWidth: CGFloat
        let fillsLine: Bool
        let requiresLine: Bool
        let height: (CGFloat) -> CGFloat
    }

    static func frames(in size: CGSize, spacing: CGFloat, alignment: CGFloat,
                       items: [Item], allowsRow: Bool) -> [CGRect] {
        let gap: CGFloat = 8
        let width = size.width - 32
        guard !items.isEmpty, width >= 44, size.height >= minimumHeight else { return [] }
        let limit = min(400, width)
        let inset = min(spacing, size.height - minimumHeight)
        let available = size.height - inset
        // 较窄窗口中，超长文案先换行。旋转或收起键盘后重新尝试并排。
        for count in (1...items.count).reversed() {
            let batch = items.prefix(count)
            let gaps = CGFloat(count - 1) * gap
            let total = batch.reduce(gaps) { $0 + max(44, $1.naturalWidth) }
            let row = count > 1 && allowsRow && total <= width &&
                batch.allSatisfy { !$0.requiresLine && $0.naturalWidth <= limit }
            let sizes = batch.map { item -> CGSize in
                let w = !row && item.fillsLine ? limit : min(limit, max(44, item.naturalWidth))
                return CGSize(width: w, height: item.height(w))
            }
            let height = row ? (sizes.map(\.height).max() ?? 0) : sizes.reduce(gaps) { $0 + $1.height }
            guard height <= available || count == 1 else { continue }
            let groupHeight = min(height, available)
            var y = (size.height - groupHeight) * alignment + inset * (1 - 2 * alignment)
            var x = (size.width - total) / 2
            return sizes.map { card in
                let h = min(card.height, available)
                if row {
                    defer { x += card.width + gap }
                    return CGRect(x: x, y: y + (groupHeight - h) / 2, width: card.width, height: h)
                }
                defer { y += h + gap }
                return CGRect(x: (size.width - card.width) / 2, y: y, width: card.width, height: h)
            }
        }
        return []
    }
}
