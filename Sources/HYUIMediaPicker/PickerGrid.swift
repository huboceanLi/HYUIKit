import UIKit
import Photos
import HYUIDesign

private final class GridLayout: UICollectionViewFlowLayout {
    override var flipsHorizontallyInOppositeLayoutDirection: Bool { true }
}

private final class GridCell: UICollectionViewCell {
    let photo = PickerImageView()
    let check = UIButton(type: .custom)
    let badge = UILabel()
    var toggle: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        photo.contentMode = .scaleAspectFill
        photo.clipsToBounds = true
        contentView.addSubview(photo)
        contentView.addSubview(check)
        check.addSubview(badge)
        badge.textAlignment = .center
        badge.layer.cornerRadius = 12
        badge.layer.borderWidth = 1.5
        badge.layer.borderColor = UIColor.white.cgColor
        badge.clipsToBounds = true
        badge.adjustsFontSizeToFitWidth = true
        badge.minimumScaleFactor = 0.5
        check.addAction(UIAction { [weak self] _ in self?.toggle?() }, for: .touchUpInside)
        isAccessibilityElement = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let side = min(44, bounds.width)
        check.frame = CGRect(x: rtl ? 0 : bounds.width - side, y: 0, width: side, height: side)
        badge.frame = CGRect(x: rtl ? 5 : side - 29, y: 5, width: 24, height: 24)
        photo.frame = bounds.insetBy(dx: inset, dy: inset)
    }

    private var inset: CGFloat = 0

    func apply(number: Int?, interactive: Bool, snapshot: HYDesignSnapshot) {
        let theme = snapshot.design
        let selected = number != nil
        inset = selected && interactive ? 3 : 0
        contentView.backgroundColor = selected ? theme.color(.primary) : theme.color(.canvas)
        check.isHidden = !interactive
        badge.text = number.map(String.init)
        badge.font = theme.font(HYFont.f13.bold)
        badge.textColor = theme.color(.onPrimary)
        badge.backgroundColor = selected ? theme.color(.primary) : UIColor.black.withAlphaComponent(0.22)
        accessibilityTraits = selected ? [.button, .selected, .image] : [.button, .image]
        accessibilityValue = badge.text
        let action = snapshot.text(selected ? "hy.picker.deselect" : "hy.picker.select")
        accessibilityCustomActions = interactive ? [UIAccessibilityCustomAction(name: action) { [weak self] _ in
            self?.toggle?()
            return true
        }] : []
        setNeedsLayout()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        photo.clear()
        toggle = nil
    }
}

final class PickerGrid: UICollectionView, UICollectionViewDataSource, UICollectionViewDelegate {
    private let layout = GridLayout()
    private let manager = PHCachingImageManager()
    private var photos: PickerPhotos = .selected([])
    private let drag = MediaGridSelectionGesture()
    private var level = MediaGridLevel.three
    private let source: HYDesignContext
    private let multiple: Bool
    var number: (String) -> Int? = { _ in nil }
    var choose: (String, Bool) -> Void = { _, _ in }
    var editedImage: (String) -> UIImage? = { _ in nil }
    var preview: (Int) -> Void = { _ in }
    var endDrag: () -> Void = {}

    init(source: HYDesignContext, multiple: Bool) {
        self.source = source
        self.multiple = multiple
        super.init(frame: .zero, collectionViewLayout: layout)
        accessibilityIdentifier = "hy.picker.grid"
        contentInsetAdjustmentBehavior = .never
        layout.minimumLineSpacing = 1
        layout.minimumInteritemSpacing = 1
        register(GridCell.self, forCellWithReuseIdentifier: "photo")
        dataSource = self
        delegate = self
        alwaysBounceVertical = true
        addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinch(_:))))
        guard multiple else { return }
        drag.itemAt = { [weak self] point in
            guard let self, let index = self.indexPathForItem(at: point)?.item, index < self.photos.count else { return nil }
            return (index, self.number(self.photos[index].localIdentifier) != nil)
        }
        drag.updateSelection = { [weak self] index, selected in
            guard let self, index < self.photos.count else { return }
            self.choose(self.photos[index].localIdentifier, selected)
        }
        // 纵向超过阈值立即让给系统滚动，第二根手指按下则让给缩放。
        drag.onEnd = { [weak self] in self?.endDrag() }
        addGestureRecognizer(drag)
        panGestureRecognizer.require(toFail: drag)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func display(_ newPhotos: PickerPhotos, reset: Bool) {
        photos = newPhotos
        if reset { contentOffset = .zero }
        reloadData()
    }

    func refreshSelection() {
        for case let cell as GridCell in visibleCells {
            guard let index = indexPath(for: cell)?.item, index < photos.count else { continue }
            apply(cell, index: index)
        }
    }

    private func apply(_ cell: GridCell, index: Int) {
        let snapshot = source.snapshot
        cell.accessibilityLabel = snapshot.text("hy.picker.photo") + " \(index + 1)"
        cell.apply(number: number(photos[index].localIdentifier), interactive: level.isInteractive, snapshot: snapshot)
    }

    override func layoutSubviews() {
        let columns = CGFloat(level.columns)
        let scale = max(1, traitCollection.displayScale)
        let side = floor((bounds.width + 1) / columns * scale) / scale - 1
        if side > 0, side != layout.itemSize.width {
            layout.itemSize = CGSize(width: side, height: side)
            layout.invalidateLayout()
        }
        super.layoutSubviews()
        if lastSize != layout.itemSize {
            lastSize = layout.itemSize
            for case let cell as GridCell in visibleCells {
                if let index = indexPath(for: cell)?.item, index < photos.count { load(cell, asset: photos[index]) }
            }
        }
    }

    private var lastSize = CGSize.zero

    @objc private func pinch(_ gesture: UIPinchGestureRecognizer) {
        guard gesture.state == .changed, gesture.scale > 1.32 || gesture.scale < 0.76 else { return }
        let point = gesture.location(in: self)
        let index = indexPathForItem(at: point) ?? indexPathsForVisibleItems.sorted().first
        let target = level.step(zoomIn: gesture.scale > 1)
        gesture.scale = 1
        if let index { zoom(to: target, at: index, y: point.y - contentOffset.y) }
    }

    private func zoom(to target: MediaGridLevel, at index: IndexPath, y: CGFloat) {
        guard level != target else { return }
        level = target
        drag.isEnabled = multiple && target.isInteractive
        setNeedsLayout()
        layoutIfNeeded()
        if let frame = layout.layoutAttributesForItem(at: index)?.frame {
            let limit = max(0, contentSize.height - bounds.height)
            contentOffset.y = min(limit, max(0, frame.midY - y))
        }
        refreshSelection()
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { photos.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = dequeueReusableCell(withReuseIdentifier: "photo", for: indexPath) as! GridCell
        let asset = photos[indexPath.item]
        let id = asset.localIdentifier
        cell.toggle = { [weak self] in
            guard let self else { return }
            self.choose(id, self.number(id) == nil)
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell,
                        forItemAt indexPath: IndexPath) {
        guard let cell = cell as? GridCell, indexPath.item < photos.count else { return }
        apply(cell, index: indexPath.item)
        load(cell, asset: photos[indexPath.item])
    }

    private func load(_ cell: GridCell, asset: PHAsset) {
        if let image = editedImage(asset.localIdentifier) {
            cell.photo.clear()
            cell.photo.image = image
            return
        }
        let pixels = min(1600, max(64, layout.itemSize.width * traitCollection.displayScale))
        cell.photo.load(asset, manager: manager, pixels: CGSize(width: pixels, height: pixels),
                        allowNetwork: level.isInteractive)
    }

    func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell,
                        forItemAt indexPath: IndexPath) {
        (cell as? GridCell)?.photo.clear()
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        deselectItem(at: indexPath, animated: false)
        guard indexPath.item < photos.count, !drag.isProcessing else { return }
        if level.isInteractive { preview(indexPath.item) }
        else { zoom(to: .five, at: indexPath, y: bounds.height / 2) }
    }
}
