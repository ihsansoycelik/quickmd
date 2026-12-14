import AppKit

/// Bear-inspired three-column vault window backed by plain `.md` files on disk:
/// 1) Calm sidebar (All Notes, Tasks, Untagged, and nested `#tags`)
/// 2) Note list with search, title, snippet, and relative time
/// 3) Existing `EditorViewController` plus a quiet backlinks strip when linked.
@MainActor
final class VaultWindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation {
    let index: VaultIndex
    private let splitController = NSSplitViewController()
    private let sidebarVC: VaultSidebarViewController
    private let listVC: VaultNoteListViewController
    private let detailVC: VaultDetailViewController
    private var settingsObserver: Any?
    private var activeNote: VaultNote?
    private var activeFile = TextFile(text: "")
    private var saveWork: DispatchWorkItem?
    private var quickOpenPanel: QuickOpenPanel?

    init(folderURL: URL) {
        self.index = VaultIndex(rootURL: folderURL)
        self.index.reload()
        self.sidebarVC = VaultSidebarViewController(index: index)
        self.listVC = VaultNoteListViewController(index: index)
        self.detailVC = VaultDetailViewController()

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1180, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.minSize = NSSize(width: 720, height: 420)
        window.title = folderURL.lastPathComponent
        super.init(window: window)
        window.delegate = self
        windowFrameAutosaveName = "QuickMDVault"

        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebarVC)
        sidebarItem.minimumThickness = 180
        sidebarItem.maximumThickness = 260
        sidebarItem.canCollapse = true

        let listItem = NSSplitViewItem(contentListWithViewController: listVC)
        listItem.minimumThickness = 230
        listItem.maximumThickness = 340
        listItem.canCollapse = true

        let detailItem = NSSplitViewItem(viewController: detailVC)
        detailItem.minimumThickness = 400

        splitController.addSplitViewItem(sidebarItem)
        splitController.addSplitViewItem(listItem)
        splitController.addSplitViewItem(detailItem)
        window.contentViewController = splitController
        if !window.setFrameUsingName("QuickMDVault") { window.center() }

        wireCallbacks()
        applyTheme()
        settingsObserver = NotificationCenter.default.addObserver(
            forName: .editorSettingsChanged, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.applyTheme() } }

        refreshAll()
        if let first = listVC.visibleNotes.first {
            openNote(first)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    deinit {
        if let settingsObserver { NotificationCenter.default.removeObserver(settingsObserver) }
        saveWork?.cancel()
    }

    private func wireCallbacks() {
        sidebarVC.onSelectFilter = { [weak self] filter in
            self?.listVC.filter = filter
            self?.listVC.reload()
        }
        listVC.onSelectNote = { [weak self] note in
            self?.openNote(note)
        }
        listVC.onCreateNote = { [weak self] in
            self?.newVaultNote(nil)
        }
        detailVC.editor.onStatsNeedUpdate = { [weak self] in
            self?.scheduleSave()
        }
        detailVC.editor.textView.onWikilinkClick = { [weak self] target in
            self?.followWikilink(target)
        }
        detailVC.editor.textView.onTagClick = { [weak self] tag in
            self?.sidebarVC.selectTag(tag)
        }
        detailVC.onOpenBacklink = { [weak self] note in
            self?.openNote(note)
        }
    }

    private func refreshAll() {
        sidebarVC.reload()
        listVC.reload()
        if let active = activeNote, let updated = index.notes.first(where: { $0.url == active.url }) {
            activeNote = updated
            detailVC.updateBacklinks(index.backlinks(for: updated))
        }
    }

    func openNote(_ note: VaultNote) {
        flushSave()
        guard let data = try? Data(contentsOf: note.url),
              let decoded = try? TextFile.decode(data) else { return }
        activeNote = note
        activeFile = decoded
        detailVC.editor.textView.baseURL = note.url.deletingLastPathComponent()
        detailVC.editor.load(decoded.text)
        detailVC.updateBacklinks(index.backlinks(for: note))
        listVC.highlight(note: note)
        window?.title = note.title
        window?.subtitle = index.rootURL.lastPathComponent
    }

    private func followWikilink(_ target: String) {
        if let existing = index.resolveWikilink(target) {
            openNote(existing)
            return
        }
        if let created = try? index.createNote(named: target) {
            refreshAll()
            openNote(created)
        }
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.flushSave() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    private func flushSave() {
        saveWork?.cancel()
        saveWork = nil
        guard let note = activeNote else { return }
        let text = detailVC.editor.currentText
        guard let data = try? activeFile.encode(text) else { return }
        try? data.write(to: note.url, options: .atomic)
        if let updated = index.upsert(url: note.url) {
            activeNote = updated
            sidebarVC.reload()
            listVC.reload()
            listVC.highlight(note: updated)
            detailVC.updateBacklinks(index.backlinks(for: updated))
            window?.title = updated.title
        }
    }

    func windowWillClose(_ notification: Notification) {
        flushSave()
        (NSApp.delegate as? AppDelegate)?.vaultDidClose(self)
    }

    private func applyTheme() {
        let theme = Settings.theme
        let palette = Palette.for(theme, style: Settings.resolvedPaletteStyle)
        window?.appearance = NSAppearance(named: theme.appearanceName)
        window?.backgroundColor = palette.background
        sidebarVC.apply(palette: palette)
        listVC.apply(palette: palette)
        detailVC.apply(palette: palette)
    }

    // MARK: Actions

    @objc func toggleSidebar(_ sender: Any?) {
        guard splitController.splitViewItems.count >= 2 else { return }
        let sidebar = splitController.splitViewItems[0]
        let list = splitController.splitViewItems[1]
        let willCollapse = !sidebar.isCollapsed
        sidebar.animator().isCollapsed = willCollapse
        if willCollapse { list.animator().isCollapsed = false }
    }

    @objc func newVaultNote(_ sender: Any?) {
        flushSave()
        guard let created = try? index.createNote(named: L("Untitled")) else { return }
        refreshAll()
        openNote(created)
        window?.makeFirstResponder(detailVC.editor.textView)
    }

    @objc func showQuickOpen(_ sender: Any?) {
        guard let window else { return }
        let panel = QuickOpenPanel(index: index) { [weak self] note, createTitle in
            guard let self else { return }
            if let note {
                self.openNote(note)
            } else if let title = createTitle, let created = try? self.index.createNote(named: title) {
                self.refreshAll()
                self.openNote(created)
            }
        }
        quickOpenPanel = panel
        panel.present(relativeTo: window)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool { true }
}

// MARK: - Sidebar (Bear-style smart filters + nested tags)

@MainActor
private final class VaultSidebarViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    private enum Row {
        case section(String)
        case filter(VaultFilter, String, String, Int)
    }

    private let index: VaultIndex
    private var rows: [Row] = []
    private let scrollView = NSScrollView()
    private let tableView = NSTableView()
    private var currentPalette = Palette.for(.light)
    var onSelectFilter: ((VaultFilter) -> Void)?

    init(index: VaultIndex) {
        self.index = index
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let root = NSView()
        root.wantsLayer = true
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("sidebar"))
        col.resizingMask = .autoresizingMask
        tableView.addTableColumn(col)
        tableView.headerView = nil
        tableView.rowHeight = 28
        tableView.backgroundColor = .clear
        tableView.style = .sourceList
        tableView.dataSource = self
        tableView.delegate = self

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor, constant: 6),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        view = root
    }

    func apply(palette: Palette) {
        currentPalette = palette
        view.layer?.backgroundColor = palette.sidebarBackground.cgColor
        tableView.reloadData()
    }

    func reload() {
        let selectedRow = tableView.selectedRow
        var next: [Row] = [
            .filter(.all, L("All Notes"), "doc.text", index.notes.count),
            .filter(.tasks, L("Tasks"), "checklist", index.notes(for: .tasks).count),
            .filter(.untagged, L("Untagged"), "tray", index.notes(for: .untagged).count),
        ]
        let tags = index.allTags
        if !tags.isEmpty {
            next.append(.section(L("Tags")))
            for t in tags {
                next.append(.filter(.tag(t.tag), "#\(t.tag)", "number", t.count))
            }
        }
        rows = next
        tableView.reloadData()
        if selectedRow >= 0, selectedRow < rows.count {
            tableView.selectRowIndexes(IndexSet(integer: selectedRow), byExtendingSelection: false)
        } else if !rows.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
    }

    func selectTag(_ tag: String) {
        if let idx = rows.firstIndex(where: {
            if case .filter(.tag(let t), _, _, _) = $0 { return t == tag }
            return false
        }) {
            tableView.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
            onSelectFilter?(.tag(tag))
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        if case .section = rows[row] { return true }
        return false
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        if case .section = rows[row] { return false }
        return true
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = NSTableCellView()
        switch rows[row] {
        case .section(let title):
            let label = NSTextField(labelWithString: title.uppercased())
            label.font = .systemFont(ofSize: 10, weight: .semibold)
            label.textColor = currentPalette.syntax
            label.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 12),
                label.centerYAnchor.constraint(equalTo: cell.centerYAnchor, constant: 3),
            ])
        case .filter(_, let title, let symbol, let count):
            let icon = NSImageView()
            icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            icon.contentTintColor = currentPalette.link
            icon.translatesAutoresizingMaskIntoConstraints = false

            let label = NSTextField(labelWithString: title)
            label.font = .systemFont(ofSize: 13, weight: .regular)
            label.textColor = currentPalette.text
            label.lineBreakMode = .byTruncatingTail
            label.translatesAutoresizingMaskIntoConstraints = false

            let badge = NSTextField(labelWithString: count > 0 ? "\(count)" : "")
            badge.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            badge.textColor = currentPalette.syntax
            badge.alignment = .right
            badge.translatesAutoresizingMaskIntoConstraints = false

            cell.addSubview(icon)
            cell.addSubview(label)
            cell.addSubview(badge)
            NSLayoutConstraint.activate([
                icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 10),
                icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 15),
                label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 7),
                label.trailingAnchor.constraint(lessThanOrEqualTo: badge.leadingAnchor, constant: -6),
                label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                badge.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -10),
                badge.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
        }
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = tableView.selectedRow
        guard row >= 0, row < rows.count else { return }
        if case .filter(let filter, _, _, _) = rows[row] {
            onSelectFilter?(filter)
        }
    }
}

// MARK: - Note List (Bear-style title + 2-line preview cards)

@MainActor
private final class VaultNoteListViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private let index: VaultIndex
    var filter: VaultFilter = .all
    private(set) var visibleNotes: [VaultNote] = []
    private let searchField = NSSearchField()
    private let addButton = NSButton()
    private let scrollView = NSScrollView()
    private let tableView = NSTableView()
    private var currentPalette = Palette.for(.light)
    private var highlightedURL: URL?
    var onSelectNote: ((VaultNote) -> Void)?
    var onCreateNote: (() -> Void)?

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f
    }()

    init(index: VaultIndex) {
        self.index = index
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let root = NSView()
        root.wantsLayer = true

        searchField.placeholderString = L("Search notes")
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false

        addButton.image = NSImage(systemSymbolName: "square.and.pencil", accessibilityDescription: L("New"))
        addButton.isBordered = false
        addButton.target = self
        addButton.action = #selector(createTapped)
        addButton.translatesAutoresizingMaskIntoConstraints = false

        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("notes"))
        col.resizingMask = .autoresizingMask
        tableView.addTableColumn(col)
        tableView.headerView = nil
        tableView.rowHeight = 68
        tableView.backgroundColor = .clear
        tableView.intercellSpacing = NSSize(width: 0, height: 1)
        tableView.dataSource = self
        tableView.delegate = self

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(searchField)
        root.addSubview(addButton)
        root.addSubview(scrollView)
        NSLayoutConstraint.activate([
            searchField.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor, constant: 8),
            searchField.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 10),
            searchField.trailingAnchor.constraint(equalTo: addButton.leadingAnchor, constant: -6),
            addButton.centerYAnchor.constraint(equalTo: searchField.centerYAnchor),
            addButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),
            addButton.widthAnchor.constraint(equalToConstant: 24),
            scrollView.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 8),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        view = root
    }

    @objc private func createTapped() { onCreateNote?() }

    func apply(palette: Palette) {
        currentPalette = palette
        view.layer?.backgroundColor = palette.background.cgColor
        addButton.contentTintColor = palette.link
        tableView.reloadData()
    }

    func reload() {
        visibleNotes = index.notes(for: filter, query: searchField.stringValue)
        tableView.reloadData()
        if let highlightedURL, let idx = visibleNotes.firstIndex(where: { $0.url == highlightedURL }) {
            tableView.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
        }
    }

    func highlight(note: VaultNote) {
        highlightedURL = note.url
        if let idx = visibleNotes.firstIndex(where: { $0.url == note.url }) {
            tableView.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
        }
    }

    func controlTextDidChange(_ obj: Notification) { reload() }

    func numberOfRows(in tableView: NSTableView) -> Int { visibleNotes.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let note = visibleNotes[row]
        let cell = NSTableCellView()

        let title = NSTextField(labelWithString: note.title)
        title.font = .systemFont(ofSize: 13.5, weight: .semibold)
        title.textColor = currentPalette.strong
        title.lineBreakMode = .byTruncatingTail
        title.translatesAutoresizingMaskIntoConstraints = false

        let dateStr = Self.relativeFormatter.localizedString(for: note.modifiedAt, relativeTo: Date())
        let date = NSTextField(labelWithString: dateStr)
        date.font = .systemFont(ofSize: 11)
        date.textColor = currentPalette.syntax
        date.setContentHuggingPriority(.required, for: .horizontal)
        date.translatesAutoresizingMaskIntoConstraints = false

        let snippet = NSTextField(wrappingLabelWithString: note.snippet.isEmpty ? note.relativePath : note.snippet)
        snippet.font = .systemFont(ofSize: 12)
        snippet.textColor = currentPalette.text.withAlphaComponent(0.68)
        snippet.maximumNumberOfLines = 2
        snippet.lineBreakMode = .byTruncatingTail
        snippet.translatesAutoresizingMaskIntoConstraints = false

        cell.addSubview(title)
        cell.addSubview(date)
        cell.addSubview(snippet)
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: cell.topAnchor, constant: 8),
            title.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 12),
            title.trailingAnchor.constraint(lessThanOrEqualTo: date.leadingAnchor, constant: -8),
            date.firstBaselineAnchor.constraint(equalTo: title.firstBaselineAnchor),
            date.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -12),
            snippet.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 3),
            snippet.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 12),
            snippet.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -12),
        ])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = tableView.selectedRow
        guard row >= 0, row < visibleNotes.count else { return }
        let note = visibleNotes[row]
        guard note.url != highlightedURL else { return }
        onSelectNote?(note)
    }
}

// MARK: - Detail pane (Editor + quiet Backlinks strip)

@MainActor
private final class VaultDetailViewController: NSViewController {
    let editor = EditorViewController()
    private let backlinksBar = NSStackView()
    private let backlinksContainer = NSView()
    private var backlinksHeight: NSLayoutConstraint?
    private var currentPalette = Palette.for(.light)
    private var backlinks: [VaultNote] = []
    var onOpenBacklink: ((VaultNote) -> Void)?

    override func loadView() {
        let root = NSView()
        addChild(editor)
        editor.view.translatesAutoresizingMaskIntoConstraints = false

        backlinksContainer.wantsLayer = true
        backlinksContainer.translatesAutoresizingMaskIntoConstraints = false
        backlinksBar.orientation = .horizontal
        backlinksBar.spacing = 8
        backlinksBar.alignment = .centerY
        backlinksBar.translatesAutoresizingMaskIntoConstraints = false
        backlinksContainer.addSubview(backlinksBar)

        root.addSubview(editor.view)
        root.addSubview(backlinksContainer)
        let h = backlinksContainer.heightAnchor.constraint(equalToConstant: 0)
        backlinksHeight = h
        NSLayoutConstraint.activate([
            editor.view.topAnchor.constraint(equalTo: root.topAnchor),
            editor.view.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            editor.view.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            editor.view.bottomAnchor.constraint(equalTo: backlinksContainer.topAnchor),
            backlinksContainer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            backlinksContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            backlinksContainer.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            h,
            backlinksBar.leadingAnchor.constraint(equalTo: backlinksContainer.leadingAnchor, constant: 16),
            backlinksBar.trailingAnchor.constraint(lessThanOrEqualTo: backlinksContainer.trailingAnchor, constant: -16),
            backlinksBar.centerYAnchor.constraint(equalTo: backlinksContainer.centerYAnchor),
        ])
        view = root
    }

    func apply(palette: Palette) {
        currentPalette = palette
        backlinksContainer.layer?.backgroundColor = palette.sidebarBackground.cgColor
        updateBacklinks(backlinks)
    }

    func updateBacklinks(_ notes: [VaultNote]) {
        backlinks = notes
        backlinksBar.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard !notes.isEmpty else {
            backlinksHeight?.constant = 0
            backlinksContainer.isHidden = true
            return
        }
        backlinksContainer.isHidden = false
        backlinksHeight?.constant = 34

        let label = NSTextField(labelWithString: "\(L("Backlinks")) (\(notes.count)):")
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = currentPalette.syntax
        backlinksBar.addArrangedSubview(label)

        for (i, note) in notes.prefix(6).enumerated() {
            let btn = NSButton(title: note.title, target: self, action: #selector(backlinkTapped(_:)))
            btn.tag = i
            btn.isBordered = false
            btn.font = .systemFont(ofSize: 12, weight: .medium)
            btn.contentTintColor = currentPalette.wikilink
            backlinksBar.addArrangedSubview(btn)
        }
    }

    @objc private func backlinkTapped(_ sender: NSButton) {
        guard sender.tag >= 0, sender.tag < backlinks.count else { return }
        onOpenBacklink?(backlinks[sender.tag])
    }
}

// MARK: - Obsidian-style Quick Open panel (⌘P)

@MainActor
private final class QuickOpenPanel: NSPanel, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private let index: VaultIndex
    private let onPick: (VaultNote?, String?) -> Void
    private var results: [VaultNote] = []
    private let field = NSSearchField()
    private let table = NSTableView()

    init(index: VaultIndex, onPick: @escaping (VaultNote?, String?) -> Void) {
        self.index = index
        self.onPick = onPick
        self.results = index.notes
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 320),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        isFloatingPanel = true
        level = .floating
        appearance = NSAppearance(named: Settings.theme.appearanceName)

        let root = NSView(frame: contentLayoutRect)
        field.placeholderString = L("Quick Open…")
        field.delegate = self
        field.translatesAutoresizingMaskIntoConstraints = false

        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("quickopen"))
        col.resizingMask = .autoresizingMask
        table.addTableColumn(col)
        table.headerView = nil
        table.rowHeight = 32
        table.dataSource = self
        table.delegate = self
        table.doubleAction = #selector(confirmSelection)
        table.target = self

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(field)
        root.addSubview(scroll)
        NSLayoutConstraint.activate([
            field.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            field.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            field.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            scroll.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        contentView = root
    }

    func present(relativeTo parent: NSWindow) {
        let x = parent.frame.midX - frame.width / 2
        let y = parent.frame.maxY - frame.height - 90
        setFrameOrigin(NSPoint(x: x, y: y))
        makeKeyAndOrderFront(nil)
        makeFirstResponder(field)
        if !results.isEmpty { table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false) }
    }

    func controlTextDidChange(_ obj: Notification) {
        results = index.search(field.stringValue)
        table.reloadData()
        if !results.isEmpty { table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false) }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.insertNewline(_:)) {
            confirmSelection()
            return true
        }
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            close()
            return true
        }
        if selector == #selector(NSResponder.moveDown(_:)), !results.isEmpty {
            let next = min(results.count - 1, max(0, table.selectedRow + 1))
            table.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
            table.scrollRowToVisible(next)
            return true
        }
        if selector == #selector(NSResponder.moveUp(_:)), !results.isEmpty {
            let prev = max(0, table.selectedRow - 1)
            table.selectRowIndexes(IndexSet(integer: prev), byExtendingSelection: false)
            table.scrollRowToVisible(prev)
            return true
        }
        return false
    }

    @objc private func confirmSelection() {
        let row = table.selectedRow
        if row >= 0, row < results.count {
            let picked = results[row]
            close()
            onPick(picked, nil)
        } else {
            let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            close()
            if !text.isEmpty { onPick(nil, text) }
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { results.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let note = results[row]
        let cell = NSTableCellView()
        let label = NSTextField(labelWithString: note.title)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.translatesAutoresizingMaskIntoConstraints = false
        let path = NSTextField(labelWithString: note.relativePath)
        path.font = .systemFont(ofSize: 11)
        path.textColor = .secondaryLabelColor
        path.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(label)
        cell.addSubview(path)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 14),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            path.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -14),
            path.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: path.leadingAnchor, constant: -8),
        ])
        return cell
    }
}
