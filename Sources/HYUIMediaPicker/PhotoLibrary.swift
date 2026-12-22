import UIKit
import Photos

/// 网格及左右翻页共用惰性结果集。只有「已选预览」需要展开少量资源。
enum PickerPhotos {
    case album(PHFetchResult<PHAsset>)
    case selected([PHAsset])

    var count: Int {
        switch self {
        case let .album(result): return result.count
        case let .selected(items): return items.count
        }
    }

    subscript(index: Int) -> PHAsset {
        switch self {
        case let .album(result): return result.object(at: index)
        case let .selected(items): return items[index]
        }
    }
}

struct PickerLibrary {
    let albums: [PHAssetCollection]
    let current: PHAssetCollection?
    let photos: PickerPhotos
    let accessible: Set<String>

    private static func options() -> PHFetchOptions {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        return options
    }

    private static func fetchAlbums() -> [PHAssetCollection] {
        var groups: [PHAssetCollection] = []
        for type in [PHAssetCollectionType.smartAlbum, .album] {
            let collections = PHAssetCollection.fetchAssetCollections(with: type, subtype: .any, options: nil)
            collections.enumerateObjects { collection, _, _ in
                if collection.assetCollectionSubtype == .smartAlbumUserLibrary ||
                    collection.assetCollectionSubtype == .smartAlbumAllHidden { return }
                let query = Self.options()
                query.fetchLimit = 1
                guard PHAsset.fetchAssets(in: collection, options: query).firstObject != nil else { return }
                groups.append(collection)
            }
        }
        return groups
    }

    /// 相册枚举与权限过滤均在工作队列完成。仅切换相册时复用原有目录。
    init(albumID: String?, cachedAlbums: [PHAssetCollection]?, selection: [String]) {
        let groups = cachedAlbums ?? Self.fetchAlbums()
        albums = groups
        current = groups.first { $0.localIdentifier == albumID }
        if let current {
            photos = .album(PHAsset.fetchAssets(in: current, options: Self.options()))
        } else {
            photos = .album(PHAsset.fetchAssets(with: .image, options: Self.options()))
        }
        accessible = Set(Self.orderedAssets(selection).map(\.localIdentifier))
    }

    static func orderedAssets(_ identifiers: [String]) -> [PHAsset] {
        guard !identifiers.isEmpty else { return [] }
        let result = PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: options())
        var assets: [String: PHAsset] = [:]
        result.enumerateObjects { asset, _, _ in assets[asset.localIdentifier] = asset }
        return identifiers.compactMap { assets[$0] }
    }
}

/// 取消复用前的请求，并忽略已排到主线程的旧缩略图、下载进度和错误。
final class PickerImageView: UIImageView {
    private var requestID = PHInvalidImageRequestID
    private var generation = 0
    private var manager: PHImageManager?
    private var key: String?
    private var size: CGSize = .zero
    private var network = false

    deinit {
        if requestID != PHInvalidImageRequestID { manager?.cancelImageRequest(requestID) }
    }

    func clear() {
        generation += 1
        if requestID != PHInvalidImageRequestID { manager?.cancelImageRequest(requestID) }
        requestID = PHInvalidImageRequestID
        key = nil
        image = nil
    }

    func load(_ asset: PHAsset, manager: PHImageManager, pixels: CGSize, preview: Bool = false,
              allowNetwork: Bool = true,
              progress: ((Double) -> Void)? = nil, finished: ((Bool) -> Void)? = nil) {
        guard pixels.width > 0, pixels.height > 0,
              asset.localIdentifier != key || size != pixels || network != allowNetwork else { return }
        clear()
        self.manager = manager
        key = asset.localIdentifier
        size = pixels
        network = allowNetwork
        let ticket = generation
        let options = PHImageRequestOptions()
        options.resizeMode = .fast
        options.deliveryMode = .opportunistic
        options.isNetworkAccessAllowed = allowNetwork
        if let progress {
            options.progressHandler = { [weak self] fraction, _, _, _ in
                DispatchQueue.main.async {
                    guard let self, self.generation == ticket else { return }
                    progress(fraction)
                }
            }
        }
        requestID = manager.requestImage(for: asset, targetSize: pixels, contentMode: preview ? .aspectFit : .aspectFill,
                                         options: options) { [weak self] image, info in
            let degraded = info?[PHImageResultIsDegradedKey] as? Bool == true
            let failed = info?[PHImageErrorKey] != nil || info?[PHImageCancelledKey] as? Bool == true
            DispatchQueue.main.async {
                guard let self, self.generation == ticket else { return }
                if let image { self.image = image }
                guard !degraded || failed else { return }
                self.generation += 1
                self.requestID = PHInvalidImageRequestID
                finished?(image != nil && !failed)
            }
        }
    }
}
