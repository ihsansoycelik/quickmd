import AppKit

/// QuickMD › Settings… (⌘,): one short pane. The look is fixed, so
/// there is little to set: text size, light or dark, writing aids, and
/// how files open. Every control writes straight to `Settings`; the
/// pane follows changes made from the menus too.
@MainActor
final class SettingsWindowController: NSWindowController {
    static let shared = SettingsWindowController()

    private init() {
        let window = NSWindow(contentViewController: SettingsViewController())
        window.styleMask = [.titled, .closable]
        window.title = L("Settings")
        window.appearance = NSAppearance(named: Settings.theme.appearanceName)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.center()
        // Bump when the pane grows so an older autosaved frame cannot clip new rows.
        window.setFrameAutosaveName("QuickMDSettings.v3")
    }

    override func showWindow(_ sender: Any?) {
        fitContentHeight()
        super.showWindow(sender)
        // The default app may have changed in another app while closed.
        NotificationCenter.default.post(name: .editorSettingsChanged, object: nil)
    }

    /// Grow the fixed window to the current content so a restored frame
    /// from an older build cannot clip newly added rows.
    private func fitContentHeight() {
        guard let window, let content = contentViewController?.view else { return }
        content.layoutSubtreeIfNeeded()
        let fitting = content.fittingSize
        let width = max(fitting.width, 440)
        if abs(window.contentLayoutRect.height - fitting.height) > 1
            || abs(window.contentLayoutRect.width - width) > 1 {
            window.setContentSize(NSSize(width: width, height: fitting.height))
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}

@MainActor
private final class SettingsViewController: NSViewController {
    private var observer: Any?
    private let stack = NSStackView()

    private lazy var size = NSStepper()
    private let sizeLabel = NSTextField(labelWithString: "")
    private lazy var theme = NSSegmentedControl(
        labels: ThemePreference.allCases.map(\.displayName), trackingMode: .selectOne,
        target: self, action: #selector(chooseTheme(_:))
    )
    private lazy var typography = NSSegmentedControl(
        labels: TypographyStyle.allCases.map(\.displayName), trackingMode: .selectOne,
        target: self, action: #selector(chooseTypography(_:))
    )
    private lazy var palette = NSPopUpButton(frame: .zero, pullsDown: false)
    private lazy var tabs = NSButton(checkboxWithTitle: L("Open documents in tabs"), target: self, action: #selector(toggleTabs(_:)))
    private lazy var live = NSButton(checkboxWithTitle: L("Watch agents write live"), target: self, action: #selector(toggleLive(_:)))
    private lazy var highlight = NSButton(checkboxWithTitle: L("Highlight external changes"), target: self, action: #selector(toggleHighlight(_:)))
    private lazy var typewriter = NSButton(checkboxWithTitle: L("Typewriter scrolling"), target: self, action: #selector(toggleTypewriter(_:)))
    private lazy var focus = NSButton(checkboxWithTitle: L("Focus mode"), target: self, action: #selector(toggleFocus(_:)))
    private lazy var wordCount = NSButton(checkboxWithTitle: L("Show word count in title"), target: self, action: #selector(toggleWordCount(_:)))
    private lazy var remoteImages = NSButton(checkboxWithTitle: L("Allow remote images in export and print"), target: self, action: #selector(toggleRemoteImages(_:)))
    private lazy var starter = NSPopUpButton(frame: .zero, pullsDown: false)
    private lazy var defaultApp = NSButton(
        title: L("Make Default for .md"), target: NSApp.delegate, action: #selector(AppDelegate.makeDefault(_:))
    )

    override func loadView() {
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        let root = NSView()
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -28),
            root.widthAnchor.constraint(equalToConstant: 440),
        ])
        view = root

        size.minValue = Double(Settings.sizeRange.lowerBound)
        size.maxValue = Double(Settings.sizeRange.upperBound)
        size.increment = 1
        size.target = self
        size.action = #selector(changeSize(_:))
        size.setAccessibilityLabel(L("Text size"))
        sizeLabel.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let sizeRow = NSStackView(views: [sizeLabel, size])
        sizeRow.spacing = 6

        for s in Starter.allCases {
            starter.addItem(withTitle: s.displayName)
            starter.lastItem?.representedObject = s.rawValue
        }
        starter.target = self
        starter.action = #selector(chooseStarter(_:))
        starter.setAccessibilityLabel(L("New document"))

        palette.addItem(withTitle: L("Auto"))
        palette.lastItem?.representedObject = ""
        for p in PaletteStyle.allCases {
            palette.addItem(withTitle: p.displayName)
            palette.lastItem?.representedObject = p.rawValue
        }
        palette.target = self
        palette.action = #selector(choosePalette(_:))
        palette.setAccessibilityLabel(L("Palette"))

        section(L("Look"), [
            labeled(L("Text size"), sizeRow),
            labeled(L("Font"), typography),
            labeled(L("Appearance"), theme),
            labeled(L("Palette"), palette),
        ])
        section(L("Writing"), [
            toggle(typewriter, L("Keeps the line you’re on near the middle of the window.")),
            toggle(focus, L("Dims everything except the paragraph under the caret.")),
            toggle(wordCount, L("Shows words and reading time under the window title.")),
            labeled(L("New document"), starter),
        ])
        section(L("Files"), [
            toggle(tabs, L("Opening another note adds a tab instead of a new window.")),
            toggle(live, L("When an agent writes an open note, the change types itself in.")),
            toggle(highlight, L("Glows the paragraphs an agent just wrote for a couple of seconds.")),
            toggle(remoteImages, L("Lets HTML, PDF export and Print load https images. Off by default so notes can’t track you.")),
            labeled(L("Default app"), defaultApp),
        ])

        refresh()
        observer = NotificationCenter.default.addObserver(
            forName: .editorSettingsChanged, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    private func section(_ title: String, _ rows: [NSView]) {
        let header = NSTextField(labelWithString: title)
        header.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        header.textColor = .secondaryLabelColor
        let group = NSStackView(views: [header] + rows)
        group.orientation = .vertical
        group.alignment = .leading
        group.spacing = 10
        group.translatesAutoresizingMaskIntoConstraints = false
        group.widthAnchor.constraint(equalToConstant: 384).isActive = true
        stack.addArrangedSubview(group)
    }

    private func labeled(_ title: String, _ content: NSView) -> NSView {
        let label = NSTextField(labelWithString: L(title) + ":")
        label.alignment = .right
        label.setContentHuggingPriority(.required, for: .horizontal)
        let row = NSStackView(views: [label, content])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        // Grow for longer locales (e.g. Turkish "Varsayılan uygulama") instead
        // of clipping at a fixed column width.
        label.widthAnchor.constraint(greaterThanOrEqualToConstant: 110).isActive = true
        return row
    }

    private func toggle(_ button: NSButton, _ help: String) -> NSView {
        let caption = NSTextField(wrappingLabelWithString: L(help))
        caption.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        caption.textColor = .secondaryLabelColor
        caption.maximumNumberOfLines = 3
        let column = NSStackView(views: [button, caption])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 2
        caption.leadingAnchor.constraint(equalTo: column.leadingAnchor, constant: 22).isActive = true
        return column
    }

    private func refresh() {
        size.doubleValue = Double(Settings.fontSize)
        sizeLabel.stringValue = String(format: L("%d pt"), Int(Settings.fontSize))
        theme.selectedSegment = ThemePreference.allCases.firstIndex(of: Settings.themePreference) ?? 0
        typography.selectedSegment = TypographyStyle.allCases.firstIndex(of: Settings.typographyStyle) ?? 0
        let paletteKey = Settings.paletteStyle?.rawValue ?? ""
        if let item = palette.itemArray.first(where: { $0.representedObject as? String == paletteKey }) {
            palette.select(item)
        }
        tabs.state = Settings.opensInTabs ? .on : .off
        live.state = Settings.liveWriting ? .on : .off
        highlight.state = Settings.highlightExternalChanges ? .on : .off
        typewriter.state = Settings.typewriterScrolling ? .on : .off
        focus.state = Settings.focusMode ? .on : .off
        wordCount.state = Settings.showWordCountInTitle ? .on : .off
        remoteImages.state = Settings.allowRemoteImages ? .on : .off
        if let item = starter.itemArray.first(where: { $0.representedObject as? String == Settings.newDocumentStarter.rawValue }) {
            starter.select(item)
        }
        // The pane uses the same forced appearance as the editor.
        view.window?.appearance = NSAppearance(named: Settings.theme.appearanceName)
        defaultApp.title = AppDelegate.isDefaultApp ? L("Default for .md") : L("Make Default for .md")
        defaultApp.isEnabled = !AppDelegate.isDefaultApp
    }

    @objc private func changeSize(_ sender: NSStepper) { Settings.fontSize = CGFloat(sender.doubleValue) }
    @objc private func chooseTheme(_ sender: NSSegmentedControl) {
        Settings.themePreference = ThemePreference.allCases[sender.selectedSegment]
    }
    @objc private func chooseTypography(_ sender: NSSegmentedControl) {
        Settings.typographyStyle = TypographyStyle.allCases[sender.selectedSegment]
    }
    @objc private func choosePalette(_ sender: NSPopUpButton) {
        let raw = sender.selectedItem?.representedObject as? String ?? ""
        Settings.paletteStyle = raw.isEmpty ? nil : PaletteStyle(rawValue: raw)
    }
    @objc private func toggleTabs(_ sender: NSButton) { Settings.opensInTabs = sender.state == .on }
    @objc private func toggleLive(_ sender: NSButton) { Settings.liveWriting = sender.state == .on }
    @objc private func toggleHighlight(_ sender: NSButton) { Settings.highlightExternalChanges = sender.state == .on }
    @objc private func toggleTypewriter(_ sender: NSButton) { Settings.typewriterScrolling = sender.state == .on }
    @objc private func toggleFocus(_ sender: NSButton) { Settings.focusMode = sender.state == .on }
    @objc private func toggleWordCount(_ sender: NSButton) { Settings.showWordCountInTitle = sender.state == .on }
    @objc private func toggleRemoteImages(_ sender: NSButton) { Settings.allowRemoteImages = sender.state == .on }
    @objc private func chooseStarter(_ sender: NSPopUpButton) {
        if let s = Starter(rawValue: sender.selectedItem?.representedObject as? String ?? "") { Settings.newDocumentStarter = s }
    }
}
