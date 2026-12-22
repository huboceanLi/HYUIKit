import UIKit
import Photos
import HYUIDesign

private final class PreviewLayout: UICollectionViewFlowLayout {
    override var flipsHorizontallyInOppositeLayoutDirection: Bool { true }
}

final class PickerPreview: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate {
    private weak var owner: PickerController?
    private var photos: PickerPhotos
    private var index: Int
    private let layout = PreviewLayout()
    private lazy var pages = UICollectionView(frame: .zero, collectionViewLayout: layout)
    private let select = UIButton(type: .system)

    init(owner: PickerController, photos: PickerPhotos, index: Int) {
        self.owner = owner
        self.photos = photos
        self.index = index
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        pages.contentInsetAdjustmentBehavior = .never
        pages.isPagingEnabled = true
        pages.showsHorizontalScrollIndicator = false
        pages.backgroundColor = .clear
        pages.register(PreviewCell.self, forCellWithReuseIdentifier: "preview")
        pages.delegate = self
        pages.dataSource = self
        select.addTarget(self, action: #selector(toggle), for: .touchUpInside)
        select.accessibilityIdentifier = "hy.picker.preview.select"
        let area = HYContentArea(in: view)
        view.addSubview(pages)
        view.addSubview(select)
        select.translatesAutoresizingMaskIntoConstraints = false
        pages.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            pages.topAnchor.constraint(equalTo: area.topAnchor),
            pages.leadingAnchor.constraint(equalTo: area.leadingAnchor),
            pages.trailingAnchor.constraint(equalTo: area.trailingAnchor),
            pages.bottomAnchor.constraint(equalTo: select.topAnchor),
            select.leadingAnchor.constraint(equalTo: area.leadingAnchor),
            select.trailingAnchor.constraint(equalTo: area.trailingAnchor),
            select.heightAnchor.constraint(greaterThanOrEqualToConstant: 48),
            select.bottomAnchor.constraint(equalTo: area.bottomAnchor)
        ])
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: nil, style: .done, target: self, action: #selector(finish))
        owner?.source.bind(self, key: "preview") { page, snapshot, changes in
            snapshot.apply(to: page.view)
            page.view.backgroundColor = snapshot.design.color(.background)
            page.select.titleLabel?.font = snapshot.design.font(HYFont.f17.semibold)
            page.navigationItem.rightBarButtonItem?.title = snapshot.text("hy.action.done")
            page.updateActions()
            if changes.contains(.direction) { page.moveToCurrent() }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if !pages.bounds.isEmpty, layout.itemSize != pages.bounds.size {
            layout.itemSize = pages.bounds.size
            moveToCurrent()
        }
    }

    private func moveToCurrent() {
        guard index < photos.count, !pages.bounds.isEmpty else { return }
        layout.invalidateLayout()
        pages.scrollToItem(at: IndexPath(item: index, section: 0), at: .centeredHorizontally, animated: false)
    }

    func refreshLibrary(_ library: PickerLibrary) {
        guard index < photos.count else { return }
        let current = photos[index]
        switch photos {
        case .album:
            photos = library.photos
            if case let .album(result) = photos { index = result.index(of: current) }
        case let .selected(items):
            let updated = PickerLibrary.orderedAssets(items.map(\.localIdentifier))
            photos = .selected(updated)
            index = updated.firstIndex { $0.localIdentifier == current.localIdentifier } ?? NSNotFound
        }
        guard index < photos.count else {
            navigationController?.popViewController(animated: false)
            return
        }
        pages.reloadData()
        moveToCurrent()
        updateActions()
    }

    func updateActions() {
        guard let owner, index < photos.count else { return }
        let number = owner.selection.number(photos[index].localIdentifier)
        let snapshot = owner.source.snapshot
        title = "\(index + 1) / \(photos.count)"
        navigationItem.rightBarButtonItem?.isEnabled = owner.canFinish
        let label = snapshot.text(number == nil ? "hy.picker.select" : "hy.picker.deselect")
        select.setTitle(label + (number.map { "  ·  \($0)" } ?? ""), for: .normal)
        select.accessibilityTraits = number == nil ? [.button] : [.button, .selected]
    }

    @objc private func toggle() {
        guard let owner, !pages.isDragging, !pages.isDecelerating, index < photos.count else { return }
        let id = photos[index].localIdentifier
        owner.choose(id, selected: owner.selection.number(id) == nil)
    }

    @objc private func finish() { owner?.done() }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { photos.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = pages.dequeueReusableCell(withReuseIdentifier: "preview", for: indexPath) as! PreviewCell
        if let owner { cell.display(photos[indexPath.item], source: owner.source) }
        return cell
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { syncPage() }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { syncPage() }
    }

    private func syncPage() {
        if let visible = pages.indexPathForItem(at: CGPoint(x: pages.bounds.midX, y: pages.bounds.midY)) {
            index = visible.item
            updateActions()
        }
    }
}

private final class PreviewCell: UICollectionViewCell, UIScrollViewDelegate {
    private let scroll = UIScrollView()
    private let photo = PickerImageView()
    private let progress = UIProgressView(progressViewStyle: .default)
    private let retry = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var asset: PHAsset?

    override init(frame: CGRect) {
        super.init(frame: frame)
        scroll.delegate = self
        scroll.maximumZoomScale = 4
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        photo.contentMode = .scaleAspectFit
        photo.isAccessibilityElement = true
        scroll.addSubview(photo)
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(zoom(_:)))
        doubleTap.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(doubleTap)
        retry.addTarget(self, action: #selector(load), for: .touchUpInside)
        retry.backgroundColor = .secondarySystemBackground
        retry.layer.cornerRadius = 12
        for child in [scroll, spinner, progress, retry] { contentView.addSubview(child) }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        if scroll.frame.size != bounds.size {
            scroll.zoomScale = 1
            scroll.frame = bounds
            photo.frame = bounds
            scroll.contentSize = bounds.size
        }
        spinner.center = CGPoint(x: bounds.midX, y: bounds.midY)
        progress.frame = CGRect(x: bounds.width / 4, y: bounds.midY + 24, width: bounds.width / 2, height: 3)
        retry.frame = CGRect(x: bounds.width / 4, y: bounds.midY - 24, width: bounds.width / 2, height: 48)
    }

    func display(_ asset: PHAsset, source: HYDesignContext) {
        self.asset = asset
        source.bind(self, key: "photo") { cell, snapshot, _ in
            cell.retry.setTitle(snapshot.text("hy.action.retry"), for: .normal)
            cell.retry.titleLabel?.font = snapshot.design.font(HYFont.f15.semibold)
            cell.photo.accessibilityLabel = snapshot.text("hy.picker.photo")
        }
        load()
    }

    @objc private func load() {
        guard let asset else { return }
        photo.clear()
        spinner.startAnimating()
        retry.isHidden = true
        progress.isHidden = true
        // 限制翻页时同时保留的解码尺寸，不为预览下载整批原图。
        let side = min(2560, max(1280, max(bounds.width, bounds.height) * traitCollection.displayScale * 1.5))
        photo.load(asset, manager: .default(), pixels: CGSize(width: side, height: side), preview: true,
                   progress: { [weak self] fraction in
            self?.progress.isHidden = false
            self?.progress.progress = Float(fraction)
        }, finished: { [weak self] success in
            self?.spinner.stopAnimating()
            self?.progress.isHidden = true
            self?.retry.isHidden = success
        })
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        scroll.zoomScale = 1
        photo.clear()
        asset = nil
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { photo }

    @objc private func zoom(_ gesture: UITapGestureRecognizer) {
        let center = gesture.location(in: photo)
        let factor: CGFloat = scroll.zoomScale > 1 ? 1 : 2.5
        let size = CGSize(width: bounds.width / factor, height: bounds.height / factor)
        scroll.zoom(to: CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                               width: size.width, height: size.height), animated: !UIAccessibility.isReduceMotionEnabled)
    }
}
