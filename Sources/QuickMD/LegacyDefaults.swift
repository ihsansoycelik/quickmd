import Foundation

/// The default bundle ID moved from `com.ursula.quickmd` to
/// `com.ihsansoycelik.quickmd`. That switches the `UserDefaults` domain,
/// so a one-shot copy brings settings, folder bookmarks and note
/// positions across on first launch of the new build.
enum LegacyDefaults {
    static let previousSuite = "com.ursula.quickmd"
    static let migratedFlag = "MigratedDefaultsFromComUrsulaQuickmd"

    /// Keys QuickMD owns in UserDefaults. System / unrelated keys are skipped.
    static let keys = [
        "TextSize", "Theme", "OpensInTabs", "LiveWriting", "HighlightExternalChanges", "NewDocumentStarter",
        "LastSeenWhatsNewVersion",
        "TypewriterScrolling", "FocusMode", "ShowWordCountInTitle", "HasCompletedWelcome",
        "AllowRemoteImages", "FolderBookmarks", "NotePositions",
    ]

    /// Copies missing values from the previous suite into `defaults`.
    /// Idempotent via `migratedFlag`.
    static func migrateIfNeeded(
        into defaults: UserDefaults = .standard,
        previous: UserDefaults? = UserDefaults(suiteName: previousSuite)
    ) {
        guard !defaults.bool(forKey: migratedFlag) else { return }
        defer { defaults.set(true, forKey: migratedFlag) }
        guard let previous else { return }
        for key in keys {
            guard defaults.object(forKey: key) == nil,
                  let value = previous.object(forKey: key) else { continue }
            defaults.set(value, forKey: key)
        }
    }
}
