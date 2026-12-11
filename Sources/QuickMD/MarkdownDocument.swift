import AppKit
import UniformTypeIdentifiers

/// One markdown file. The text lives in the editor while a window is
/// open; `text` is the copy used before the window exists and for
/// saving.
@objc(MarkdownDocument)
final class MarkdownDocument: NSDocument {
    var text = ""
    /// How the file was stored (encoding, mark, line breaks), kept for
    /// writing it back the same way. The editor works in `\n` only.
    private var format = TextFile(text: "")
    weak var editor: EditorViewController?
    /// Snapshot of the note when this window first showed it — basis for
    /// View › Changes Since Open. External reloads don't rewrite it.
    private(set) var textAtOpen: String?
    /// Set while reloading a change another app wrote, so it plays in live.
    private var reloadingLive = false
    /// True while the dirty-vs-disk sheet is up, so a storm of change
    /// notifications doesn't open a second alert.
    private var offeringConflict = false

    override class var autosavesInPlace: Bool { true }

    override class var readableTypes: [String] {
        ["net.daringfireball.markdown", "public.plain-text", "public.text"]
    }

    override class var writableTypes: [String] { ["net.daringfireball.markdown", "public.plain-text"] }

    override class func isNativeType(_ type: String) -> Bool { writableTypes.contains(type) }

    override func makeWindowControllers() {
        addWindowController(DocumentWindowController(document: self))
    }

    /// With "Open documents in tabs" on, a new window joins the front
    /// document window as a tab, and an untouched blank document it
    /// replaces closes.
    override func showWindows() {
        guard Settings.opensInTabs,
              let window = windowControllers.first?.window,
              window.tabbedWindows == nil || window.tabbedWindows?.count == 1,
              !window.isVisible else {
            super.showWindows()
            return
        }
        let others = NSDocumentController.shared.documents.filter { $0 !== self }
        let host = (NSApp.mainWindow ?? NSApp.keyWindow).flatMap { main in
            others.contains { $0.windowControllers.contains { $0.window === main } } ? main : nil
        } ?? others.lazy.compactMap { $0.windowControllers.first?.window }.first { $0.isVisible }
        if let host {
            host.addTabbedWindow(window, ordered: .above)
        }
        super.showWindows()
        window.makeKeyAndOrderFront(nil)

        // Opening a file into a fresh app closes the empty Untitled tab.
        if fileURL != nil {
            for case let blank as MarkdownDocument in others
            where blank.fileURL == nil && !blank.isDocumentEdited && blank.currentText.isEmpty {
                blank.close()
            }
        }
    }

    private var currentText: String { editor?.currentText ?? text }

    override func data(ofType typeName: String) throws -> Data {
        if let editor { text = editor.currentText }
        return try format.encode(text)
    }

    override func read(from data: Data, ofType typeName: String) throws {
        format = try TextFile.decode(data)
        text = format.text
        format.text = ""  // one copy of a big note is enough
        if textAtOpen == nil { textAtOpen = text }
        if reloadingLive { editor?.play(text) } else { editor?.load(text) }
    }

    /// Captures the baseline once the editor is attached (untitled notes
    /// never go through `read`).
    func captureOpenBaselineIfNeeded() {
        guard textAtOpen == nil else { return }
        textAtOpen = currentText
    }

    /// A file changed on disk by another app (an agent writing a
    /// report, a sync) reloads quietly when there's nothing unsaved
    /// here to lose. With live writing on, the change types itself in
    /// and the window comes forward, without taking the keyboard.
    /// When the note is dirty, ask instead of silently ignoring the disk.
    override func presentedItemDidChange() {
        super.presentedItemDidChange()
        DispatchQueue.main.async { [weak self] in
            guard let self, let url = self.fileURL,
                  let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
                    .contentModificationDate,
                  let known = self.fileModificationDate, modified > known else { return }
            if self.isDocumentEdited {
                self.offerDiskConflict(at: url, modified: modified)
                return
            }
            self.reloadFromDisk(url)
        }
    }

    private func reloadFromDisk(_ url: URL) {
        reloadingLive = Settings.liveWriting && editor != nil
        defer { reloadingLive = false }
        do {
            try revert(toContentsOf: url, ofType: fileType ?? "net.daringfireball.markdown")
        } catch {
            presentError(error)
            return
        }
        if reloadingLive, let window = windowControllers.first?.window {
            window.tabGroup?.selectedWindow = window
            window.orderFrontRegardless()
        }
    }

    private func offerDiskConflict(at url: URL, modified: Date) {
        guard !offeringConflict, let window = windowControllers.first?.window else { return }
        offeringConflict = true
        // A dirty background tab must come forward so the sheet is visible.
        window.tabGroup?.selectedWindow = window
        window.orderFrontRegardless()
        let alert = NSAlert()
        alert.messageText = L("This note changed on disk")
        alert.informativeText = L("Another app changed the file while you have unsaved edits. Keep your version, or reload and lose your edits.")
        alert.addButton(withTitle: L("Keep Mine"))
        alert.addButton(withTitle: L("Reload from Disk"))
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self else { return }
            self.offeringConflict = false
            if response == .alertSecondButtonReturn {
                self.reloadFromDisk(url)
            } else {
                // Accept the newer mtime so we don't re-prompt until the
                // next external write; the next Save still writes our text.
                self.fileModificationDate = modified
            }
        }
    }

    override func printOperation(withSettings printSettings: [NSPrintInfo.AttributeKey: Any]) throws -> NSPrintOperation {
        guard let view = editor?.textView else { throw CocoaError(.featureUnsupported) }
        let operation = NSPrintOperation(view: view, printInfo: printInfo)
        operation.jobTitle = displayName
        return operation
    }
}
