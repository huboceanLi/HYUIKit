import UIKit
import Photos
import HYUIDesign
#if HY_PICKER_EDITING && canImport(HYUIImageEditor)
    @_spi(HYMedia) import HYUIImageEditor
#else
    /// 未安装编辑器时只显示返回与完成，不加载编辑工具和资源。
    private final class MediaToolbar: UIView {
        private let close = UIButton(type: .system)
        private let done = UIButton(type: .system)
        var onClose: (() -> Void)?
        var onDone: (() -> Void)?
        var vertical = false { didSet { if oldValue != vertical { setNeedsLayout() } } }
        var canFinish: Bool {
            get { done.isEnabled }
            set { done.isEnabled = newValue }
        }

        override init(frame: CGRect) {
            super.init(frame: frame)
            for button in [close, done] {
                addSubview(button)
                button.tintColor = .white
            }
            close.addAction(
                UIAction { [weak self] _ in self?.onClose?() }, for: .primaryActionTriggered)
            done.addAction(
                UIAction { [weak self] _ in self?.onDone?() }, for: .primaryActionTriggered)
            close.setImage(UIImage(systemName: "chevron.backward"), for: .normal)
            done.setImage(UIImage(systemName: "checkmark"), for: .normal)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        func overview(_ snapshot: HYDesignSnapshot, back: Bool, editable: Bool) {
            close.accessibilityLabel = snapshot.text("hy.action.back")
            done.accessibilityLabel = snapshot.text("hy.action.done")
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            let side = min(48, vertical ? bounds.height / 2 : bounds.width / 2)
            let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
            close.frame =
                vertical
                ? CGRect(x: 0, y: 0, width: bounds.width, height: side)
                : CGRect(x: rtl ? bounds.width - side : 0, y: 0, width: side, height: bounds.height)
            done.frame =
                vertical
                ? close.frame.offsetBy(dx: 0, dy: bounds.height - side)
                : CGRect(x: rtl ? 0 : bounds.width - side, y: 0, width: side, height: bounds.height)
        }
    }
#endif

private final class PreviewLayout: UICollectionViewFlowLayout {
    override var flipsHorizontallyInOppositeLayoutDirection: Bool { true }
}

final class PickerPreview: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate {
    private weak var owner: PickerController?
    private var photos: PickerPhotos
    private var index: Int
    var currentID: String? { index < photos.count ? photos[index].localIdentifier : nil }
    private let layout = PreviewLayout()
    private lazy var pages = UICollectionView(frame: .zero, collectionViewLayout: layout)
    private let toolbar = MediaToolbar()
    private let counter = HYAdaptiveLabel()
    private let numberBadge = UILabel()
    private var limitMessage: String?
    private let request = EditorImageRequest()
    private let progress = UIActivityIndicatorView(style: .medium)
    private let select = UIButton(type: .custom)

    init(owner: PickerController, photos: PickerPhotos, index: Int) {
        self.owner = owner
        self.photos = photos
        self.index = index
        super.init(nibName: nil, bundle: nil)
        counter.adjustsLineHeightForContent = owner.adjustsLineHeightForContent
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
        view.backgroundColor = .black
        view.overrideUserInterfaceStyle = .dark
        counter.textAlignment = .center
        counter.textColor = .white
        counter.adjustsFontSizeToFitWidth = true
        counter.layer.shadowOpacity = 0.9
        counter.layer.shadowRadius = 3
        counter.layer.shadowOffset = .zero
        select.addSubview(numberBadge)
        numberBadge.textAlignment = .center
        numberBadge.textColor = .white
        numberBadge.layer.cornerRadius = 15
        numberBadge.layer.borderWidth = 2
        numberBadge.layer.borderColor = UIColor.white.cgColor
        numberBadge.clipsToBounds = true
        numberBadge.adjustsFontSizeToFitWidth = true
        progress.color = .white
        toolbar.onClose = { [weak self] in
            guard let self else { return }
            if self.request.active { self.stopRequest() }
            else { self.navigationController?.popViewController(animated: true) }
        }
        toolbar.onDone = { [weak self] in self?.owner?.done() }
        #if HY_PICKER_EDITING && canImport(HYUIImageEditor)
            toolbar.onTool = { [weak self] in self?.startEdit($0) }
        #endif
        for item in [pages, counter, select, toolbar, progress] { view.addSubview(item) }
        owner?.source.bind(self, key: "preview") { page, snapshot, changes in
            page.view.semanticContentAttribute = snapshot.localization.semantic
            page.counter.font = snapshot.design.font(HYFont.f15.semibold)
            page.numberBadge.font = snapshot.design.font(HYFont.f15.semibold)
            page.toolbar.overview(snapshot, back: !page.request.active, editable: page.owner?.edits != nil && !page.request.active)
            page.view.setNeedsLayout()
            page.updateActions()
            if changes.contains(.direction) { page.moveToCurrent() }
        }
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let area = HYViewport.resolve(in: view).frame
        let rtl = view.effectiveUserInterfaceLayoutDirection == .rightToLeft
        toolbar.vertical = area.width > area.height * 1.25 && area.width > 540
        var frame = area
        if toolbar.vertical {
            toolbar.frame = CGRect(x: rtl ? area.minX : area.maxX - 54, y: area.minY, width: 54, height: area.height)
            frame.size.width -= 60
            if rtl { frame.origin.x += 60 }
        } else {
            let width = min(540, area.width)
            toolbar.frame = CGRect(x: area.midX - width / 2, y: area.maxY - 49, width: width, height: 49)
            frame.size.height = max(0, area.height - 55)
        }
        pages.frame = frame
        select.frame = CGRect(x: rtl ? frame.minX + 8 : frame.maxX - 52, y: frame.minY, width: 44, height: 44)
        numberBadge.frame = select.bounds.insetBy(dx: 7, dy: 7)
        let width = max(0, frame.width - 108)
        counter.frame = CGRect(x: frame.minX + 54, y: frame.minY, width: width,
                               height: counter.lineHeight(minimum: 44, width: width))
        progress.center = CGPoint(x: pages.frame.midX, y: pages.frame.midY)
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
        if request.active { stopRequest() }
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
        counter.text = limitMessage ?? "\(index + 1) / \(photos.count)"
        if toolbarLoading != request.active {
            toolbarLoading = request.active
            toolbar.overview(snapshot, back: !toolbarLoading, editable: owner.edits != nil && !toolbarLoading)
        }
        select.isEnabled = !request.active
        pages.isUserInteractionEnabled = !request.active
        toolbar.canFinish = owner.canFinish && !request.active
        numberBadge.text = number.map { String($0) }
        numberBadge.backgroundColor = number == nil ? UIColor.black.withAlphaComponent(0.3) : .systemBlue
        select.accessibilityLabel = snapshot.text(number == nil ? "hy.picker.select" : "hy.picker.deselect")
        select.accessibilityValue = numberBadge.text
        select.accessibilityTraits = number == nil ? [.button] : [.button, .selected]
    }

    private var toolbarLoading = false

    func showLimit(_ message: String?) {
        limitMessage = message
        updateActions()
        viewIfLoaded?.setNeedsLayout()
    }

    func reloadImages() {
        pages.reloadData()
        moveToCurrent()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if request.active { stopRequest() }
    }

    private func stopRequest() {
        request.cancel()
        progress.stopAnimating()
        updateActions()
    }

    #if HY_PICKER_EDITING && canImport(HYUIImageEditor)
        private func startEdit(_ entry: HYImageEditor.Entry) {
            if request.active {
                stopRequest()
                return
            }
            guard let owner, let edits = owner.edits, !pages.isDragging, !pages.isDecelerating,
                index < photos.count, presentedViewController == nil
            else { return }
            let asset = photos[index]
            let id = asset.localIdentifier
            guard owner.mayEdit(id) else { return }
            progress.startAnimating()
            request.load(asset, limit: edits.limit) { [weak self, weak owner] image in
                guard let self, let owner else { return }
                self.stopRequest()
                guard self.viewIfLoaded?.window != nil, self.index < self.photos.count,
                    self.photos[self.index].localIdentifier == id, owner.canEdit
                else { return }
                guard let image else {
                    self.showLoadError(entry)
                    return
                }
                HYImageEditor.show(
                    image, from: self, draft: edits.outputs[id]?.draft ?? .init(),
                    maximumPixelSize: edits.limit, context: owner.source, entry: entry,
                    adjustsLineHeightForContent: owner.adjustsLineHeightForContent
                ) { [weak self, weak owner] result in
                    guard let self, let owner, self.index < self.photos.count,
                        self.photos[self.index].localIdentifier == id
                    else { return }
                    switch result {
                    case .cancelled: break
                    case .unavailable: self.showLoadError(entry)
                    case .finished(let output):
                        let edit = PickerEditOutput(
                            image: output.image, isEdited: output.draft.isEdited,
                            draft: output.draft)
                        owner.accept(edit, for: id)
                        self.reloadImages()
                    }
                }
            }
            updateActions()
        }

        private func showLoadError(_ entry: HYImageEditor.Entry) {
            guard let snapshot = owner?.source.snapshot, presentedViewController == nil else {
                return
            }
            let alert = UIAlertController(
                title: snapshot.text("hy.picker.loadError"), message: nil, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: snapshot.text("hy.action.cancel"), style: .cancel))
            alert.addAction(
                UIAlertAction(title: snapshot.text("hy.action.retry"), style: .default) {
                    [weak self] _ in
                    self?.startEdit(entry)
                })
            present(alert, animated: true)
        }

    #endif

    @objc private func toggle() {
        guard let owner, !pages.isDragging, !pages.isDecelerating, index < photos.count else { return }
        let id = photos[index].localIdentifier
        owner.choose(id, selected: owner.selection.number(id) == nil)
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { photos.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = pages.dequeueReusableCell(withReuseIdentifier: "preview", for: indexPath) as! PreviewCell
        if let owner {
            let asset = photos[indexPath.item]
            cell.adjustsLineHeightForContent = owner.adjustsLineHeightForContent
            cell.display(asset, editedImage: owner.edits?.outputs[asset.localIdentifier]?.image, source: owner.source)
        }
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
    var adjustsLineHeightForContent = true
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
        let height = HYTextLineMetrics.height(for: retry, minimum: 48, enabled: adjustsLineHeightForContent)
        retry.frame = CGRect(x: bounds.width / 4, y: bounds.midY - height / 2, width: bounds.width / 2, height: height)
    }

    func display(_ asset: PHAsset, editedImage: UIImage?, source: HYDesignContext) {
        self.asset = asset
        source.bind(self, key: "photo") { cell, snapshot, _ in
            cell.retry.setTitle(snapshot.text("hy.action.retry"), for: .normal)
            cell.retry.titleLabel?.font = snapshot.design.font(HYFont.f15.semibold)
            cell.setNeedsLayout()
            cell.photo.accessibilityLabel = snapshot.text("hy.picker.photo")
        }
        if let editedImage {
            photo.clear()
            progress.isHidden = true
            retry.isHidden = true
            spinner.stopAnimating()
            photo.image = editedImage
        } else { load() }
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
