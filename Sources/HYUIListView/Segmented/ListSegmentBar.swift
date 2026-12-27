import UIKit

/// 坐标按屏幕从左到右排列。分页和标题栏使用同一个物理页码。
struct ListSegmentMetrics {
    let frames: [CGRect]

    init(widths: [CGFloat], size: CGSize) {
        let share = size.width / CGFloat(max(1, widths.count))
        let fits = (widths.max() ?? 0) <= share
        var x: CGFloat = 0
        frames = widths.map { width in
            let itemWidth = fits ? share : min(width, size.width)
            defer { x += itemWidth }
            return CGRect(x: x, y: 0, width: itemWidth, height: size.height)
        }
    }

    func frame(at position: CGFloat) -> CGRect {
        guard !frames.isEmpty else { return .zero }
        let position = min(max(0, position), CGFloat(frames.count - 1))
        let index = Int(position)
        let fraction = position - CGFloat(index)
        let start = frames[index]
        let end = frames[min(index + 1, frames.count - 1)]
        return CGRect(
            x: start.minX + (end.minX - start.minX) * fraction, y: 0,
            width: start.width + (end.width - start.width) * fraction, height: start.height)
    }
}

/// 标题使用系统集合视图复用。滑动时只更新可见标题和同一个指示器。
final class ListSegmentBar: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    private let collection: UICollectionView
    private let marker = UIView()
    private var titles: [String] = []
    private var widths: [CGFloat] = []
    private var metrics = ListSegmentMetrics(widths: [], size: .zero)
    private var measuredSize = CGSize.zero
    private var needsReload = false
    private var position: CGFloat = 0
    private var originPage = 0
    private var centeringTitle = false
    private var customView: UIView?
    var rightToLeft = false
    private var font = UIFont.preferredFont(forTextStyle: .headline)
    var onTap: ((Int) -> Void)?
    var indicator: HYListSegmentIndicator = .underline {
        didSet {
            guard indicator != oldValue else { return }
            customView?.removeFromSuperview()
            customView = nil
            if case .custom(let view) = indicator.style {
                customView = view
                marker.addSubview(view)
            }
            updateMarker()
        }
    }

    var adjustsLineHeightForContent = true
    var preferredHeight: CGFloat {
        let minimum = max(48, ceil(font.lineHeight) + 22)
        return adjustsLineHeightForContent ? listTitleHeight(titles, font: font, minimum: minimum) : minimum
    }

    override init(frame: CGRect) {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: frame)
        clipsToBounds = true
        marker.isUserInteractionEnabled = false
        marker.accessibilityElementsHidden = true
        addSubview(marker)
        collection.semanticContentAttribute = .forceLeftToRight
        collection.showsHorizontalScrollIndicator = false
        collection.contentInsetAdjustmentBehavior = .never
        collection.backgroundColor = .clear
        collection.register(TitleCell.self, forCellWithReuseIdentifier: "title")
        collection.dataSource = self
        collection.delegate = self
        addSubview(collection)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func setTitles(_ titles: [String], traits: UITraitCollection) {
        let font = UIFont.preferredFont(forTextStyle: .headline, compatibleWith: traits)
        guard self.titles != titles || self.font != font else { return }
        self.font = font
        self.titles = titles
        widths = titles.map {
            max(44, ceil(($0 as NSString).size(withAttributes: [.font: font]).width) + 32)
        }
        measuredSize = .zero
        needsReload = true
        setNeedsLayout()
    }

    /// 只有宽高、标题或字号变化时才重新分配标题宽度。
    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0, measuredSize != bounds.size else { return }
        measuredSize = bounds.size
        metrics = ListSegmentMetrics(widths: widths, size: bounds.size)
        if needsReload {
            collection.reloadData()
            needsReload = false
        }
        collection.frame = bounds
        collection.collectionViewLayout.invalidateLayout()
        collection.layoutIfNeeded()
        show(position)
    }

    /// 运行中更换主题时，指示器和标题使用新的强调色。
    override func tintColorDidChange() {
        super.tintColorDidChange()
        updateMarker()
    }

    func show(_ position: CGFloat) {
        // 记录这一段的出发页，反向拖回时进度应倒退。
        if position.rounded() == position {
            originPage = Int(position)
        } else if abs(CGFloat(originPage) - position) > 1 {
            originPage = Int(position.rounded(position > self.position ? .down : .up))
        }
        self.position = position
        guard !titles.isEmpty, measuredSize == bounds.size, bounds.width > 0 else {
            marker.isHidden = true
            return
        }
        let center = metrics.frame(at: position).midX
        let limit = max(0, collection.contentSize.width - bounds.width)
        if !collection.isDragging {
            let x = min(limit, max(0, center - bounds.midX))
            if x != collection.contentOffset.x {
                centeringTitle = true
                collection.contentOffset.x = x
                centeringTitle = false
            }
        }
        for case let cell as TitleCell in collection.visibleCells {
            cell.update(position: position)
        }
        updateMarker()
    }

    private func updateMarker() {
        marker.isHidden = metrics.frames.isEmpty || indicator == .none
        guard !marker.isHidden else { return }
        let x = -collection.contentOffset.x
        let item = metrics.frame(at: position).offsetBy(dx: x, dy: 0)
        switch indicator.style {
        case .underline(let width, let height, let radius, let bottom):
            let width = min(item.width, width)
            let height = min(item.height, height)
            marker.frame = CGRect(
                x: item.midX - width / 2, y: max(0, item.maxY - bottom - height),
                width: width, height: height)
            marker.backgroundColor = indicator.color ?? tintColor
            marker.layer.cornerRadius = min(radius, height / 2)
        case .capsule(let insets):
            let frame = item.inset(by: insets)
            guard frame.width.isFinite, frame.height.isFinite, frame.size.width > 0,
                frame.size.height > 0
            else {
                marker.isHidden = true
                return
            }
            marker.frame = frame
            marker.backgroundColor = indicator.color ?? tintColor.withAlphaComponent(0.14)
            marker.layer.cornerRadius = frame.height / 2
        case .custom:
            marker.frame = item
            marker.backgroundColor = .clear
            marker.layer.cornerRadius = 0
            customView?.frame = marker.bounds
            guard let content = customView as? HYListSegmentIndicatorContent else { return }
            let last = metrics.frames.count - 1
            let from = min(last, max(0, originPage))
            let delta = position - CGFloat(from)
            let to = min(last, max(0, from + (delta == 0 ? 0 : delta > 0 ? 1 : -1)))
            content.updateIndicator(
                HYListSegmentIndicatorContext(
                    fromIndex: rightToLeft ? last - from : from,
                    toIndex: rightToLeft ? last - to : to,
                    fromFrame: metrics.frames[from].offsetBy(dx: x, dy: 0),
                    toFrame: metrics.frames[to].offsetBy(dx: x, dy: 0),
                    progress: min(1, abs(delta))))
        case .none: break
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if !centeringTitle { updateMarker() }
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int)
        -> Int
    {
        titles.count
    }

    func collectionView(
        _ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
        sizeForItemAt indexPath: IndexPath
    ) -> CGSize {
        metrics.frames[indexPath.item].size
    }

    func collectionView(
        _ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath
    ) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "title", for: indexPath)
        if let cell = cell as? TitleCell {
            cell.bind(index: indexPath.item, title: titles[indexPath.item], font: font, tap: onTap)
            cell.update(position: position)
        }
        return cell
    }
}

/// 标题按钮只安装一次事件，复用时替换当前索引和回调。
private final class TitleCell: UICollectionViewCell {
    private let button = UIButton(type: .custom)
    private let selectedLabel = UILabel()
    private var index = 0
    private var tap: ((Int) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        button.isPointerInteractionEnabled = true
        button.setTitleColor(.secondaryLabel, for: .normal)
        button.titleLabel?.lineBreakMode = .byTruncatingTail
        selectedLabel.textAlignment = .center
        selectedLabel.isAccessibilityElement = false
        selectedLabel.isUserInteractionEnabled = false
        button.addSubview(selectedLabel)
        contentView.addSubview(button)
        button.addAction(
            UIAction { [weak self] _ in
                guard let self else { return }
                self.tap?(self.index)
            }, for: .primaryActionTriggered)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        button.frame = contentView.bounds
        selectedLabel.frame = button.bounds
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        selectedLabel.textColor = tintColor
    }

    func bind(index: Int, title: String, font: UIFont, tap: ((Int) -> Void)?) {
        self.index = index
        self.tap = tap
        button.titleLabel?.font = font
        button.setTitle(title, for: .normal)
        button.accessibilityLabel = title
        selectedLabel.font = font
        selectedLabel.text = title
        selectedLabel.textColor = tintColor
    }

    func update(position: CGFloat) {
        let progress = max(0, 1 - abs(position - CGFloat(index)))
        selectedLabel.alpha = progress
        button.titleLabel?.alpha = 1 - progress
        button.accessibilityTraits =
            Int(position.rounded()) == index ? [.button, .selected] : .button
    }
}
