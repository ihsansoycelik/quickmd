import AppKit
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private var appearanceObservation: NSKeyValueObservation?
    private var settingsObserver: Any?
    private var vaultControllers: [VaultWindowController] = []

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Bundle ID change: bring settings/bookmarks from the old domain first.
        LegacyDefaults.migrateIfNeeded()
        // The shared controller must exist before any file is opened.
        _ = QuickMDDocumentController()
        FolderAccess.restore()
        NSApp.mainMenu = MainMenu.build(target: self)
        NSApp.servicesProvider = self
        Settings.applicationAppearanceUpdater = { [weak self] in self?.applyApplicationAppearance() }
        applyApplicationAppearance()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // "System" follows macOS when it switches between light and dark.
        appearanceObservation = NSApp.observe(\.effectiveAppearance) { _, _ in
            DispatchQueue.main.async {
                guard Settings.themePreference == .system else { return }
                NotificationCenter.default.post(name: .editorSettingsChanged, object: nil)
            }
        }
        // Increase Contrast picks a different fixed appearance (Theme.appearanceName).
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { _ in NotificationCenter.default.post(name: .editorSettingsChanged, object: nil) }
        // Menus, panels and controls use the app's appearance too, so a
        // forced Light/Dark never leaves a system-drawn control behind.
        settingsObserver = NotificationCenter.default.addObserver(
            forName: .editorSettingsChanged, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.applyApplicationAppearance() } }
        #if !APPSTORE
        // Set by scripts/build-app.sh --install; the App Store build only does it from the menu.
        if CommandLine.arguments.contains("--make-default") {
            makeDefault(nil)
        }
        openCLIFilesIfNeeded()
        #endif
        offerWelcomeIfNeeded()
        // After the first-launch default-app offer, surface What’s New once
        // per marketing version (skipped on brand-new installs that just saw welcome).
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            guard Settings.hasCompletedWelcome else { return }
            // First install: mark the current version seen so the sheet waits for an update.
            if UserDefaults.standard.string(forKey: "LastSeenWhatsNewVersion") == nil {
                WhatsNew.markSeen()
                return
            }
            WhatsNew.present()
        }
    }

    @objc func showWhatsNew(_ sender: Any?) {
        WhatsNew.present(force: true)
    }

    @objc func openFolder(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = L("Open Folder…")
        if panel.runModal() == .OK, let url = panel.url {
            openVault(at: url)
        }
    }

    func openVault(at url: URL) {
        let std = url.standardizedFileURL
        if let existing = vaultControllers.first(where: { $0.index.rootURL == std }) {
            existing.showWindow(nil)
            existing.window?.makeKeyAndOrderFront(nil)
            return
        }
        let controller = VaultWindowController(folderURL: std)
        vaultControllers.append(controller)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    func vaultDidClose(_ controller: VaultWindowController) {
        vaultControllers.removeAll { $0 === controller }
    }

    #if !APPSTORE
    /// `QuickMD note.md` / `QuickMD --wait note.md`: open paths from argv.
    private func openCLIFilesIfNeeded() {
        guard !LaunchArgs.files.isEmpty else { return }
        for url in LaunchArgs.files {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                openVault(at: url)
                continue
            }
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { document, _, error in
                if let error {
                    NSApp.presentError(error)
                    return
                }
                if let markdown = document as? MarkdownDocument {
                    WaitMode.track(markdown)
                }
            }
        }
    }
    #endif

    /// First launch: one quiet offer to become the default .md app, then
    /// leave the writing surface alone. Matches the roadmap's welcome step
    /// without a splash screen or wizard.
    private func offerWelcomeIfNeeded() {
        guard !Settings.hasCompletedWelcome else { return }
        Settings.hasCompletedWelcome = true
        guard !AppDelegate.isDefaultApp else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self else { return }
            let alert = NSAlert()
            alert.messageText = L("Use QuickMD for Markdown files?")
            alert.informativeText = L("Finder can open .md notes in QuickMD by default. You can change this later in Settings.")
            alert.addButton(withTitle: L("Make Default for .md"))
            alert.addButton(withTitle: L("Not Now"))
            if alert.runModal() == .alertFirstButtonReturn {
                self.makeDefault(nil)
            }
        }
    }

    /// App-wide appearance: a fixed Light/Dark choice reaches menus and
    /// panels; System leaves AppKit following macOS.
    private func applyApplicationAppearance() {
        let wanted = Settings.themePreference == .system
            ? nil : NSAppearance(named: Settings.theme.appearanceName)
        guard NSApp.appearance?.name != wanted?.name else { return }
        NSApp.appearance = wanted
    }

    // MARK: Services

    /// Services › New QuickMD Note With Selection, from any app.
    @objc func newNoteWithSelection(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let text = pasteboard.string(forType: .string), !text.isEmpty else {
            error.pointee = L("No text was selected.") as NSString
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        (NSDocumentController.shared as? QuickMDDocumentController)?.newDocument(text: normalized)
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        #if !APPSTORE
        // CLI / $EDITOR launches open the given file(s) instead of a blank.
        if LaunchArgs.opensFromCLI { return false }
        #endif
        return true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Clicking the Dock icon after minimizing should bring the note
        // back, not create another blank one. Settings alone being open
        // doesn't count as a visible document.
        let miniaturized = NSApp.windows.filter { $0.isMiniaturized }
        if !miniaturized.isEmpty {
            miniaturized.forEach { $0.deminiaturize(nil) }
            miniaturized.first?.makeKeyAndOrderFront(nil)
            return true
        }
        guard !flag else { return true }
        if let document = NSDocumentController.shared.documents.first {
            document.showWindows()
        } else {
            NSDocumentController.shared.newDocument(nil)
        }
        return true
    }

    // MARK: Default app

    static let markdownTypes = ["net.daringfireball.markdown"]

    static var isDefaultApp: Bool {
        guard let type = UTType("net.daringfireball.markdown"),
              let current = NSWorkspace.shared.urlForApplication(toOpen: type) else { return false }
        return current.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL
    }

    /// Makes QuickMD the app Finder and Quick Look offer for .md files.
    @objc func makeDefault(_ sender: Any?) {
        if Self.isDefaultApp {
            guard sender != nil else { return }
            let alert = NSAlert()
            alert.messageText = L("QuickMD already opens Markdown files")
            alert.informativeText = L("Finder and Quick Look offer “Open with QuickMD” for .md files.")
            alert.addButton(withTitle: L("OK"))
            alert.runModal()
            return
        }
        let types = Self.markdownTypes.compactMap { UTType($0) }
        let group = DispatchGroup()
        var failure: Error?
        for type in types {
            group.enter()
            NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: type) { error in
                if let error { failure = error }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            // The Settings pane refreshes its button from this state.
            NotificationCenter.default.post(name: .editorSettingsChanged, object: nil)
            guard sender != nil else { return }
            let alert = NSAlert()
            if let failure {
                alert.messageText = L("Couldn’t make QuickMD the default")
                alert.informativeText = failure.localizedDescription
            } else {
                alert.messageText = L("QuickMD now opens Markdown files")
                alert.informativeText = L("Finder and Quick Look will offer “Open with QuickMD” for .md files.")
            }
            alert.runModal()
        }
    }

    // MARK: Preferences

    @objc func reportIssue(_ sender: Any?) {
        NSWorkspace.shared.open(Help.supportURL)
    }

    @objc func showSettings(_ sender: Any?) {
        SettingsWindowController.shared.showWindow(nil)
        SettingsWindowController.shared.window?.makeKeyAndOrderFront(nil)
    }

    /// ⌘T: a blank document, as a tab when tabs are on.
    @objc func newTab(_ sender: Any?) {
        (NSDocumentController.shared as? QuickMDDocumentController)?.newDocument(from: .blank)
    }

    @objc func chooseTheme(_ sender: NSMenuItem) {
        if let theme = ThemePreference(rawValue: sender.representedObject as? String ?? "") { Settings.themePreference = theme }
    }

    @objc func biggerText(_ sender: Any?) { Settings.fontSize += 1 }
    @objc func smallerText(_ sender: Any?) { Settings.fontSize -= 1 }
    @objc func defaultTextSize(_ sender: Any?) { Settings.fontSize = Design.defaultSize }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(chooseTheme(_:)):
            menuItem.state = Settings.themePreference.rawValue == menuItem.representedObject as? String ? .on : .off
        default:
            break
        }
        return true
    }
}
