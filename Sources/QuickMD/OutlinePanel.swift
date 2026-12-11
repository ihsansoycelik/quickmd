import AppKit

/// View › Go to Heading…: a small non-activating list of the note's
/// headings, so long notes stay navigable without a sidebar.
@MainActor
final class OutlinePanel: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private unowned let textView: NSTextView
    private var panel: NSPanel?
    private let table = NSTableView()
    private var headings: [Headings.Heading] = []
    private var observers: [Any] = []

    private static let rowHeight: CGFloat = 26
    private static let width: CGFloat = 280
    private static let maxRows = 12

    init(textView: NSTextView) {
        self.textView = textView
        super.init()
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    var isOpen: Bool { panel?.isVisible == true }

    func toggle() {
        if isOpen { close() } else { open() }
    }

    func open() {
        headings = Headings.find(in: textView.string)
        if panel == nil { panel = makePanel() }
        table.reloadData()
        selectNearest()
        guard let panel, let window = textView.window else { return }
        if panel.parent == nil { window.addChildWindow(panel, ordered: .above) }
        place(in: window)
        panel.orderFront(nil)
        observe(window)
    }

    func close() {
        guard let panel else { return }
        removeObservers()
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    func handle(_ selector: Selector) -> Bool {
        guard isOpen else { return false }
        switch selector {
        case #selector(NSResponder.moveUp(_:)):
            select((table.selectedRow - 1 + max(headings.count, 1)) % max(headings.count, 1))
            return true
        case #selector(NSResponder.moveDown(_:)):
            select((table.selectedRow + 1) % max(headings.count, 1))
            return true
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)):
            jump()
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            close()
            return true
        default:
            return false
        }
    }

    private func makePanel() -> NSPanel {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false

        table.headerView = nil
        table.rowHeight = Self.rowHeight
        table.allowsEmptySelection = false
        table.focusRingType = .none
        table.style = .plain
        table.backgroundColor = .clear
        table.intercellSpacing = .zero
        table.delegate = self
        table.dataSource = self
        table.target = self
        table.action = #selector(clicked)
        table.doubleAction = #selector(jump)
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("heading"))
        table.addTableColumn(column)
        scroll.documentView = table

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.width, height: Self.rowHeight * 4),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        let chrome = NSVisualEffectView()
        chrome.material = .menu
        chrome.state = .active
        chrome.wantsLayer = true
        chrome.layer?.cornerRadius = 10
        chrome.translatesAutoresizingMaskIntoConstraints = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        chrome.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: chrome.topAnchor, constant: 6),
            scroll.bottomAnchor.constraint(equalTo: chrome.bottomAnchor, constant: -6),
            scroll.leadingAnchor.constraint(equalTo: chrome.leadingAnchor, constant: 6),
            scroll.trailingAnchor.constraint(equalTo: chrome.trailingAnchor, constant: -6),
        ])
        panel.contentView = chrome
        return panel
    }

    private func place(in window: NSWindow) {
        guard let panel else { return }
        let rows = min(max(headings.count, 1), Self.maxRows)
        let height = CGFloat(rows) * Self.rowHeight + 12
        var frame = panel.frame
        frame.size = NSSize(width: Self.width, height: height)
        let screen = window.frame
        frame.origin = NSPoint(x: screen.midX - Self.width / 2, y: screen.maxY - 140 - height)
        panel.setFrame(frame, display: true)
    }

    private func selectNearest() {
        guard !headings.isEmpty else { return }
        let caret = textView.selectedRange().location
        var best = 0
        for (i, heading) in headings.enumerated() where heading.location <= caret {
            best = i
        }
        select(best)
    }

    private func select(_ row: Int) {
        guard !headings.isEmpty else { return }
        let row = max(0, min(row, headings.count - 1))
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    @objc private func clicked() {
        // Single click selects; Return / double-click jumps.
    }

    @objc private func jump() {
        let row = table.selectedRow
        guard row >= 0, row < headings.count else { return close() }
        let location = headings[row].location
        textView.window?.makeFirstResponder(textView)
        textView.setSelectedRange(NSRange(location: location, length: 0))
        textView.scrollRangeToVisible(NSRange(location: location, length: 0))
        close()
    }

    private func observe(_ window: NSWindow) {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.close() }
            },
            center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.close() }
            },
        ]
    }

    private func removeObservers() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { max(headings.count, 1) }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let label = NSTextField(labelWithString: "")
        label.lineBreakMode = .byTruncatingTail
        if headings.isEmpty {
            label.stringValue = L("No headings in this note")
            label.textColor = .secondaryLabelColor
        } else {
            let heading = headings[row]
            let indent = String(repeating: "  ", count: max(0, heading.level - 1))
            label.stringValue = indent + heading.title
            label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: heading.level == 1 ? .semibold : .regular)
        }
        return label
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { !headings.isEmpty }
}
