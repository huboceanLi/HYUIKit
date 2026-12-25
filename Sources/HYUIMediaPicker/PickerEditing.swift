import UIKit
import Photos
import HYUIDesign
#if HY_PICKER_EDITING && canImport(HYUIImageEditor)
    import HYUIImageEditor
#endif

/// 选择器只读取编辑后的图与重置状态，草稿由选装的适配层维护。
struct PickerEditOutput {
    let image: UIImage
    let isEdited: Bool
    #if HY_PICKER_EDITING && canImport(HYUIImageEditor)
        let draft: HYImageEditor.Draft
    #endif
}

public extension HYMediaPicker {
    struct Item {
        /// 相册原始资源。选择器不会覆盖它。
        public let asset: PHAsset
        /// 未编辑或已重置时为 nil。需上传编辑结果时优先读取此图。
        public var editedImage: UIImage? { output?.image }
        let output: PickerEditOutput?
    }

    enum EditingResult {
        case selected([Item])
        case cancelled
        case unavailable
    }

    /// 预览页显示编辑入口。成功编辑后自动选中，取消编辑保留上次结果。
    /// 需安装 HYUIMediaPicker/Editing。未安装时直接回调 unavailable，不申请相册权限。
    /// previous 提供上次的图片及草稿。如果指定了 selectedIdentifiers，以其顺序为准。
    /// 编辑图最长边默认 2048 像素，允许 1...4096。原有 show 仍只返回 PHAsset。
    @MainActor
    static func showEditing(from host: UIViewController, configuration: Configuration = .init(),
                            previous: [Item] = [], maximumPixelSize: Int = 2048,
                            context: HYDesignContext? = nil, design: HYDesign? = nil,
                            completion: @escaping (EditingResult) -> Void) {
        #if HY_PICKER_EDITING && canImport(HYUIImageEditor)
            let edits = PickerEdits(previous: previous, maximumPixelSize: maximumPixelSize)
            let ids =
                configuration.selectedIdentifiers.isEmpty
                ? previous.map(\.asset.localIdentifier) : configuration.selectedIdentifiers
            let options = Configuration(
                maximumCount: configuration.maximumCount, selectedIdentifiers: ids)
            present(
                from: host, configuration: options, context: context, design: design, edits: edits
            ) { result in
                switch result {
                case .selected(let assets):
                    let items = assets.map { asset in
                        Item(asset: asset, output: edits.outputs[asset.localIdentifier])
                    }
                    completion(.selected(items))
                case .cancelled: completion(.cancelled)
                case .unavailable: completion(.unavailable)
                }
            }
        #else
            completion(.unavailable)
        #endif
    }
}

@MainActor
final class PickerEdits {
    let limit: Int
    var outputs: [String: PickerEditOutput] = [:]

    init(previous: [HYMediaPicker.Item], maximumPixelSize: Int) {
        limit = min(4096, max(1, maximumPixelSize))
        for item in previous { outputs[item.asset.localIdentifier] = item.output }
    }

    func keep(_ identifiers: [String]) {
        let allowed = Set(identifiers)
        outputs = outputs.filter { allowed.contains($0.key) }
    }
}

/// 编辑输入从 PhotoKit 独立加载，避免把预览缩略图当作原图。翻页、离开和权限变化会使请求失效。
@MainActor
final class EditorImageRequest {
    private var request = PHInvalidImageRequestID
    private var generation = 0
    var active: Bool { request != PHInvalidImageRequestID }

    deinit {
        if request != PHInvalidImageRequestID { PHImageManager.default().cancelImageRequest(request) }
    }

    func cancel() {
        generation += 1
        if active { PHImageManager.default().cancelImageRequest(request) }
        request = PHInvalidImageRequestID
    }

    func load(_ asset: PHAsset, limit: Int, completion: @escaping (UIImage?) -> Void) {
        cancel()
        let ticket = generation
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .exact
        options.isNetworkAccessAllowed = true
        let side = CGFloat(min(4096, max(2048, limit)))
        request = PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: side, height: side),
            contentMode: .aspectFit, options: options) { [weak self] image, info in
            guard info?[PHImageResultIsDegradedKey] as? Bool != true else { return }
            DispatchQueue.main.async {
                guard let self, self.generation == ticket else { return }
                self.request = PHInvalidImageRequestID
                self.generation += 1
                completion(image)
            }
        }
    }
}
