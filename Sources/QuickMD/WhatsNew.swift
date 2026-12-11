import AppKit

/// Quiet “What’s New” sheet shown once per marketing version after update.
/// Keeps the writing surface free of splash screens; Help › What’s New
/// can reopen the same text.
enum WhatsNew {
    /// Bundled highlights for the current marketing version. Update when
    /// cutting a release (keep short — one view, no marketing carousel).
    static let highlights: [String] = [
        "Live agent writing with an optional glow on new paragraphs",
        "View › Changes Since Open (⌥⌘D) for a diff since you opened the note",
        "Front-matter properties strip when a note starts with YAML",
        "CLI: QuickMD file.md and QuickMD --wait for $EDITOR",
        "Copy as Rich Text; remote images off by default in export and print",
    ]

    static var marketingVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// True when this install has not yet acknowledged the current version.
    static var shouldOffer: Bool {
        let seen = UserDefaults.standard.string(forKey: "LastSeenWhatsNewVersion") ?? ""
        return seen != marketingVersion
    }

    static func markSeen() {
        UserDefaults.standard.set(marketingVersion, forKey: "LastSeenWhatsNewVersion")
    }

    /// Body text for the alert / Help command.
    static var body: String {
        let bullets = highlights.map { "• \($0)" }.joined(separator: "\n")
        return String(format: L("QuickMD %@ brings:"), marketingVersion) + "\n\n" + bullets
    }

    @MainActor
    static func present(force: Bool = false) {
        guard force || shouldOffer else { return }
        let alert = NSAlert()
        alert.messageText = L("What’s New")
        alert.informativeText = body
        alert.addButton(withTitle: L("OK"))
        alert.runModal()
        markSeen()
    }
}
