#if canImport(HYUIMediaPicker)
import UIKit
import Photos
import HYUIKit
import HYUIMediaPicker

final class MediaPickerGallery: GalleryPage {
    override var updatesInPlace: Bool { true }
    private var results: [PHAsset] = []
    private var requests: [PHImageRequestID] = []

    deinit { requests.forEach { PHImageManager.default().cancelImageRequest($0) } }

    override func render() {
        nav.configure(title: "HYMediaPicker", scroll: .fixed)
        addThemeControls()
        section("图片选择", [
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
            var rows = [UIView]()
            for start in stride(from: 0, to: results.count, by: 3) {
                let line = UIStackView()
                line.spacing = 6
                line.distribution = .fillEqually
                for position in start ..< start + 3 {
                    let image = UIImageView()
                    image.clipsToBounds = true
                    image.contentMode = .scaleAspectFill
                    image.layer.cornerRadius = 10
                    image.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
                    image.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
                    line.addArrangedSubview(image)
                    if position == start { image.heightAnchor.constraint(equalTo: image.widthAnchor).isActive = true }
                    guard position < results.count else { continue }
                    image.isAccessibilityElement = true
                    settings.context.bind(image) { image, snapshot, _ in
                        image.backgroundColor = snapshot.design.color(.canvas)
                        image.accessibilityLabel = snapshot.text("hy.picker.photo") + " \(position + 1)"
                    }
                    let options = PHImageRequestOptions()
                    options.isNetworkAccessAllowed = true
                    let id = PHImageManager.default().requestImage(for: results[position],
                        targetSize: CGSize(width: 480, height: 480), contentMode: .aspectFill, options: options) { [weak image] value, _ in
                        DispatchQueue.main.async { image?.image = value }
                    }
                    requests.append(id)
                }
                rows.append(line)
            }
            rows.append(row("清空选择", icon: "trash") { [weak self] _ in self?.showResults([]) })
            section("选择结果", rows)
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

    private func showResults(_ items: [PHAsset]) {
        requests.forEach { PHImageManager.default().cancelImageRequest($0) }
        requests.removeAll()
        results = items
        refresh()
    }
}
#endif
