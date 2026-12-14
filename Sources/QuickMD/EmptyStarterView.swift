import AppKit

/// Quiet starter chips shown only on an empty untitled page — Evernote /
/// Raycast-style empty state without a toolbar or sidebar. Typing or
/// picking a template dismisses it.
@MainActor
final class EmptyStarterView: NSView {
    var onPick: ((Starter) -> Void)?

    private let titleLabel = NSTextField(labelWithString: "")
    private let hintLabel = NSTextField(labelWithString: "")
    private let chips = NSStackView()

    /// Templates offered on a blank page. Keep the set short so the page
    /// stays a writing surface, not a dashboard.
    private static let picks: [Starter] = [.note, .todo, .meeting, .dailyLog]

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false

        titleLabel.stringValue = L("Start a note")
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.alignment = .center
        titleLabel.textColor = .labelColor

        hintLabel.stringValue = L("Or just type. Press / for headings, lists and more.")
        hintLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        hintLabel.alignment = .center
        hintLabel.textColor = .secondaryLabelColor

        chips.orientation = .horizontal
        chips.spacing = 8
        chips.alignment = .centerY
        chips.translatesAutoresizingMaskIntoConstraints = false

        for starter in Self.picks {
            chips.addArrangedSubview(chip(for: starter))
        }

        let column = NSStackView(views: [titleLabel, chips, hintLabel])
        column.orientation = .vertical
        column.alignment = .centerX
        column.spacing = 14
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.centerXAnchor.constraint(equalTo: centerXAnchor),
            column.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -24),
            column.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 24),
            column.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -24),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The overlay covers the whole editor so the chips can sit centred, but
    /// clicks on blank paper must reach the text view underneath.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        var view: NSView? = hit
        while let current = view {
            if current is NSButton { return current }
            if current === self { break }
            view = current.superview
        }
        return nil
    }

    private func chip(for starter: Starter) -> NSButton {
        let button = NSButton(title: starter.displayName, target: self, action: #selector(pick(_:)))
        button.bezelStyle = .rounded
        button.isBordered = true
        button.image = NSImage(systemSymbolName: starter.symbol, accessibilityDescription: nil)
        button.imagePosition = .imageLeading
        button.identifier = NSUserInterfaceItemIdentifier(starter.rawValue)
        button.setAccessibilityLabel(starter.displayName)
        return button
    }

    @objc private func pick(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue, let starter = Starter(rawValue: raw) else { return }
        onPick?(starter)
    }

    func apply(theme: Theme) {
        let palette = Palette.for(theme, style: Settings.resolvedPaletteStyle)
        titleLabel.textColor = palette.strong
        hintLabel.textColor = palette.syntax
    }
}
