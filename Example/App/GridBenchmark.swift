#if canImport(HYUIGridView)
    import HYUIGridView
    import HYUIKit
    import UIKit

    /// 比较同步主线程工作量。预先生成模型，计时区间外核对视口，避免把校验成本记到某一方。
    @MainActor
    final class GridBenchmark: NSObject, UICollectionViewDataSource {
        struct Result {
            let name: String
            var first = 0.0
            var scroll = 0.0
            var jumps = 0.0
            var created = 0
            var bound = 0
            var mismatches = 0

            var summary: String {
                let times = String(format: "%.2f / %.2f / %.2f ms", first, scroll, jumps)
                return "\(name)  \(times)\n\(created) / \(bound) / \(mismatches)"
            }
        }

        private struct Entry: Identifiable, Equatable { let id: Int }
        private let data = (0..<10_000).map { Entry(id: $0) }
        private var result = Result(name: "")
        private let labels = NSHashTable<UILabel>.weakObjects()

        private final class Cell: UICollectionViewCell {
            let label = UILabel()

            override init(frame: CGRect) {
                super.init(frame: frame)
                contentView.addSubview(label)
            }

            @available(*, unavailable)
            required init?(coder: NSCoder) { fatalError() }

            override func layoutSubviews() {
                super.layoutSubviews()
                label.frame = contentView.bounds
            }
        }

        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int)
            -> Int
        {
            data.count
        }

        func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath)
            -> UICollectionViewCell
        {
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: "entry", for: indexPath)
            if let cell = cell as? Cell { bind(cell.label, data[indexPath.item]) }
            return cell
        }

        private func bind(_ label: UILabel, _ item: Entry) {
            if label.tag == 0 {
                labels.add(label)
                result.created += 1
                label.textAlignment = .center
                label.font = .preferredFont(forTextStyle: .caption1)
            }
            result.bound += 1
            label.tag = item.id + 1
            label.text = String(item.id)
            label.backgroundColor =
                item.id.isMultiple(of: 2) ? .secondarySystemFill : .tertiarySystemFill
        }

        private func makeCollection(size: CGFloat) -> UICollectionView {
            let layout = UICollectionViewFlowLayout()
            layout.itemSize = CGSize(width: size, height: size)
            layout.minimumInteritemSpacing = 0
            layout.minimumLineSpacing = 0
            let collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
            collection.contentInsetAdjustmentBehavior = .never
            collection.register(Cell.self, forCellWithReuseIdentifier: "entry")
            collection.dataSource = self
            collection.isPrefetchingEnabled = false
            return collection
        }

        /// 两者使用四列、相同整数边长、相同视口。单轮仅挂载一个视图。
        func run(in host: UIView, useGrid: Bool) async -> Result {
            result = Result(name: useGrid ? "HYGridView" : "UICollectionView")
            labels.removeAllObjects()
            let side = max(1, floor(host.bounds.width / 4))
            let box = CGRect(x: 0, y: 0, width: side * 4, height: host.bounds.height)
            let start = CACurrentMediaTime()
            let viewport: UIView
            let move: (CGFloat) -> Void
            if useGrid {
                let grid = HYGridView<Entry, UILabel>(
                    columns: 4, makeView: { UILabel() },
                    configure: {
                        [weak self] label, entry in self?.bind(label, entry)
                    })
                viewport = grid
                move = { grid.setContentOffset(y: $0) }
                grid.frame = box
                host.addSubview(grid)
                grid.apply(data)
            } else {
                let collection = makeCollection(size: side)
                viewport = collection
                move = { collection.contentOffset.y = $0 }
                collection.frame = box
                host.addSubview(collection)
                collection.reloadData()
            }
            defer { viewport.removeFromSuperview() }
            viewport.layoutIfNeeded()
            result.first = (CACurrentMediaTime() - start) * 1000
            validate(in: host, side: side, y: 0, box: box)
            for step in 1...272 {
                if Task.isCancelled { break }
                let y = step <= 240 ? CGFloat(step * 10) : CGFloat((step * 997) % 2400) * side
                let before = CACurrentMediaTime()
                move(y)
                viewport.layoutIfNeeded()
                let elapsed = (CACurrentMediaTime() - before) * 1000
                if step <= 240 { result.scroll += elapsed } else { result.jumps += elapsed }
                validate(in: host, side: side, y: y, box: box)
                if step.isMultiple(of: 12) { await Task.yield() }
            }
            return result
        }

        private func validate(in host: UIView, side: CGFloat, y: CGFloat, box: CGRect) {
            let lower = Int(y / side) * 4
            let upper = min(data.count, Int(ceil((y + box.height) / side)) * 4)
            var visible = Set<Int>()
            for label in labels.allObjects where label.isDescendant(of: host) {
                var ancestor = label.superview
                while let view = ancestor, view !== host, !view.isHidden {
                    ancestor = view.superview
                }
                guard ancestor === host else { continue }
                let frame = label.convert(label.bounds, to: host)
                guard frame.intersection(box).height > 0 else { continue }
                let id = label.tag - 1
                let expectedX = CGFloat(id % 4) * side
                let expectedY = CGFloat(id / 4) * side - y
                if abs(frame.minY - expectedY) > 0.5 || abs(frame.minX - expectedX) > 0.5
                    || label.text != String(id) || !visible.insert(id).inserted
                {
                    result.mismatches += 1
                }
            }
            if visible != Set(lower..<upper) { result.mismatches += 1 }
        }
    }
#endif

#if canImport(HYUIGridView)
    final class GridBenchmarkGallery: UIViewController {
        private let run = UIButton(configuration: .filled())
        private let report = UITextView()
        private let viewport = UIView()
        private var task: Task<Void, Never>?
        private var results: [GridBenchmark.Result] = []
        private lazy var source = view.hyDesignSource()

        override func viewDidLoad() {
            super.viewDidLoad()
            for child in [run, report, viewport] { view.addSubview(child) }
            viewport.clipsToBounds = true
            viewport.isUserInteractionEnabled = false
            report.backgroundColor = .clear
            report.isEditable = false
            run.accessibilityIdentifier = "grid.compare"
            run.addTarget(self, action: #selector(compare), for: .primaryActionTriggered)
            source.bind(self) { page, snapshot, _ in
                snapshot.apply(to: page.view)
                page.view.backgroundColor = snapshot.design.color(.background)
                page.run.tintColor = snapshot.design.color(.primary)
                page.title = snapshot.text("网格性能对比")
                page.run.configuration?.title = snapshot.text("运行对比")
                page.report.font = snapshot.design.font(HYFont.f15.medium)
                page.report.textColor = snapshot.design.color(.textPrimary)
                page.updateReport()
            }
        }

        private func updateReport() {
            let snapshot = source.snapshot
            let key = "一万项 · 四列\n首屏 / 滚动 240 步 / 跳转 32 次\n创建 / 绑定 / 错位"
            report.text = ([snapshot.text(key)] + results.map(\.summary)).joined(separator: "\n\n")
        }

        @objc private func compare() {
            guard task == nil, viewport.bounds.width >= 40, viewport.bounds.height > 0 else {
                return
            }
            run.isEnabled = false
            results = []
            updateReport()
            let benchmark = GridBenchmark()
            task = Task { [weak self, viewport] in
                for useGrid in [true, false] {
                    let result = await benchmark.run(in: viewport, useGrid: useGrid)
                    guard !Task.isCancelled else { return }
                    self?.results.append(result)
                    self?.updateReport()
                }
                self?.stop()
            }
        }

        private func stop() {
            task?.cancel()
            task = nil
            run.isEnabled = true
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            stop()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            let area = GalleryLayout.content(in: view, maxWidth: 520)
            run.frame = CGRect(x: area.minX, y: area.minY, width: area.width, height: 46)
            report.frame = CGRect(
                x: area.minX, y: run.frame.maxY, width: area.width,
                height: min(300, max(0, area.height - 46) * 0.65))
            let box = CGRect(
                x: area.minX, y: report.frame.maxY, width: area.width,
                height: max(0, area.maxY - report.frame.maxY))
            if viewport.bounds.size != box.size { stop() }
            viewport.frame = box
        }
    }
#endif
