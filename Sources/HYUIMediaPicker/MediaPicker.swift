import UIKit
import Photos
import HYUIDesign

/// 从系统照片图库选择静态图片。每个弹层独立管理选择顺序和权限状态。
public enum HYMediaPicker {
    public struct Configuration: Equatable {
        /// 默认 9 张。传入 1 时点选新图会替换旧图，小于 1 按 1 处理。
        public let maximumCount: Int
        /// 恢复上次选择。打开后按原顺序过滤已删除、不可访问、非图片和重复项。
        public let selectedIdentifiers: [String]

        /// 作用于授权、空状态和选择操作文案。
        public var adjustsLineHeightForContent = true

        public init(maximumCount: Int = 9, selectedIdentifiers: [String] = []) {
            self.maximumCount = max(1, maximumCount)
            self.selectedIdentifiers = selectedIdentifiers
        }
    }

    public enum Result {
        /// 按点选顺序返回原始资源引用，调用方按需获取数据，包括 iCloud 中的照片。
        case selected([PHAsset])
        /// 点击取消或手势关闭。
        case cancelled
        /// 没有可展示的宿主，或 Info.plist 缺少相册用途声明。
        case unavailable
    }

    /// 从已在窗口中的控制器展示。权限拒绝、受限和空相册在选择器内处理。
    /// 展示失败时立即回调，否则在关闭后回调一次。默认跟随宿主，显式 context 优先于 design。
    @MainActor
    public static func show(from host: UIViewController, configuration: Configuration = .init(),
                            context: HYDesignContext? = nil, design: HYDesign? = nil,
                            completion: @escaping (Result) -> Void) {
        present(from: host, configuration: configuration, context: context, design: design, edits: nil, completion: completion)
    }

    @MainActor
    static func present(from host: UIViewController, configuration: Configuration,
                        context: HYDesignContext?, design: HYDesign?, edits: PickerEdits?,
                        completion: @escaping (Result) -> Void) {
        let usage = Bundle.main.object(forInfoDictionaryKey: "NSPhotoLibraryUsageDescription") as? String
        guard usage?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
              host.viewIfLoaded?.window != nil, host.presentedViewController == nil,
              !host.isBeingDismissed, !host.isMovingFromParent else {
            completion(.unavailable)
            return
        }
        let source = context ?? design.map { HYDesignContext(design: $0) } ?? host.view.hyDesignSource()
        let picker = PickerController(configuration: configuration, source: source, edits: edits)
        let navigation = PickerNavigation(rootViewController: picker)
        navigation.completion = completion
        navigation.modalPresentationStyle = edits == nil ? .pageSheet : .fullScreen
        navigation.view.hyInheritPresentationContext(from: source)
        navigation.sheetPresentationController?.prefersGrabberVisible = true
        navigation.presentationController?.delegate = navigation
        host.present(navigation, animated: true)
    }
}

/// 在模态容器上统一处理网格、预览和系统下拉退出，消除重复回调。
final class PickerNavigation: UINavigationController, UIAdaptivePresentationControllerDelegate {
    override var childForStatusBarStyle: UIViewController? { topViewController }
    var completion: ((HYMediaPicker.Result) -> Void)?

    func finish(_ result: HYMediaPicker.Result) {
        guard let callback = completion, !isBeingDismissed else { return }
        completion = nil
        (viewControllers.first as? PickerController)?.stop()
        dismiss(animated: true) { callback(result) }
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        guard presentationController.presentedViewController === self else { return }
        cancelIfNeeded()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || presentingViewController == nil { cancelIfNeeded() }
    }

    private func cancelIfNeeded() {
        guard let callback = completion else { return }
        completion = nil
        (viewControllers.first as? PickerController)?.stop()
        callback(.cancelled)
    }
}

/// 不用网格下标保存选择，切换相册和收到图库变化后仍能恢复原顺序。
struct PickerSelection {
    let limit: Int
    private(set) var ids: [String] = []

    init(limit: Int) { self.limit = max(1, limit) }

    mutating func restore(_ previous: [String], accessible: Set<String>) {
        var seen = Set<String>()
        ids = []
        for id in previous where accessible.contains(id) && seen.insert(id).inserted {
            ids.append(id)
            if ids.count == limit { break }
        }
    }

    func number(_ id: String) -> Int? { ids.firstIndex(of: id).map { $0 + 1 } }

    /// 横滑经过同一项多次时保持幂等。只有超出上限时返回 false。
    mutating func set(_ id: String, selected: Bool) -> Bool {
        if !selected {
            ids.removeAll { $0 == id }
        } else if !ids.contains(id) {
            if limit == 1 { ids = [id] }
            else if ids.count < limit { ids.append(id) }
            else { return false }
        }
        return true
    }
}
