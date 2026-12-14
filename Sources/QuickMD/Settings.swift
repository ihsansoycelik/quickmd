import AppKit

extension Notification.Name {
    /// Posted when size or appearance changes, so every open window restyles.
    static let editorSettingsChanged = Notification.Name("QuickMDEditorSettingsChanged")
}

/// App-wide preferences, kept in UserDefaults. The look itself is fixed
/// (see `Design`); only size and light/dark are the user's.
@MainActor
enum Settings {
    private static let defaults = UserDefaults.standard
    static let sizeRange: ClosedRange<CGFloat> = 11...32

    static var fontSize: CGFloat {
        get {
            let stored = defaults.double(forKey: "TextSize")
            return stored == 0 ? Design.defaultSize : min(max(CGFloat(stored), sizeRange.lowerBound), sizeRange.upperBound)
        }
        set {
            defaults.set(Double(min(max(newValue, sizeRange.lowerBound), sizeRange.upperBound)), forKey: "TextSize")
            changed()
        }
    }

    /// Set by the app delegate so the window appearance is updated
    /// before observers resolve the new theme (notification order is not
    /// guaranteed, and `.system` must no longer see the old fixed look).
    static var applicationAppearanceUpdater: (() -> Void)?

    static var themePreference: ThemePreference {
        get { ThemePreference(rawValue: defaults.string(forKey: "Theme") ?? "") ?? .system }
        set {
            defaults.set(newValue.rawValue, forKey: "Theme")
            applicationAppearanceUpdater?()
            changed()
        }
    }

    static var typographyStyle: TypographyStyle {
        get { TypographyStyle(rawValue: defaults.string(forKey: "TypographyStyle") ?? "") ?? .sans }
        set {
            defaults.set(newValue.rawValue, forKey: "TypographyStyle")
            changed()
        }
    }

    /// Optional curated editorial palette override. `nil` follows Light/Dark
    /// (Paper in light, Graphite in dark).
    static var paletteStyle: PaletteStyle? {
        get {
            guard let raw = defaults.string(forKey: "PaletteStyle"), !raw.isEmpty else { return nil }
            return PaletteStyle(rawValue: raw)
        }
        set {
            if let newValue {
                defaults.set(newValue.rawValue, forKey: "PaletteStyle")
            } else {
                defaults.removeObject(forKey: "PaletteStyle")
            }
            applicationAppearanceUpdater?()
            changed()
        }
    }

    static var theme: Theme {
        if let paletteStyle { return paletteStyle.isDark ? .dark : .light }
        return themePreference.resolve()
    }

    static var resolvedPaletteStyle: PaletteStyle {
        if let paletteStyle { return paletteStyle }
        return themePreference.resolve() == .dark ? .graphite : .paper
    }

    /// Opening another file adds a tab to the front window instead of a new window.
    static var opensInTabs: Bool {
        get { defaults.object(forKey: "OpensInTabs") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "OpensInTabs"); changed() }
    }

    /// When another app (an agent, a script) writes an open note, the
    /// change types itself in and the window comes forward. Off: it just reloads.
    static var liveWriting: Bool {
        get { defaults.object(forKey: "LiveWriting") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "LiveWriting"); changed() }
    }

    /// Soft glow on text an agent just wrote. Off keeps the live reload
    /// without the highlight (plan: “Ayar ile kapatılır”).
    static var highlightExternalChanges: Bool {
        get { defaults.object(forKey: "HighlightExternalChanges") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "HighlightExternalChanges"); changed() }
    }

    /// What File › New starts with.
    static var newDocumentStarter: Starter {
        get { Starter(rawValue: defaults.string(forKey: "NewDocumentStarter") ?? "") ?? .blank }
        set { defaults.set(newValue.rawValue, forKey: "NewDocumentStarter") }
    }

    /// Keep the caret near the middle of the window while typing, as in
    /// MarkEdit, MarkText and iA Writer. Off by default so short notes
    /// don't jump around.
    static var typewriterScrolling: Bool {
        get { defaults.bool(forKey: "TypewriterScrolling") }
        set { defaults.set(newValue, forKey: "TypewriterScrolling"); changed() }
    }

    /// Soften paragraphs away from the caret so the line being written
    /// stands out. Same idea as MarkText's focus mode.
    static var focusMode: Bool {
        get { defaults.bool(forKey: "FocusMode") }
        set { defaults.set(newValue, forKey: "FocusMode"); changed() }
    }

    /// Show a live word count under the window title while writing.
    static var showWordCountInTitle: Bool {
        get { defaults.object(forKey: "ShowWordCountInTitle") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "ShowWordCountInTitle"); changed() }
    }

    /// Set once the first-launch tips have been offered.
    static var hasCompletedWelcome: Bool {
        get { defaults.bool(forKey: "HasCompletedWelcome") }
        set { defaults.set(newValue, forKey: "HasCompletedWelcome") }
    }

    /// Export and print may load `https:` images. Off by default so a
    /// note can't act as a tracking pixel when shared (issue #4).
    static var allowRemoteImages: Bool {
        get { defaults.bool(forKey: "AllowRemoteImages") }
        set { defaults.set(newValue, forKey: "AllowRemoteImages"); changed() }
    }

    private static func changed() {
        NotificationCenter.default.post(name: .editorSettingsChanged, object: nil)
    }
}
