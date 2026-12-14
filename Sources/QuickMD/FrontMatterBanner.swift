import AppKit

/// A quiet strip above the note listing front-matter keys. The YAML
/// stays in the file; this only surfaces it without a sidebar.
final class FrontMatterBanner: NSView {
    var onReveal: (() -> Void)?

    private let stack = NSStackView()
    private let title = NSTextField(labelWithString: "")
    private let reveal = NSButton(title: "", target: nil, action: nil)
    private var fieldLabels: [NSTextField] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false

        title.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        title.textColor = .secondaryLabelColor
        title.setContentHuggingPriority(.defaultLow, for: .horizontal)

        reveal.bezelStyle = .inline
        reveal.isBordered = false
        reveal.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        reveal.target = self
        reveal.action = #selector(revealClicked)
        reveal.setContentHuggingPriority(.required, for: .horizontal)

        let header = NSStackView(views: [title, reveal])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.distribution = .fill
        header.spacing = 8

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(header)

        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -28),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Updates the strip. Pass an empty list to hide (caller sets `isHidden`).
    func show(fields: [FrontMatter.Field], theme: Theme) {
        title.stringValue = L("Properties")
        reveal.title = L("Show in note")
        fieldLabels.forEach { $0.removeFromSuperview() }
        fieldLabels.removeAll()
        let palette = Palette.for(theme, style: Settings.resolvedPaletteStyle)
        layer?.backgroundColor = palette.codeBackground.withAlphaComponent(0.65).cgColor
        for field in fields.prefix(8) {
            let row = NSTextField(labelWithString: "\(field.key): \(field.value.isEmpty ? "—" : field.value)")
            row.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            row.textColor = palette.text.withAlphaComponent(0.72)
            row.lineBreakMode = .byTruncatingTail
            row.maximumNumberOfLines = 1
            stack.addArrangedSubview(row)
            fieldLabels.append(row)
        }
        if fields.count > 8 {
            let more = NSTextField(labelWithString: String(format: L("%d more…"), fields.count - 8))
            more.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            more.textColor = .tertiaryLabelColor
            stack.addArrangedSubview(more)
            fieldLabels.append(more)
        }
    }

    @objc private func revealClicked() { onReveal?() }
}
