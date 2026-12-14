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

/// Editorial typography profiles: Bear-inspired Sans (default) and Serif
/// for prose, plus Mono for the classic iA Writer feel. Code blocks and
/// tables always stay monospaced.
enum TypographyStyle: String, CaseIterable {
    case sans
    case serif
    case mono

    var displayName: String {
        switch self {
        case .sans: return L("Sans")
        case .serif: return L("Serif")
        case .mono: return L("Mono")
        }
    }

    var cssFamily: String {
        switch self {
        case .sans: return "-apple-system, BlinkMacSystemFont, \"SF Pro Text\", system-ui, sans-serif"
        case .serif: return "\"New York\", ui-serif, Georgia, serif"
        case .mono: return "ui-monospace, \"SF Mono\", Menlo, monospace"
        }
    }
}

/// Curated editorial palettes shared with `shared/tokens.json`.
enum PaletteStyle: String, CaseIterable {
    case paper
    case alabaster
    case sepia
    case graphite
    case obsidianInk

    var isDark: Bool {
        switch self {
        case .paper, .alabaster, .sepia: return false
        case .graphite, .obsidianInk: return true
        }
    }

    var displayName: String {
        switch self {
        case .paper: return L("Paper")
        case .alabaster: return L("Alabaster")
        case .sepia: return L("Sepia")
        case .graphite: return L("Graphite")
        case .obsidianInk: return L("Obsidian Ink")
        }
    }
}

/// Editorial layout tokens: calm Bear-inspired typography, a ~66 character
/// reading column centred in the window, generous leading, quiet syntax marks.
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

    static func monoFont(size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        .monospacedSystemFont(ofSize: size, weight: weight)
    }

    static func font(size: CGFloat, weight: NSFont.Weight = .regular, style: TypographyStyle = .sans) -> NSFont {
        switch style {
        case .mono:
            return monoFont(size: size, weight: weight)
        case .sans:
            return .systemFont(ofSize: size, weight: weight)
        case .serif:
            let base = NSFont.systemFont(ofSize: size, weight: weight)
            if let desc = base.fontDescriptor.withDesign(.serif),
               let serif = NSFont(descriptor: desc, size: size) {
                return serif
            }
            return base
        }
    }

    /// Width of the text column in points at `size`.
    static func columnWidth(size: CGFloat, style: TypographyStyle = .sans) -> CGFloat {
        if style == .mono {
            let advance = ("0" as NSString).size(withAttributes: [.font: monoFont(size: size)]).width
            return (advance * measure).rounded()
        }
        // Proportional faces read best around ~41–43em (~660–690pt at 16pt).
        return (size * 42.5).rounded()
    }

    static let cssFamily = "-apple-system, BlinkMacSystemFont, \"SF Pro Text\", system-ui, sans-serif"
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

/// Every colour the editor, vault sidebar and exported page use.
struct Palette {
    let background: NSColor
    let sidebarBackground: NSColor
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
    let wikilink: NSColor
    let cursor: NSColor
    let selection: NSColor
    /// Behind `==marked==` text.
    let highlight: NSColor
    /// Behind the current Find match.
    let findHighlight: NSColor
    /// Bear-style `#tag` pill ground and ink.
    let tagBackground: NSColor
    let tagText: NSColor

    static func `for`(_ theme: Theme, style: PaletteStyle? = nil) -> Palette {
        let resolved: PaletteStyle = style ?? (theme == .dark ? .graphite : .paper)
        switch resolved {
        case .paper:
            return Palette(
                background: srgb(0xFBF9F5), sidebarBackground: srgb(0xF3EFE8),
                text: srgb(0x2B2926), strong: srgb(0x141311),
                syntax: srgb(0xA6A096), divider: srgb(0xE6E0D6),
                codeBackground: srgb(0x2F2A22, 0.055),
                link: srgb(0xC93B32), wikilink: srgb(0xC93B32),
                cursor: srgb(0xD9463E), selection: srgb(0xF7D4D1),
                highlight: srgb(0xFFF0A3), findHighlight: srgb(0xFFD22E, 0.55),
                tagBackground: srgb(0xEFE8DD), tagText: srgb(0x9E362E)
            )
        case .alabaster:
            return Palette(
                background: srgb(0xFFFFFF), sidebarBackground: srgb(0xF6F7F9),
                text: srgb(0x24272B), strong: srgb(0x0F1114),
                syntax: srgb(0x9EA4AE), divider: srgb(0xE5E7EB),
                codeBackground: srgb(0x0F172A, 0.045),
                link: srgb(0x1D63D8), wikilink: srgb(0x1D63D8),
                cursor: srgb(0x2563EB), selection: srgb(0xCFE1FC),
                highlight: srgb(0xFEF08A), findHighlight: srgb(0xFACC15, 0.50),
                tagBackground: srgb(0xEEF2F8), tagText: srgb(0x23539E)
            )
        case .sepia:
            return Palette(
                background: srgb(0xF5EFE0), sidebarBackground: srgb(0xECE3CE),
                text: srgb(0x3A3125), strong: srgb(0x1F1912),
                syntax: srgb(0xA4957E), divider: srgb(0xDFD4BC),
                codeBackground: srgb(0x42331F, 0.06),
                link: srgb(0xA85517), wikilink: srgb(0xA85517),
                cursor: srgb(0xB45309), selection: srgb(0xEED8B5),
                highlight: srgb(0xFCE588), findHighlight: srgb(0xF5C242, 0.52),
                tagBackground: srgb(0xE7DCC4), tagText: srgb(0x874312)
            )
        case .graphite:
            return Palette(
                background: srgb(0x1E1F22), sidebarBackground: srgb(0x17181B),
                text: srgb(0xD9D6D0), strong: srgb(0xF7F5F0),
                syntax: srgb(0x6F6D68), divider: srgb(0x313338),
                codeBackground: srgb(0xFFF8EC, 0.06),
                link: srgb(0xEF6B63), wikilink: srgb(0xEF6B63),
                cursor: srgb(0xEF6B63), selection: srgb(0x4B2B2A),
                highlight: srgb(0x5A4B12), findHighlight: srgb(0xFAC747, 0.42),
                tagBackground: srgb(0x2C2E34), tagText: srgb(0xF08C85)
            )
        case .obsidianInk:
            return Palette(
                background: srgb(0x131416), sidebarBackground: srgb(0x0E0F11),
                text: srgb(0xD4D7DF), strong: srgb(0xF5F7FB),
                syntax: srgb(0x656B78), divider: srgb(0x262932),
                codeBackground: srgb(0xE2E8F0, 0.06),
                link: srgb(0x8B9DFF), wikilink: srgb(0x8B9DFF),
                cursor: srgb(0x8B9DFF), selection: srgb(0x283052),
                highlight: srgb(0x4E4315), findHighlight: srgb(0xFAC747, 0.42),
                tagBackground: srgb(0x20232D), tagText: srgb(0xA8B6FF)
            )
        }
    }
}
