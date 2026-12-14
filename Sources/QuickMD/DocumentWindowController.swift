import AppKit
import UniformTypeIdentifiers
import WebKit

/// One window per document holding the one view: a live-styled text
/// view that reads like the page and edits like markdown, its marks
/// showing only on the caret's line. No sidebar, no toolbar.
final class DocumentWindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation {
    private let editor = EditorViewController()
    var editorForTests: EditorViewController { editor }
    private var settingsObserver: Any?
    private var positionObservers: [Any] = []
    private var positionSave: Timer?

    private var markdownDocument: MarkdownDocument? { document as? MarkdownDocument }

    init(document: MarkdownDocument) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.minSize = NSSize(width: 420, height: 300)
        // MarkdownDocument.showWindows does the tabbing itself, so it
        // follows the setting and not System Settings' "Prefer tabs".
        window.tabbingMode = Settings.opensInTabs ? .preferred : .disallowed
        window.tabbingIdentifier = "QuickMDDocument"
        super.init(window: window)
        window.delegate = self
        shouldCascadeWindows = true
        windowFrameAutosaveName = "QuickMDDocument"
        window.contentViewController = editor
        if window.frame.width < 600 { window.setContentSize(NSSize(width: 860, height: 720)) }
        if !window.setFrameUsingName("QuickMDDocument") { window.center() }

        settingsObserver = NotificationCenter.default.addObserver(
            forName: .editorSettingsChanged, object: nil, queue: .main
        ) { [weak self] _ in self?.applyTheme() }
        // Quitting skips windowWillClose (sudden termination), so the
        // place is saved a moment after the caret or the view moves.
        let center = NotificationCenter.default
        positionObservers = [
            center.addObserver(forName: NSTextView.didChangeSelectionNotification, object: editor.textView, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.schedulePositionSave() }
            },
            center.addObserver(forName: NSView.boundsDidChangeNotification, object: editor.textView.enclosingScrollView?.contentView, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.schedulePositionSave() }
            },
        ]

        document.editor = editor
        editor.textView.baseURL = document.fileURL?.deletingLastPathComponent()
        editor.onEmptyStarter = { [weak self] starter in self?.applyEmptyStarter(starter) }
        editor.onStatsNeedUpdate = { [weak self] in
            self?.refreshSubtitle()
            self?.refreshEmptyStarter()
        }
        // A note an agent wrote a moment ago (opened right after it was
        // written) plays in from empty, as if it were still being typed.
        if Settings.liveWriting, let written = document.fileModificationDate, -written.timeIntervalSinceNow < 3 {
            editor.play(document.text)
        } else if let url = document.fileURL, let position = Positions.position(for: url) {
            // Prefer the saved viewport for the first progressive chunk so a
            // reopened long note styles what you see, not only the top.
            editor.load(document.text, preferVisibleAt: position.top)
            RunLoop.main.perform(inModes: [.common]) { [weak self] in MainActor.assumeIsolated { self?.editor.restore(position) } }
        } else {
            editor.load(document.text)
        }
        document.captureOpenBaselineIfNeeded()
        refreshEmptyStarter()
        applyTheme()
        refreshSubtitle()
    }

    private func applyEmptyStarter(_ starter: Starter) {
        guard let document = markdownDocument else { return }
        document.text = starter.text
        editor.load(starter.text)
        if !starter.text.isEmpty {
            document.updateChangeCount(.changeDone)
            editor.placeCaretAtFirstBlank()
        }
        refreshEmptyStarter()
        refreshSubtitle()
    }

    private func refreshEmptyStarter() {
        let blank = markdownDocument?.fileURL == nil
            && !(markdownDocument?.isDocumentEdited ?? false)
            && editor.currentText.isEmpty
        editor.showsEmptyStarter = blank
    }

    private func refreshSubtitle() {
        guard let window else { return }
        if editor.isUsingPlainText {
            window.subtitle = L("Plain text · large file")
            return
        }
        guard Settings.showWordCountInTitle else {
            window.subtitle = ""
            return
        }
        let text = editor.currentText
        guard !text.isEmpty else {
            window.subtitle = ""
            return
        }
        let counts = Self.counts(text)
        let minutes = max(1, Int((Double(counts.words) / 230).rounded(.up)))
        window.subtitle = String(format: L("%@ words · %@ min"), Self.number(counts.words), Self.number(minutes))
    }

    /// View › Style Large File: turn Markdown styling back on past the limit.
    @objc func forceStyleLargeFile(_ sender: Any?) {
        editor.forceMarkdownStyle.toggle()
        editor.restyleForDisplay()
        refreshSubtitle()
    }

    func windowWillClose(_ notification: Notification) {
        savePosition()
        WaitMode.documentWillClose(markdownDocument)
    }

    /// View › Changes Since Open (⌥⌘D): unified diff against the text
    /// captured when this window first showed the note.
    @objc func showChangesSinceOpen(_ sender: Any?) {
        guard let window, let document = markdownDocument else { return }
        let baseline = document.textAtOpen ?? ""
        let current = editor.currentText
        let body: String
        if !TextDiff.differs(baseline, current) {
            body = L("No changes since this note was opened.")
        } else {
            body = TextDiff.unified(from: baseline, to: current)
        }
        let alert = NSAlert()
        alert.messageText = L("Changes Since Open")
        alert.informativeText = body.count > 8_000
            ? String(body.prefix(8_000)) + "\n…"
            : body
        alert.addButton(withTitle: L("OK"))
        if TextDiff.differs(baseline, current) {
            alert.addButton(withTitle: L("Copy Diff"))
        }
        alert.beginSheetModal(for: window) { response in
            if response == .alertSecondButtonReturn {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(body, forType: .string)
            }
        }
    }

    private func schedulePositionSave() {
        positionSave?.invalidate()
        positionSave = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.savePosition() }
        }
    }

    private func savePosition() {
        positionSave?.invalidate()
        guard let url = markdownDocument?.fileURL else { return }
        Positions.save(editor.position, for: url)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    deinit {
        if let settingsObserver { NotificationCenter.default.removeObserver(settingsObserver) }
        positionObservers.forEach(NotificationCenter.default.removeObserver)
    }

    override var document: AnyObject? {
        didSet {
            editor.textView.baseURL = markdownDocument?.fileURL?.deletingLastPathComponent()
        }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        editor.retryMissingImages()
        guard let window, window.firstResponder === window || window.firstResponder == nil else { return }
        window.makeFirstResponder(editor.textView)
    }

    override func synchronizeWindowTitleWithDocumentName() {
        super.synchronizeWindowTitleWithDocumentName()
        // A renamed or newly saved file moves the base for relative links.
        editor.textView.baseURL = markdownDocument?.fileURL?.deletingLastPathComponent()
    }

    private func applyTheme() {
        let theme = Settings.theme
        window?.appearance = NSAppearance(named: theme.appearanceName)
        window?.backgroundColor = Palette.for(theme, style: Settings.resolvedPaletteStyle).background
        // Settings › Open documents in tabs should reach windows that
        // are already open, not just the next one.
        window?.tabbingMode = Settings.opensInTabs ? .preferred : .disallowed
        refreshSubtitle()
        refreshEmptyStarter()
    }

    // MARK: Export

    private var documentTitle: String {
        ((markdownDocument?.displayName ?? L("Untitled")) as NSString).deletingPathExtension
    }

    /// The note as a light, standalone page in the current style.
    private func renderedPage(assets: MarkdownHTML.Assets) -> String {
        MarkdownHTML.page(
            body: MarkdownHTML.render(editor.currentText),
            title: documentTitle, theme: .light, fontSize: Settings.fontSize, baseURL: nil, assets: assets,
            allowRemoteImages: Settings.allowRemoteImages
        )
    }

    @objc func exportHTML(_ sender: Any?) {
        guard let window else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.html]
        panel.nameFieldStringValue = documentTitle + ".html"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            do {
                try self.renderedPage(assets: .embedded).write(to: url, atomically: true, encoding: .utf8)
            } catch {
                self.presentError(error)
            }
        }
    }

    @objc func exportPDF(_ sender: Any?) {
        guard let window else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = documentTitle + ".pdf"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            self.printRendered(to: url)
        }
    }

    /// File › Print: the rendered note, as the preview shows it, not the markdown source.
    @objc func printRenderedDocument(_ sender: Any?) { printRendered(to: nil) }

    private var printer: RenderedPrinter?

    private func printRendered(to url: URL?) {
        guard let window else { return }
        let info = (markdownDocument?.printInfo ?? NSPrintInfo.shared).copy() as! NSPrintInfo
        let saving = url != nil
        printer = RenderedPrinter(
            html: renderedPage(assets: .preview), baseURL: markdownDocument?.fileURL?.deletingLastPathComponent(),
            printInfo: info, saveTo: url, window: window
        ) { [weak self] outcome in
            guard let self else { return }
            self.printer = nil
            if case .failed(let message) = outcome {
                let alert = NSAlert()
                alert.messageText = saving ? L("Couldn’t export PDF") : L("Couldn’t print")
                alert.informativeText = message
                alert.addButton(withTitle: L("OK"))
                if let window = self.window { alert.beginSheetModal(for: window) } else { alert.runModal() }
            }
        }
    }

    @objc func copyAsHTML(_ sender: Any?) {
        let html = Self.htmlFragment(for: editor)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(html, forType: .html)
        pasteboard.setString(html, forType: .string)
    }

    /// Edit › Copy as Rich Text: styled paste for Mail, Pages and Notes.
    @objc func copyAsRichText(_ sender: Any?) {
        let source = Self.selectedSource(for: editor)
        let html = MarkdownHTML.render(source)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if let rich = Self.attributed(fromHTML: html) {
            pasteboard.writeObjects([rich])
            pasteboard.setString(rich.string, forType: .string)
        } else {
            // Plain-text apps must get Markdown source, not HTML tags.
            pasteboard.setString(source, forType: .string)
        }
        pasteboard.setString(html, forType: .html)
    }

    /// Selected Markdown, or the whole note when nothing is selected.
    static func selectedSource(for editor: EditorViewController) -> String {
        let range = editor.textView.selectedRange()
        return range.length > 0 ? (editor.currentText as NSString).substring(with: range) : editor.currentText
    }

    /// Body HTML for the selection, or the whole note.
    static func htmlFragment(for editor: EditorViewController) -> String {
        MarkdownHTML.render(selectedSource(for: editor))
    }

    /// HTML fragment → attributed string for the pasteboard (and tests).
    static func attributed(fromHTML html: String) -> NSAttributedString? {
        let wrapped = "<!DOCTYPE html><meta charset=\"utf-8\"><body>\(html)</body>"
        guard let data = wrapped.data(using: .utf8) else { return nil }
        return try? NSAttributedString(
            data: data,
            options: [.documentType: NSAttributedString.DocumentType.html, .characterEncoding: String.Encoding.utf8.rawValue],
            documentAttributes: nil
        )
    }

    /// View › Word Count: counts on request, in a sheet, never a bar.
    @objc func showWordCount(_ sender: Any?) {
        guard let window else { return }
        let text = editor.currentText
        let selection = editor.textView.selectedRange()
        let all = Self.counts(text)
        let alert = NSAlert()
        alert.messageText = String(format: L("%@ words"), Self.number(all.words))
        var lines = [
            String(format: L("%@ characters"), Self.number(all.characters)),
            String(format: L("About %@ min to read"), Self.number(max(1, Int((Double(all.words) / 230).rounded(.up))))),
        ]
        if selection.length > 0 {
            let part = Self.counts((text as NSString).substring(with: selection))
            lines.append(String(format: L("Selection: %@ words, %@ characters"), Self.number(part.words), Self.number(part.characters)))
        }
        alert.informativeText = lines.joined(separator: "\n")
        alert.addButton(withTitle: L("OK"))
        alert.beginSheetModal(for: window)
    }

    /// View › Go to Heading…: jump the caret without a sidebar.
    @objc func showOutline(_ sender: Any?) {
        editor.textView.toggleOutline()
    }

    @objc func toggleTypewriterScrolling(_ sender: Any?) {
        Settings.typewriterScrolling.toggle()
    }

    @objc func toggleFocusMode(_ sender: Any?) {
        Settings.focusMode.toggle()
    }

    static func counts(_ text: String) -> (words: Int, characters: Int) {
        var words = 0
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in words += 1 }
        return (words, text.filter { !$0.isNewline }.count)
    }

    private static func number(_ n: Int) -> String { NumberFormatter.localizedString(from: n as NSNumber, number: .decimal) }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(printRenderedDocument(_:)), #selector(exportPDF(_:)):
            return printer == nil
        case #selector(toggleTypewriterScrolling(_:)):
            menuItem.state = Settings.typewriterScrolling ? .on : .off
        case #selector(toggleFocusMode(_:)):
            menuItem.state = Settings.focusMode ? .on : .off
        case #selector(forceStyleLargeFile(_:)):
            menuItem.state = editor.forceMarkdownStyle ? .on : .off
            menuItem.isHidden = !editor.isUsingPlainText && !editor.forceMarkdownStyle
            return editor.isUsingPlainText || editor.forceMarkdownStyle
        case #selector(showChangesSinceOpen(_:)):
            return true
        default:
            break
        }
        return true
    }
}

/// Tracks documents opened with `--wait` so the process can exit like `$EDITOR`.
enum WaitMode {
    private static var pending = Set<ObjectIdentifier>()

    static func track(_ document: MarkdownDocument) {
        guard LaunchArgs.waitForClose else { return }
        pending.insert(ObjectIdentifier(document))
    }

    static func documentWillClose(_ document: MarkdownDocument?) {
        guard LaunchArgs.waitForClose, let document else { return }
        pending.remove(ObjectIdentifier(document))
        if pending.isEmpty, LaunchArgs.opensFromCLI {
            NSApp.terminate(nil)
        }
    }
}

/// Result of a print or PDF export attempt.
enum RenderedPrintOutcome {
    case succeeded
    case failed(String)
}

/// Prints, or saves as PDF, a rendered page: loads it in a web view off
/// screen, waits for math and diagrams to typeset, then runs the print
/// operation. Lives until the operation ends.
final class RenderedPrinter: NSObject, WKNavigationDelegate {
    private let webView: WKWebView
    private let printInfo: NSPrintInfo
    private let saveTo: URL?
    private weak var window: NSWindow?
    private let done: (RenderedPrintOutcome) -> Void
    private var outcome: RenderedPrintOutcome = .succeeded

    init(
        html: String, baseURL: URL?, printInfo: NSPrintInfo, saveTo: URL?, window: NSWindow,
        done: @escaping (RenderedPrintOutcome) -> Void
    ) {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(PreviewScheme(), forURLScheme: PreviewScheme.scheme)
        // Letter-ish width so the page lays out at print measure.
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 760, height: 1000), configuration: config)
        self.printInfo = printInfo
        self.saveTo = saveTo
        self.window = window
        self.done = done
        super.init()
        webView.navigationDelegate = self
        webView.loadHTMLString(html, baseURL: PreviewScheme.baseURL(for: baseURL))
        // If WebKit never answers, give up so Print and Export stay usable.
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            guard let self, !self.started else { return }
            self.outcome = .failed(L("The page took too long to prepare."))
            self.finish()
        }
    }

    private var started = false

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(navigationAction.request.url?.scheme == PreviewScheme.scheme ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Mermaid lays out after fonts load; give the page a moment.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.run() }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        outcome = .failed(error.localizedDescription)
        finish()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        outcome = .failed(error.localizedDescription)
        finish()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        outcome = .failed(L("The page stopped loading."))
        finish()
    }

    private func run() {
        guard !started else { return }
        started = true
        guard let window else {
            outcome = .failed(L("The window closed before printing finished."))
            return finish()
        }
        printInfo.topMargin = 54
        printInfo.bottomMargin = 54
        printInfo.leftMargin = 54
        printInfo.rightMargin = 54
        printInfo.isHorizontallyCentered = false
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .automatic
        if let saveTo {
            printInfo.jobDisposition = .save
            printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = saveTo
        }
        let operation = webView.printOperation(with: printInfo)
        operation.showsPrintPanel = saveTo == nil
        operation.showsProgressPanel = true
        // A web view's print view needs a real frame, or pages come out blank.
        operation.view?.frame = webView.bounds
        operation.runModal(for: window, delegate: self, didRun: #selector(printDidRun(_:success:contextInfo:)), contextInfo: nil)
    }

    @objc private func printDidRun(_ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
        if !success { outcome = .failed(L("Printing was cancelled or failed.")) }
        finish()
    }

    private var finished = false

    private func finish() {
        guard !finished else { return }
        finished = true
        done(outcome)
    }
}
