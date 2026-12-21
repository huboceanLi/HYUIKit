import HYAsyncDisplayKit
import HYSwiftSignalKit
import HYUIKitRuntimeUtils
import Testing
import UIKit

@testable import HYUIListView

/// 覆盖独立安装后的节点接口、可见范围和增量布局。
struct HYListViewContractTests {
    @MainActor
    @Test("空列表的初始可见范围为空")
    func createsProjectOwnedListImplementation() {
        let list: any HYListViewProtocol = HYListViewNode()

        #expect(list.edgeEffectExtension == 0)
        #expect(list.displayedItemRange.visibleRange == nil)
    }

    @Test("普通条目默认不贴边")
    func itemDoesNotPinToEdgeByDefault() {
        let item = HYListViewContractItem()

        #expect(!item.pinToEdgeWithInset)
    }

    @MainActor
    @Test("删除时先移除原节点，再收拢占位空间")
    func deletionCollapsesAnEmptyPlaceholder() async throws {
        let list = HYListViewNode()
        list.useMainQueueTransactions = true
        let rows = (0..<3).map {
            HYListViewInsertItem(
                index: $0, previousIndex: nil, item: HYListViewContractItem(), directionHint: nil)
        }
        let viewport = HYListViewUpdateSizeAndInsets(
            size: CGSize(width: 320, height: 100),
            insets: .zero, duration: 0, curve: .standard(duration: nil))
        await withCheckedContinuation { continuation in
            list.transaction(
                deleteIndices: [], insertIndicesAndItems: rows, updateIndicesAndItems: [],
                options: [.synchronous], updateSizeAndInsets: viewport, updateOpaqueState: nil
            ) { _ in
                continuation.resume()
            }
        }
        let old = try #require(list.itemNodeAtIndex(1))
        let oldHeight = old.apparentHeight
        #expect(oldHeight > 0)
        await withCheckedContinuation { continuation in
            list.transaction(
                deleteIndices: [.init(index: 1, directionHint: nil, removal: .collapseEmptySpace)],
                insertIndicesAndItems: [], updateIndicesAndItems: [],
                options: [.synchronous, .animateInsertion], updateOpaqueState: nil
            ) { _ in
                continuation.resume()
            }
        }

        #expect(old.supernode == nil)
        var placeholders: [HYListViewTempItemNode] = []
        list.forEachRemovedItemNode {
            if let node = $0 as? HYListViewTempItemNode { placeholders.append(node) }
        }
        #expect(placeholders.count == 1)
        let placeholder = try #require(placeholders.first)
        let collapse = try #require(placeholder.animationForKey("apparentHeight"))
        #expect(collapse.from as? CGFloat == oldHeight)
        #expect(collapse.to as? CGFloat == 0)
        #expect(collapse.duration == 0.4 * animationDurationFactorImpl())
        // 直接按动画时间采样，允许列表把高度向下取整到屏幕像素。
        for progress: CGFloat in [0.125, 0.25, 0.5] {
            collapse.applyAt(collapse.startTime + collapse.duration * Double(progress))
            let expected = oldHeight * (1 - hyListViewAnimationCurveSystem(progress))
            #expect(abs(placeholder.apparentHeight - expected) < 1)
        }
    }

    @MainActor
    @Test("批量筛选与插入后，保留行沿用原节点，更新行收到新内容")
    func changesPreserveLoadedNodes() async throws {
        let list = HYListViewNode()
        list.useMainQueueTransactions = true
        let viewport = HYListViewUpdateSizeAndInsets(
            size: CGSize(width: 320, height: 160), insets: .zero, duration: 0,
            curve: .standard(duration: nil))
        func insertion(_ index: Int) -> HYListViewInsertItem {
            HYListViewInsertItem(
                index: index, previousIndex: nil, item: HYListViewContractItem(), directionHint: nil
            )
        }
        await withCheckedContinuation { continuation in
            list.transaction(
                deleteIndices: [], insertIndicesAndItems: (0..<5).map(insertion),
                updateIndicesAndItems: [], options: [.synchronous, .lowLatency],
                updateSizeAndInsets: viewport, updateOpaqueState: nil
            ) { _ in continuation.resume() }
        }
        let original = try #require(list.itemNodeAtIndex(3))
        let replacement = HYListViewContractItem()
        // 从 A B C D E 删除 A C E，再在 B D 之间和末尾各插入一行。
        await withCheckedContinuation { continuation in
            list.transaction(
                deleteIndices: [0, 2, 4].map { .init(index: $0, directionHint: nil) },
                insertIndicesAndItems: [insertion(1), insertion(3)],
                updateIndicesAndItems: [
                    .init(index: 2, previousIndex: 3, item: replacement, directionHint: nil)
                ],
                options: [.synchronous, .lowLatency], updateOpaqueState: nil
            ) { _ in continuation.resume() }
        }
        #expect(list.itemNodeAtIndex(2) === original)
        #expect(list.itemNodeAtIndex(3) != nil)
        #expect(list.itemNodeAtIndex(4) == nil)
        #expect(replacement.updatedWidths == [320])
    }

    /// 首屏输入区收窄时，倒置列表最上方的消息要在开启翻页预载前完成布局。
    @MainActor
    @Test("聊天首屏覆盖透明导航区域，不改变最新消息锚点")
    func initialHistoryCoversNavigationAfterInsetChange() async throws {
        // 使用详情页首屏的倒置列表和最小缓冲。
        let list = HYListViewNode()
        list.rotated = true
        list.synchronizesFrameWithLayout = true
        list.preloadPages = false
        // 每行高 8 点，消息总量大于两次布局的视口。
        let rows = (0..<48).map {
            HYListViewInsertItem(
                index: $0, previousIndex: nil, item: HYListViewContractItem(), directionHint: nil)
        }
        // 倒置坐标的 top 对应输入区，bottom 对应透明导航区。
        for (step, inputHeight) in [CGFloat(64), 16].enumerated() {
            let viewport = HYListViewUpdateSizeAndInsets(
                size: CGSize(width: 320, height: 128),
                insets: UIEdgeInsets(top: inputHeight, left: 0, bottom: 32, right: 0),
                duration: 0, curve: .standard(duration: nil))
            await withCheckedContinuation { continuation in
                list.transaction(
                    deleteIndices: [], insertIndicesAndItems: step == 0 ? rows : [],
                    updateIndicesAndItems: [], options: [.synchronous, .lowLatency],
                    updateSizeAndInsets: viewport, updateOpaqueState: nil
                ) { _ in
                    continuation.resume()
                }
            }
            // 贴底位置和导航背后的消息同时就绪，导航下方的行不计入正文可见范围。
            let latest = try #require(list.itemNodeAtIndex(0))
            let lastIndex = Int((viewport.size.height - inputHeight) / 8) - 1
            let behindTitle = try #require(list.itemNodeAtIndex(lastIndex))
            #expect(latest.apparentFrame.minY == inputHeight)
            #expect(behindTitle.apparentFrame.maxY == viewport.size.height)
            #expect(!list.itemNodeVisibleInsideInsets(behindTitle))
            #expect(!list.preloadPages && list.itemNodeAtIndex(rows.count - 1) == nil)
        }
    }

    /// 详情宽度往返变化时，每个可见条目都要更新，且同步完成回调不会嵌套下一条测量。
    @MainActor
    @Test("切换详情宽度时同步布局逐条完成")
    func resizingCompletesEachItemBeforeMeasuringTheNext() async {
        let list = HYListViewNode()
        let item = HYListViewContractItem()
        let rows = (0..<48).map {
            HYListViewInsertItem(index: $0, previousIndex: nil, item: item, directionHint: nil)
        }

        for (step, width) in [CGFloat(360), 520, 360].enumerated() {
            item.updatedWidths.removeAll()
            let viewport = HYListViewUpdateSizeAndInsets(
                size: CGSize(width: width, height: 800), insets: .zero, duration: 0,
                curve: .standard(duration: nil)
            )
            await withCheckedContinuation { continuation in
                list.transaction(
                    deleteIndices: [], insertIndicesAndItems: step == 0 ? rows : [],
                    updateIndicesAndItems: [], options: [.synchronous, .lowLatency],
                    updateSizeAndInsets: viewport, updateOpaqueState: nil
                ) { _ in
                    continuation.resume()
                }
            }
            if step > 0 {
                #expect(item.updatedWidths == Array(repeating: width, count: rows.count))
                #expect(item.maxDepth == 1)
            }
        }
    }
}

/// 以固定行高同步完成测量，记录同一事务内条目更新的嵌套深度。
private final class HYListViewContractItem: HYListViewItem {
    /// 当前未返回的测量回调数及其峰值。
    private var depth = 0
    private(set) var maxDepth = 0
    /// 记录每次测量实际收到的可用宽度。
    var updatedWidths: [CGFloat] = []

    /// 协议夹具不向相邻行发布布局依赖。
    var neighborDescriptor: HYAnyEquatable { .noNeighborInfluence }

    /// 生成足够矮的行，使所有条目都在测试视口内。
    func nodeConfiguredForParams(
        async: @escaping (@escaping () -> Void) -> Void,
        params: HYListViewItemLayoutParams,
        synchronousLoads: Bool,
        neighbors: HYListViewItemNeighbors,
        completion:
            @escaping (
                HYListViewItemNode,
                @escaping () -> (Signal<Void, NoError>?, (HYListViewItemApply) -> Void)
            ) -> Void
    ) {
        let node = HYListViewItemNode(layerBacked: false)
        node.contentSize = CGSize(width: params.width, height: 8)
        completion(node, { (nil, { _ in }) })
    }

    /// 在回调返回前保留深度，能检测下一条是否从本条的栈上启动。
    func updateNode(
        async: @escaping (@escaping () -> Void) -> Void,
        node: @escaping () -> HYListViewItemNode,
        params: HYListViewItemLayoutParams,
        neighbors: HYListViewItemNeighbors,
        animation: HYListViewItemUpdateAnimation,
        completion:
            @escaping (HYListViewItemNodeLayout, @escaping (HYListViewItemApply) -> Void) -> Void
    ) {
        depth += 1
        defer { depth -= 1 }
        maxDepth = max(maxDepth, depth)
        updatedWidths.append(params.width)
        completion(
            HYListViewItemNodeLayout(
                contentSize: CGSize(width: params.width, height: 8), insets: .zero), { _ in })
    }
}
