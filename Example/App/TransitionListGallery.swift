#if canImport(TransitionKit) && canImport(HYUIListView)
    import HYUIDesign
    import HYUIListView
    import TransitionKit
    import UIKit

    /// 列表只负责展示和复用。由页面把一次选中事件转换成独立的图标转场。
    final class TransitionListGallery: UIViewController {
        private struct Stop: Identifiable, Equatable {
            let id: Int
            var selected = false

            private static let places = [
                ("湖滨公园", "leaf.fill"), ("运河书店", "book.fill"), ("山间营地", "tent.fill"),
                ("城南咖啡馆", "cup.and.saucer.fill"), ("海边栈道", "sunset.fill"), ("老街车站", "tram.fill"),
            ]

            func name(in snapshot: HYDesignSnapshot) -> String {
                let place = snapshot.text(Self.places[id % Self.places.count].0)
                return snapshot.formatted("gallery.stop", defaultValue: "\(place) · 第 \(id + 1) 站")
            }
            var symbol: String { Self.places[id % Self.places.count].1 }
        }

        private final class Row: UIButton {
            var stopID: Int?
        }

        private lazy var context = view.hyDesignSource()
        private let summary = UILabel()
        private let destination = UIImageView(image: UIImage(systemName: "map.fill"))
        private let flyingIcon = UIImageView()
        private var flightID = 0
        private var selectedID: Int?
        private var stops = (0..<120).map { Stop(id: $0) }
        private lazy var list = HYListView<Stop, Row>(
            height: { [context] _, _ in
                max(60, ceil(context.snapshot.design.font(HYFont.f17.regular).lineHeight) + 28)
            },
            makeView: { [weak self] in
                let row = Row(frame: .zero)
                row.contentHorizontalAlignment = .leading
                row.isPointerInteractionEnabled = true
                row.addAction(
                    UIAction { [weak self, weak row] _ in
                        guard let row, let id = row.stopID else { return }
                        self?.select(id, from: row)
                    }, for: .primaryActionTriggered)
                return row
            },
            configure: { [context] row, stop in
                let snapshot = context.snapshot
                let design = snapshot.design
                let name = stop.name(in: snapshot)
                row.stopID = stop.id
                var config = UIButton.Configuration.plain()
                config.image = UIImage(systemName: stop.symbol)
                config.imagePadding = 14
                config.title = name
                config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                    var result = attributes
                    result.font = design.font(HYFont.f17.regular)
                    return result
                }
                config.titleLineBreakMode = .byTruncatingTail
                config.baseForegroundColor = design.color(stop.selected ? .primary : .textPrimary)
                config.background.backgroundColor = stop.selected ? design.color(.primary).withAlphaComponent(0.12) : .clear
                row.configuration = config
                row.accessibilityIdentifier = "trip.row.\(stop.id)"
                row.accessibilityLabel = name
                row.accessibilityTraits = stop.selected ? [.button, .selected] : .button
            })

        override func viewDidLoad() {
            super.viewDidLoad()
            summary.accessibilityIdentifier = "trip.summary"
            summary.numberOfLines = 2
            let card = UIStackView(arrangedSubviews: [summary, destination])
            card.alignment = .center
            card.spacing = 12
            card.layer.cornerRadius = 20
            card.isLayoutMarginsRelativeArrangement = true
            card.directionalLayoutMargins = .init(top: 16, leading: 20, bottom: 16, trailing: 20)
            for icon in [destination, flyingIcon] {
                icon.contentMode = .scaleAspectFit
                icon.isAccessibilityElement = false
            }
            flyingIcon.isHidden = true
            let column = UIStackView(arrangedSubviews: [card, list])
            column.axis = .vertical
            column.spacing = 12
            column.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(column)
            view.addSubview(flyingIcon)
            let area = view.safeAreaLayoutGuide
            let width = column.widthAnchor.constraint(equalTo: area.widthAnchor, constant: -32)
            width.priority = .defaultHigh
            NSLayoutConstraint.activate([
                column.topAnchor.constraint(equalTo: area.topAnchor, constant: 12),
                column.bottomAnchor.constraint(equalTo: area.bottomAnchor),
                column.centerXAnchor.constraint(equalTo: area.centerXAnchor),
                column.widthAnchor.constraint(lessThanOrEqualToConstant: 720), width,
                destination.widthAnchor.constraint(equalToConstant: 52),
                destination.heightAnchor.constraint(equalTo: destination.widthAnchor),
            ])
            list.apply(stops)
            context.bind(self) { [weak card] page, snapshot, _ in
                let design = snapshot.design
                snapshot.apply(to: page.view)
                page.title = snapshot.text("选择下一站")
                page.view.backgroundColor = design.color(.canvas)
                page.view.tintColor = design.color(.primary)
                card?.backgroundColor = design.color(.background)
                page.summary.font = design.font(HYFont.f17.semibold, style: .headline)
                page.summary.adjustsFontForContentSizeCategory = design.fonts.dynamicType
                page.summary.textColor = design.color(.textPrimary)
                page.summary.text = page.selectedID.map { page.stops[$0].name(in: snapshot) }
                    ?? snapshot.text("点选地点，加入行程")
                page.destination.tintColor = design.color(.primary)
                page.flyingIcon.tintColor = design.color(.primary)
                page.list.invalidatePresentation()
            }
        }

        private func select(_ id: Int, from row: Row) {
            guard let image = row.imageView else { return }
            // 提交快照前保存起点。动画期间列表可继续滚动，也可以立即选另一行。
            let start = image.convert(image.bounds, to: view)
            if let selectedID { stops[selectedID].selected = false }
            selectedID = id
            stops[id].selected = true
            list.apply(stops)
            summary.text = stops[id].name(in: context.snapshot)
            let icon = UIImage(
                systemName: stops[id].symbol,
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 42))
            destination.image = icon
            view.layoutIfNeeded()
            cancelFlight()
            guard context.snapshot.design.animation.enabled, !UIAccessibility.isReduceMotionEnabled, !start.isEmpty else { return }

            destination.alpha = 0
            flyingIcon.image = icon
            flyingIcon.frame = start
            flyingIcon.isHidden = false
            let flight = flightID
            let target = destination.convert(destination.bounds, to: view)
            ComponentTransition.spring(duration: 0.55).setFrame(view: flyingIcon, frame: target) {
                [weak self] _ in
                guard let self, self.flightID == flight else { return }
                self.cancelFlight()
            }
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            // 分屏或窗口调整导致落点变化时，直接展示当前选中项。
            if !flyingIcon.isHidden,
                flyingIcon.frame != destination.convert(destination.bounds, to: view)
            {
                cancelFlight()
            }
        }

        private func cancelFlight() {
            flightID += 1
            flyingIcon.layer.removeAllAnimations()
            flyingIcon.isHidden = true
            destination.alpha = 1
        }
    }
#endif
