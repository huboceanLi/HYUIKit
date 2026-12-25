#if canImport(HYUIMediaPicker)
import UIKit
import Photos
import HYUIKit
import HYUIMediaPicker

final class MediaPickerGallery: GalleryPage {
    override var updatesInPlace: Bool { true }
    private var results: [PHAsset] = []
    private var previous: [HYMediaPicker.Item] = []
    private var requests: [PHImageRequestID] = []

    deinit { requests.forEach { PHImageManager.default().cancelImageRequest($0) } }

    override func render() {
        nav.configure(title: "HYMediaPicker", scroll: .fixed)
        addThemeControls()
        section("图片选择", [
            row("选择并编辑图片", icon: "pencil.tip.crop.circle", subtitle: "点大图下方的工具，编辑完成后自动选中") { [weak self] _ in
                self?.pickEditing()
            },
            row("单选图片", icon: "photo", subtitle: "选择另一张会替换之前的选择") { [weak self] _ in self?.pick(1) },
            row("多选图片", icon: "photo.on.rectangle.angled", subtitle: "最多 9 张 · 再次打开保留选择顺序") { [weak self] _ in
                self?.pick(9)
            },
            row("测试选择上限", icon: "2.circle", subtitle: "最多 2 张 · 横滑连选或取消") { [weak self] _ in self?.pick(2) },
            hint("点圆圈选择，点图片预览。双指缩放网格，点顶部切换相册。")
        ])
        if results.isEmpty {
            section("选择结果", [hint("完成选择后，这里会按顺序显示缩略图。")])
        } else {
            let thumbnails = ResultThumbnails(count: results.count)
            for (position, asset) in results.enumerated() {
                let image = thumbnails.images[position]
                settings.context.bind(image) { image, snapshot, _ in
                    image.backgroundColor = snapshot.design.color(.canvas)
                    image.accessibilityLabel = snapshot.text("hy.picker.photo") + " \(position + 1)"
                }
                if let edited = previous.first(where: { $0.asset.localIdentifier == asset.localIdentifier })?.editedImage {
                    image.image = edited
                    continue
                }
                let options = PHImageRequestOptions()
                options.isNetworkAccessAllowed = true
                let id = PHImageManager.default().requestImage(for: asset,
                    targetSize: CGSize(width: 480, height: 480), contentMode: .aspectFill, options: options) { [weak image] value, _ in
                    DispatchQueue.main.async { image?.image = value }
                }
                requests.append(id)
            }
            section("选择结果", [thumbnails, row("清空选择", icon: "trash") { [weak self] _ in self?.showResults([]) }])
        }
    }

    private func pickEditing() {
        let config = HYMediaPicker.Configuration(selectedIdentifiers: results.map(\.localIdentifier))
        HYMediaPicker.showEditing(from: self, configuration: config, previous: previous) { [weak self] result in
            switch result {
            case let .selected(items): self?.showResults(items.map(\.asset), edited: items)
            case .cancelled: break
            case .unavailable: self?.notify("无法打开图片选择器")
            }
        }
    }

    private func pick(_ limit: Int) {
        let config = HYMediaPicker.Configuration(maximumCount: limit, selectedIdentifiers: results.map(\.localIdentifier))
        HYMediaPicker.show(from: self, configuration: config) { [weak self] result in
            switch result {
            case let .selected(assets): self?.showResults(assets)
            case .cancelled: break
            case .unavailable: self?.notify("无法打开图片选择器")
            }
        }
    }

    private func showResults(_ items: [PHAsset], edited: [HYMediaPicker.Item] = []) {
        previous = edited
        requests.forEach { PHImageManager.default().cancelImageRequest($0) }
        requests.removeAll()
        results = items
        refresh()
    }
}

private final class ResultThumbnails: UIView {
    let images: [UIImageView]
    init(count: Int) {
        images = (0..<count).map { _ in UIImageView() }
        super.init(frame: .zero)
        for image in images {
            image.clipsToBounds = true
            image.contentMode = .scaleAspectFill
            image.layer.cornerRadius = 10
            image.isAccessibilityElement = true
            addSubview(image)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private var side: CGFloat { max(0, (bounds.width - 12) / 3) }
    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: CGFloat((images.count + 2) / 3) * (side + 6))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        for (index, image) in images.enumerated() {
            let column = rtl ? 2 - index % 3 : index % 3
            image.frame = CGRect(x: CGFloat(column) * (side + 6), y: CGFloat(index / 3) * (side + 6),
                                 width: side, height: side)
        }
        if bounds.height != intrinsicContentSize.height { invalidateIntrinsicContentSize() }
    }
}
#endif
