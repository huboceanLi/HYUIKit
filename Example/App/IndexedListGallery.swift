#if canImport(HYUIListView)
    import HYUIKit
    import HYUIListView
    import UIKit

    extension Catalog {
        func indexedContactsPage() -> UIButton {
            let button = row(
                "索引通讯录", icon: "person.text.rectangle", subtitle: "字母索引、头像预取、单行刷新与阅读锚点"
            ) { [weak self] source in
                guard let self else { return }
                nav.push(IndexedListGallery(), source: .anchor(source))
            }
            button.accessibilityIdentifier = "gallery.HYListView.index"
            return button
        }
    }

    /// 用同一份通讯录演示索引、可见性、异步预取、局部刷新和阅读位置恢复。
    final class IndexedListGallery: UIViewController {
        private struct Contact: Identifiable, Equatable {
            let id: String
            let name: String
            var isHeader = false
        }

        private lazy var context = view.hyDesignSource()
        private let status = UILabel()
        private let menu = UIButton(configuration: .plain())
        private var contacts: [Contact] = []
        private var favorites = Set<String>()
        private var visible = Set<String>()
        private var pending: [String: Task<Void, Never>] = [:]
        private var avatars: [String: UIImage] = [:]
        private var saved: HYListAnchor<String>?
        private var inserted = 0
        private var cancelled = 0
        private var scrolling = false
        private var statusScheduled = false

        private lazy var list = HYListView<Contact, UIButton>(
            height: { [weak self] contact, _ in
                let font = UIFont.preferredFont(
                    forTextStyle: .body, compatibleWith: self?.traitCollection)
                return ceil(font.lineHeight) + (contact.isHeader ? 14 : 32)
            },
            isPinnedHeader: { $0.isHeader },
            makeView: { UIButton(configuration: .plain()) },
            configure: { [weak self] button, contact in self?.bind(button, to: contact) })

        override func viewDidLoad() {
            super.viewDidLoad()
            status.numberOfLines = 2
            status.font = .preferredFont(forTextStyle: .footnote)
            status.adjustsFontForContentSizeCategory = true
            menu.showsMenuAsPrimaryAction = true
            menu.configuration?.image = UIImage(systemName: "ellipsis.circle")
            menu.accessibilityIdentifier = "list.index.options"
            view.addSubview(status)
            view.addSubview(menu)
            view.addSubview(list)
            list.indexHapticsEnabled = true
            list.onWillDisplay = { [weak self] _, contact in
                guard let self, !contact.isHeader else { return }
                self.visible.insert(contact.id)
                self.loadAvatar(contact)
                self.scheduleStatus()
            }
            list.onDidEndDisplaying = { [weak self] _, contact in
                guard let self, !contact.isHeader else { return }
                self.visible.remove(contact.id)
                self.cancelAvatar(contact)
                self.scheduleStatus()
            }
            list.prefetch = .init(
                rows: 8,
                start: { [weak self] rows in
                    for row in rows { self?.loadAvatar(row) }
                },
                cancel: { [weak self] rows in
                    for row in rows { self?.cancelAvatar(row) }
                })
            list.onScroll = { [weak self] event in
                guard let self else { return }
                switch event {
                case .willBeginDragging: self.scrolling = true
                case .didEndDragging(let decelerate): self.scrolling = decelerate
                case .didEndDecelerating: self.scrolling = false
                default: return
                }
                self.scheduleStatus()
            }
            let names =
                "Ada Ben Chloe David Eva Finn Grace Hana Iris Jade Kai Lily Max Noah Owen Pia Quinn Rose Sam Theo Uma Vera Will Xia Yuki Zoe"
            var entries: [HYListIndexEntry<String>] = []
            for first in names.split(separator: " ") {
                let letter = String(first.prefix(1))
                entries.append(.init(letter, id: letter))
                contacts.append(.init(id: letter, name: letter, isHeader: true))
                for last in ["Chen", "Davis", "Ito", "Kim", "Lee", "Roy", "Wu", "Zhang"] {
                    let name = "\(first) \(last)"
                    contacts.append(.init(id: name, name: name))
                }
            }
            list.sectionIndex = entries
            list.apply(contacts)
            context.bind(self) { page, snapshot, _ in
                snapshot.apply(to: page.view)
                page.title = snapshot.text("索引通讯录")
                page.view.backgroundColor = snapshot.design.color(.background)
                page.view.tintColor = snapshot.design.color(.primary)
                page.status.textColor = snapshot.design.color(.textSecondary)
                page.menu.accessibilityLabel = snapshot.text("通讯录操作")
                page.updateMenu()
                page.scheduleStatus()
                page.list.invalidatePresentation()
            }
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            let area = GalleryLayout.content(in: view)
            let rtl = view.effectiveUserInterfaceLayoutDirection == .rightToLeft
            let width = min(48, area.width)
            let limit = CGSize(width: area.width - width, height: area.height)
            let height = min(area.height, max(48, ceil(status.sizeThatFits(limit).height)))
            menu.frame = CGRect(
                x: rtl ? area.minX : area.maxX - width, y: area.minY,
                width: width, height: height)
            status.frame = CGRect(
                x: rtl ? menu.frame.maxX : area.minX, y: area.minY,
                width: limit.width, height: height)
            list.frame = CGRect(
                x: area.minX, y: menu.frame.maxY, width: area.width,
                height: max(0, area.height - height))
        }

        private func bind(_ button: UIButton, to contact: Contact) {
            let design = context.snapshot.design
            var config = UIButton.Configuration.plain()
            config.contentInsets = .init(top: 0, leading: 14, bottom: 0, trailing: 36)
            config.title = contact.name + (favorites.contains(contact.id) ? "  ★" : "")
            config.titleLineBreakMode = .byTruncatingTail
            config.baseForegroundColor = design.color(.textPrimary)
            if !contact.isHeader {
                config.image = avatars[contact.id] ?? UIImage(systemName: "person.crop.circle")
                config.imagePadding = 12
            }
            button.configuration = config
            button.contentHorizontalAlignment = .leading
            button.backgroundColor = design.color(contact.isHeader ? .canvas : .background)
            button.isUserInteractionEnabled = !contact.isHeader
            button.accessibilityTraits = contact.isHeader ? .header : .button
            let actionID = UIAction.Identifier("contact.favorite")
            button.removeAction(identifiedBy: actionID, for: .primaryActionTriggered)
            guard !contact.isHeader else { return }
            button.addAction(
                UIAction(identifier: actionID) { [weak self] _ in
                    guard let self else { return }
                    if !self.favorites.insert(contact.id).inserted {
                        self.favorites.remove(contact.id)
                    }
                    self.list.reconfigure(ids: [contact.id])
                }, for: .primaryActionTriggered)
        }

        // 用可取消的延时模拟头像读取。预取转为可见时共用同一任务。
        private func loadAvatar(_ contact: Contact) {
            let id = contact.id
            guard pending[id] == nil, avatars[id] == nil else { return }
            pending[id] = Task { [weak self] in
                do { try await Task.sleep(nanoseconds: 450_000_000) } catch { return }
                guard let self, !Task.isCancelled else { return }
                self.pending[id] = nil
                let initial = contact.name.prefix(1).lowercased()
                self.avatars[id] = UIImage(systemName: "\(initial).circle.fill")
                self.list.reconfigure(ids: [id])
                self.scheduleStatus()
            }
            scheduleStatus()
        }

        private func cancelAvatar(_ contact: Contact) {
            guard !visible.contains(contact.id), let task = pending.removeValue(forKey: contact.id)
            else { return }
            task.cancel()
            cancelled += 1
            scheduleStatus()
        }

        private func scheduleStatus() {
            guard !statusScheduled else { return }
            statusScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.statusScheduled = false
                let snapshot = self.context.snapshot
                let phase = snapshot.text(self.scrolling ? "滚动中" : "轻点联系人切换收藏")
                let format = snapshot.text("可见 %d · 加载 %d · 已取消 %d")
                self.status.text =
                    phase + "\n"
                    + String(format: format, self.visible.count, self.pending.count, self.cancelled)
                self.view.setNeedsLayout()
            }
        }

        private func updateMenu() {
            let snapshot = context.snapshot
            menu.menu = UIMenu(children: [
                UIAction(title: snapshot.text("顶部插入并保留位置")) { [weak self] _ in
                    guard let self else { return }
                    self.inserted += 1
                    let name = "Alex \(self.inserted)"
                    self.contacts.insert(.init(id: name, name: name), at: 1)
                    self.list.apply(self.contacts, preserving: .top)
                },
                UIAction(title: snapshot.text("记住阅读位置")) { [weak self] _ in
                    guard let self else { return }
                    self.saved = self.list.captureAnchor()
                    self.updateMenu()
                },
                UIAction(title: snapshot.text("返回阅读位置"), attributes: saved == nil ? .disabled : [])
                { [weak self] _ in
                    guard let self, let anchor = self.saved else { return }
                    self.list.restoreAnchor(anchor, animated: true)
                },
            ])
        }
    }
#endif
