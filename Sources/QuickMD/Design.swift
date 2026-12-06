import AppKit

/// Files shipped next to the binary: KaTeX and Mermaid for export and
/// print. In the app they sit in Contents/Resources; under `swift run`
/// they're read from the repo's Resources folder.
enum AppResources {
    static func url(_ path: String) -> URL? {
        if let base = Bundle.main.resourceURL {
            let url = base.appendingPathComponent(path)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        #if DEBUG
        let repo = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources").appendingPathComponent(path)
        return FileManager.default.fileExists(atPath: repo.path) ? repo : nil
        #else
        return nil
        #endif
    }
}

/// The one look of the app, after iA Writer: a single monospaced face,
/// a ~66 character column centred in the window, generous leading,
/// a blue caret, markdown's marks in quiet grey. No themes to pick
/// beyond light and dark, no fonts to choose, nothing in the margins.
enum Design {
    static let defaultSize: CGFloat = 16
    /// Characters per line before extra width becomes margin.
    static let measure: CGFloat = 66
    /// Line height as a multiple of the font size.
    static let leading: CGFloat = 1.65
    /// Code blocks and tables sit a touch smaller than prose.
    static let codeScale: CGFloat = 0.92
    /// Heading sizes relative to body, H1…H3; H4+ are body size.
    static let headingScale: [CGFloat] = [1.55, 1.28, 1.1]
    /// Air above a heading, in body sizes, H1…H3 (H4+ use the last).
    static let headingSpaceAbove: [CGFloat] = [1.55, 1.2, 0.85]
    /// Top and bottom padding inside the text container at rest.
    static let verticalInset: CGFloat = 48
    /// How far down the viewport the caret sits in typewriter mode (0…1).
    static let typewriterAnchor: CGFloat = 0.42
    /// Focus mode fades other paragraphs to this fraction of their alpha.
    static let focusDim: CGFloat = 0.36

    static func font(size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        .monospacedSystemFont(ofSize: size, weight: weight)
    }

    /// Width of the text column in points at `size`.
    static func columnWidth(size: CGFloat) -> CGFloat {
        let advance = ("0" as NSString).size(withAttributes: [.font: font(size: size)]).width
        return (advance * measure).rounded()
    }

    static let cssFamily = "ui-monospace, \"SF Mono\", Menlo, monospace"
}

func srgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// CSS hex for an sRGB colour.
func cssHex(_ color: NSColor) -> String {
    let c = color.usingColorSpace(.sRGB) ?? .gray
    return String(format: "#%02X%02X%02X", Int((c.redComponent * 255).rounded()),
                  Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
}

/// Every colour the editor and the exported page use.
struct Palette {
    let background: NSColor
    let text: NSColor
    /// Headings and bold: a step stronger than the body.
    let strong: NSColor
    /// Markdown's own marks — `#`, `**`, backticks, fences, link URLs.
    let syntax: NSColor
    /// Rules, panel frames, table lines.
    let divider: NSColor
    /// Ground behind inline code, code blocks and tables.
    let codeBackground: NSColor
    let link: NSColor
    let cursor: NSColor
    let selection: NSColor
    /// Behind `==marked==` text.
    let highlight: NSColor
    /// Behind the current Find match.
    let findHighlight: NSColor

    static func `for`(_ theme: Theme) -> Palette {
        let blue = srgb(0x1AA9FF)
        switch theme {
        case .light:
            // Warm paper, ink a step cooler than pure black — quieter than
            // stark white, clearer than the older grey wash.
            return Palette(
                background: srgb(0xF6F5F1), text: srgb(0x2C2B28), strong: srgb(0x11100E),
                syntax: srgb(0xA4A29B), divider: srgb(0xE0DED7), codeBackground: srgb(0x2F2A22, 0.05),
                link: srgb(0x0A6FC2), cursor: blue, selection: srgb(0xB3DDFB),
                highlight: srgb(0xFFF0A3), findHighlight: srgb(0xFFD22E, 0.55)
            )
        case .dark:
            return Palette(
                background: srgb(0x161514), text: srgb(0xD6D3CD), strong: srgb(0xF6F4F0),
                syntax: srgb(0x6A6761), divider: srgb(0x32302B), codeBackground: srgb(0xFFF6E6, 0.055),
                link: srgb(0x5CB8F5), cursor: blue, selection: srgb(0x1F4A6B),
                highlight: srgb(0x5A4B12), findHighlight: srgb(0xFAC747, 0.42)
            )
        }
    }
}
