import UIKit
import Photos
import PhotosUI
import HYUIDesign

final class PickerController: UIViewController, PHPhotoLibraryChangeObserver {
    let source: HYDesignContext
    let edits: PickerEdits?
    var canEdit: Bool { edits != nil && !stopped && !loading }

    private(set) var selection: PickerSelection
    private var initialIDs: [String]?
    private var library: PickerLibrary?
    private var albumID: String?
    private var authorization = PHAuthorizationStatus.notDetermined
    private var observing = false
    private var stopped = false
    private var generation = 0
    private var loading = false
    private var pendingEdit: (String, PickerEditOutput)?
    private var reportedLimit = false
    private let queue = DispatchQueue(label: "HYUIMediaPicker.library", qos: .userInitiated)
    private let albums = UIButton(type: .system)
    private let manage = UIButton(type: .system)
    private let review = UIButton(type: .system)
    private let status = HYAdaptiveLabel()
    var adjustsLineHeightForContent: Bool { status.adjustsLineHeightForContent }
    private let empty = UIView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let settings = UIButton(type: .system)
    private lazy var grid = PickerGrid(source: source, multiple: selection.limit > 1)
    private var snapshot: HYDesignSnapshot { source.snapshot }
    private var preview: PickerPreview? { navigationController?.topViewController as? PickerPreview }

    init(configuration: HYMediaPicker.Configuration, source: HYDesignContext, edits: PickerEdits? = nil) {
        self.edits = edits
        self.source = source
        selection = PickerSelection(limit: configuration.maximumCount)
        initialIDs = configuration.selectedIdentifiers
        super.init(nibName: nil, bundle: nil)
        status.adjustsLineHeightForContent = configuration.adjustsLineHeightForContent
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    deinit {
        if observing { PHPhotoLibrary.shared().unregisterChangeObserver(self) }
    }

    func stop() {
        stopped = true
        pendingEdit = nil
        generation += 1
        NotificationCenter.default.removeObserver(self, name: UIApplication.didBecomeActiveNotification, object: nil)
        if observing {
            PHPhotoLibrary.shared().unregisterChangeObserver(self)
            observing = false
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.backButtonDisplayMode = .minimal
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: nil, style: .plain, target: self, action: #selector(cancel))
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: nil, style: .done, target: self, action: #selector(done))
        albums.showsMenuAsPrimaryAction = true
        albums.titleLabel?.lineBreakMode = .byTruncatingTail
        albums.accessibilityIdentifier = "hy.picker.albums"
        navigationItem.titleView = albums
        manage.addTarget(self, action: #selector(extendAccess), for: .touchUpInside)
        review.addTarget(self, action: #selector(previewSelected), for: .touchUpInside)
        settings.addTarget(self, action: #selector(openSettings), for: .touchUpInside)
        status.textAlignment = .center
        status.numberOfLines = 0
        for item in [manage, grid, review, empty] { view.addSubview(item) }
        for item in [spinner, status, settings] { empty.addSubview(item) }
        for button in [review, manage, settings] { button.titleLabel?.adjustsFontSizeToFitWidth = true }
        grid.editedImage = { [weak self] id in self?.edits?.outputs[id]?.image }
        grid.number = { [weak self] id in self?.selection.number(id) }
        grid.choose = { [weak self] id, value in self?.choose(id, selected: value) }
        grid.endDrag = { [weak self] in self?.reportedLimit = false }
        grid.preview = { [weak self] index in
            guard let self, let photos = self.library?.photos else { return }
            self.showPreview(photos, index: index)
        }
        source.bind(self, key: "picker") { page, snapshot, _ in
            snapshot.apply(to: page.view)
            page.view.backgroundColor = snapshot.design.color(.background)
            page.grid.backgroundColor = snapshot.design.color(.canvas)
            page.status.textColor = snapshot.design.color(.textSecondary)
            page.status.font = snapshot.design.font(HYFont.f15.regular)
            for button in [page.manage, page.review, page.settings, page.albums] {
                button.titleLabel?.font = snapshot.design.font(HYFont.f15.semibold)
            }
            page.navigationItem.leftBarButtonItem?.title = snapshot.text("hy.action.cancel")
            page.navigationItem.rightBarButtonItem?.title = snapshot.text("hy.action.done")
            page.manage.setTitle(snapshot.text("hy.picker.manage"), for: .normal)
            page.settings.setTitle(snapshot.text("hy.picker.settings"), for: .normal)
            page.updateAlbums()
            page.updateState()
        }
        NotificationCenter.default.addObserver(self, selector: #selector(active),
            name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let area = HYViewport.resolve(in: view).frame
        func actionHeight(_ button: UIButton) -> CGFloat {
            guard !button.isHidden else { return 0 }
            return HYTextLineMetrics.height(for: button, minimum: max(44, button.intrinsicContentSize.height),
                                            enabled: status.adjustsLineHeightForContent)
        }
        let top = actionHeight(manage)
        let bottom = actionHeight(review)
        manage.frame = CGRect(x: area.minX, y: area.minY, width: area.width, height: top)
        review.frame = CGRect(x: area.minX, y: area.maxY - bottom, width: area.width, height: bottom)
        grid.frame = CGRect(x: area.minX, y: area.minY + top, width: area.width, height: max(0, area.height - top - bottom))
        let width = max(0, area.width - 32)
        let indicator: CGFloat = spinner.isAnimating ? 32 : 0
        let action = actionHeight(settings)
        let label = min(max(0, grid.frame.height - indicator - action),
                        ceil(status.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height))
        let height = label + indicator + action
        empty.frame = CGRect(x: area.midX - width / 2, y: grid.frame.midY - height / 2, width: width, height: height)
        spinner.center = CGPoint(x: width / 2, y: indicator / 2)
        status.frame = CGRect(x: 0, y: indicator, width: width, height: label)
        settings.frame = CGRect(x: 0, y: indicator + label, width: width, height: action)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        checkAccess()
    }

    @objc private func active() {
        guard viewIfLoaded?.window != nil || preview != nil else { return }
        checkAccess()
    }

    private func checkAccess() {
        guard !stopped else { return }
        let value = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if value == .notDetermined {
            guard !loading else { return }
            loading = true
            updateState()
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] _ in
                DispatchQueue.main.async { self?.checkAccess() }
            }
            return
        }
        guard authorization != value else { return }
        authorization = value
        guard value == .authorized || value == .limited else {
            generation += 1
            loading = false
            library = nil
            selection.restore([], accessible: [])
            pendingEdit = nil
            edits?.keep([])
            grid.display(.selected([]), reset: true)
            navigationController?.popToRootViewController(animated: false)
            updateAlbums()
            updateState()
            return
        }
        if !observing {
            PHPhotoLibrary.shared().register(self)
            observing = true
        }
        reload(reset: true)
    }

    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let previous = self.authorization
            self.checkAccess()
            guard self.authorization == previous else { return }
            self.reload(reset: false)
        }
    }

    private func reload(reset: Bool, reuseAlbums: Bool = false) {
        guard !stopped, authorization == .limited || authorization == .authorized else { return }
        generation += 1
        let ticket = generation
        let album = albumID
        let groups = reuseAlbums ? library?.albums : nil
        let ids = initialIDs ?? selection.ids
        loading = true
        updateState()
        queue.async { [weak self] in
            let result = PickerLibrary(albumID: album, cachedAlbums: groups, selection: ids)
            DispatchQueue.main.async {
                guard let self, self.generation == ticket else { return }
                guard self.authorization == PHPhotoLibrary.authorizationStatus(for: .readWrite) else {
                    self.checkAccess()
                    return
                }
                self.loading = false
                self.initialIDs = nil
                self.library = result
                self.albumID = result.current?.localIdentifier
                self.selection.restore(ids, accessible: result.accessible)
                self.edits?.keep(self.selection.ids)
                self.grid.display(result.photos, reset: reset)
                self.updateAlbums()
                self.updateState()
                self.preview?.refreshLibrary(result)
                if let (id, output) = self.pendingEdit {
                    self.pendingEdit = nil
                    if self.preview?.currentID == id {
                        self.accept(output, for: id)
                        self.preview?.reloadImages()
                    }
                }
            }
        }
    }

    private func updateAlbums() {
        let all = snapshot.text("hy.picker.all")
        albums.setTitle((library?.current?.localizedTitle ?? all) + " ▾", for: .normal)
        albums.sizeToFit()
        var groups: [PHAssetCollection?] = [nil]
        groups.append(contentsOf: library?.albums ?? [])
        albums.menu = UIMenu(children: groups.map { group in
            let id = group?.localIdentifier
            return UIAction(title: group?.localizedTitle ?? all, state: albumID == id ? .on : .off) { [weak self] _ in
                guard let self, self.albumID != id else { return }
                self.albumID = id
                self.reload(reset: true, reuseAlbums: true)
            }
        })
    }

    private func updateState() {
        let empty = (library?.photos.count ?? 0) == 0
        if loading && empty { spinner.startAnimating() } else { spinner.stopAnimating() }
        self.empty.isHidden = !empty
        view.setNeedsLayout()
        if loading || authorization == .notDetermined { status.text = snapshot.text("hy.status.loading") }
        else if authorization == .denied { status.text = snapshot.text("hy.picker.denied") }
        else if authorization == .restricted { status.text = snapshot.text("hy.picker.restricted") }
        else { status.text = snapshot.text("hy.picker.empty") }
        settings.isHidden = authorization != .denied
        manage.isHidden = authorization != .limited
        manage.isEnabled = !loading
        albums.isEnabled = library != nil && !loading
        grid.isUserInteractionEnabled = !loading
        review.isHidden = library == nil
        review.isEnabled = !selection.ids.isEmpty && !loading
        review.setTitle(snapshot.text("hy.picker.review") + "  \(selection.ids.count) / \(selection.limit)", for: .normal)
        navigationItem.rightBarButtonItem?.isEnabled = review.isEnabled
        grid.refreshSelection()
        preview?.updateActions()
    }

    @objc private func extendAccess() {
        guard !loading, authorization == .limited, presentedViewController == nil else { return }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: self) { [weak self] _ in
            DispatchQueue.main.async {
                self?.checkAccess()
                self?.reload(reset: false)
            }
        }
    }

    @objc private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    func accept(_ output: PickerEditOutput, for id: String) {
        guard !stopped, let edits else { return }
        if loading {
            pendingEdit = (id, output)
            return
        }
        if output.isEdited {
            guard selection.set(id, selected: true) else {
                showLimit()
                return
            }
            edits.outputs[id] = output
            edits.keep(selection.ids)
        } else {
            edits.outputs[id] = nil
        }
        grid.reloadData()
        updateState()
    }

    func mayEdit(_ id: String) -> Bool {
        guard canEdit else { return false }
        if selection.limit > 1 && selection.ids.count >= selection.limit && selection.number(id) == nil {
            showLimit()
            return false
        }
        return true
    }

    func choose(_ id: String, selected: Bool) {
        guard !loading else { return }
        if selection.set(id, selected: selected) {
            if let edits, !edits.outputs.isEmpty {
                let count = edits.outputs.count
                edits.keep(selection.ids)
                if edits.outputs.count != count {
                    grid.reloadData()
                    preview?.reloadImages()
                }
            }
            updateState()
        } else { showLimit() }
    }

    private func showLimit() {
        if !reportedLimit {
            reportedLimit = true
            let text = snapshot.text("hy.picker.limit") + " \(selection.limit)"
            UIAccessibility.post(notification: .announcement, argument: text)
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            if let preview { preview.showLimit(text) } else { navigationItem.prompt = text }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.reportedLimit = false
                self?.navigationItem.prompt = nil
                self?.preview?.showLimit(nil)
            }
        }
    }

    @objc private func previewSelected() {
        resolveSelection { page, items in page.showPreview(.selected(items), index: 0) }
    }

    private func showPreview(_ photos: PickerPhotos, index: Int) {
        guard !loading, navigationController?.topViewController === self, index < photos.count else { return }
        navigationController?.pushViewController(PickerPreview(owner: self, photos: photos, index: index), animated: true)
    }

    @objc private func cancel() { (navigationController as? PickerNavigation)?.finish(.cancelled) }

    var canFinish: Bool { !loading && !selection.ids.isEmpty }

    @objc func done() {
        resolveSelection { page, items in
            (page.navigationController as? PickerNavigation)?.finish(.selected(items))
        }
    }

    /// 提交和预览前重新校验访问权。若有照片已被删除，先更新编号，请用户确认剩余选择。
    private func resolveSelection(_ action: @escaping (PickerController, [PHAsset]) -> Void) {
        guard !stopped, canFinish else { return }
        let ticket = generation
        let ids = selection.ids
        loading = true
        updateState()
        queue.async { [weak self] in
            let items = PickerLibrary.orderedAssets(ids)
            DispatchQueue.main.async {
                guard let self, self.generation == ticket else { return }
                self.loading = false
                guard self.authorization == PHPhotoLibrary.authorizationStatus(for: .readWrite) else {
                    self.checkAccess()
                    return
                }
                guard items.count == ids.count else { self.reload(reset: false); return }
                self.updateState()
                action(self, items)
            }
        }
    }
}
