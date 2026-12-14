import AppKit
import Testing
@testable import QuickMD

@Suite("BearEditorialTests")
@MainActor
struct BearEditorialTests {
    @Test func allPalettesResolveAndDifferentiateDarkAndLight() {
        for style in PaletteStyle.allCases {
            let p = Palette.for(style.isDark ? .dark : .light, style: style)
            #expect(p.background != p.text)
            #expect(p.sidebarBackground != p.text)
            #expect(p.tagBackground != p.tagText)
        }
        #expect(!PaletteStyle.paper.isDark)
        #expect(!PaletteStyle.alabaster.isDark)
        #expect(!PaletteStyle.sepia.isDark)
        #expect(PaletteStyle.graphite.isDark)
        #expect(PaletteStyle.obsidianInk.isDark)
    }

    @Test func typographyStylesProduceValidFontsAndKeepCodeMonospaced() {
        for style in TypographyStyle.allCases {
            let body = Design.font(size: 16, style: style)
            #expect(body.pointSize == 16)
            #expect(Design.columnWidth(size: 16, style: style) > Design.columnWidth(size: 12, style: style))
        }
        let mono = Design.monoFont(size: 14)
        #expect(mono.isFixedPitch)
    }

    @Test func nestedTagsGetBearPillAttributesWithoutTouchingHeadingsOrCode() {
        let md = "# Heading\n\nWork on #project/quickmd and #design, skip `#code` and #123.\n"
        let storage = NSTextStorage(string: md)
        MarkdownStyler.restyle(storage, size: 16, theme: .light, typography: .sans, paletteStyle: .paper)
        let ns = md as NSString

        let headingLoc = ns.range(of: "# Heading").location
        #expect(storage.attribute(.qmTag, at: headingLoc, effectiveRange: nil) == nil)

        let nestedLoc = ns.range(of: "#project/quickmd").location
        #expect(storage.attribute(.qmTag, at: nestedLoc, effectiveRange: nil) as? String == "project/quickmd")
        #expect(storage.attribute(.backgroundColor, at: nestedLoc, effectiveRange: nil) != nil)

        let codeLoc = ns.range(of: "#code").location
        #expect(storage.attribute(.qmTag, at: codeLoc, effectiveRange: nil) == nil)

        let numLoc = ns.range(of: "#123").location
        #expect(storage.attribute(.qmTag, at: numLoc, effectiveRange: nil) == nil)
    }

    @Test func wikilinksAndAliasesReceiveTargetAttributeAndDimBrackets() {
        let md = "See [[Daily Note]] and [[Architecture|the design]].\n"
        let storage = NSTextStorage(string: md)
        MarkdownStyler.restyle(storage, size: 16, theme: .light, typography: .sans, paletteStyle: .paper)
        let ns = md as NSString

        let plain = ns.range(of: "Daily Note")
        #expect(storage.attribute(.qmWikilink, at: plain.location, effectiveRange: nil) as? String == "Daily Note")

        let openBracket = ns.range(of: "[[").location
        #expect(storage.attribute(.qmSyntax, at: openBracket, effectiveRange: nil) != nil)

        let alias = ns.range(of: "the design")
        #expect(storage.attribute(.qmWikilink, at: alias.location, effectiveRange: nil) as? String == "Architecture")
    }
}
