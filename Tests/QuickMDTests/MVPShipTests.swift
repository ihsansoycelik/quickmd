import AppKit
import Testing
@testable import QuickMD

/// Ship-readiness: rich-text copy, remote-image CSP, plain-text threshold.
@MainActor
struct MVPShipTests {
    @Test func copyAsRichTextProducesAttributedString() {
        let html = MarkdownHTML.render("# Hello\n\nA **bold** word.\n")
        let rich = DocumentWindowController.attributed(fromHTML: html)
        #expect(rich != nil)
        #expect(rich?.string.contains("Hello") == true)
        #expect(rich?.string.contains("bold") == true)
        // Bold must survive HTML → attributed; plain string alone is not enough.
        if let rich {
            let ns = rich.string as NSString
            let boldRange = ns.range(of: "bold")
            let helloRange = ns.range(of: "Hello")
            #expect(boldRange.location != NSNotFound)
            #expect(helloRange.location != NSNotFound)
            guard boldRange.location != NSNotFound, helloRange.location != NSNotFound else { return }
            let boldFont = rich.attribute(.font, at: boldRange.location, effectiveRange: nil) as? NSFont
            let headingFont = rich.attribute(.font, at: helloRange.location, effectiveRange: nil) as? NSFont
            #expect(boldFont?.fontDescriptor.symbolicTraits.contains(.bold) == true)
            #expect(headingFont != nil)
            #expect(boldFont != nil)
            if let headingFont, let boldFont {
                #expect(headingFont.pointSize >= boldFont.pointSize)
            }
        }
    }

    @Test func htmlFragmentUsesSelectionWhenPresent() {
        let controller = EditorViewController()
        _ = controller.view
        controller.load("aaa **bb** ccc")
        let all = DocumentWindowController.htmlFragment(for: controller)
        #expect(all.contains("<strong>") || all.contains("<b>"))
        #expect(all.contains("bb"))
        let range = (controller.textView.string as NSString).range(of: "**bb**")
        controller.textView.setSelectedRange(range)
        let part = DocumentWindowController.htmlFragment(for: controller)
        #expect(part.contains("<strong>") || part.contains("<b>"))
        #expect(part.contains("bb"))
        #expect(!part.contains("aaa"))
    }

    @Test func remoteImagesBlockedByDefaultInPageCSP() {
        let body = MarkdownHTML.render("![x](https://evil.example/pixel.png)")
        let page = MarkdownHTML.page(
            body: body, title: "t", theme: .light, fontSize: 16, baseURL: nil,
            assets: .embedded
        )
        #expect(page.contains("img-src"))
        #expect(!page.contains("img-src 'self' quickmd: file: data: blob: https:"))
        #expect(page.contains("img-src 'self' quickmd: file: data: blob:;"))
        #expect(page.contains("media-src 'self' quickmd: file:;"))
        #expect(!page.contains("media-src 'self' quickmd: file: https:"))
    }

    @Test func remoteImagesAllowedWhenRequested() {
        let body = MarkdownHTML.render("![x](https://cdn.example/a.png)")
        let page = MarkdownHTML.page(
            body: body, title: "t", theme: .light, fontSize: 16, baseURL: nil,
            assets: .embedded, allowRemoteImages: true
        )
        #expect(page.contains("img-src 'self' quickmd: file: data: blob: https:"))
        // Images-only: media (audio/video) stays local even when remote images are on.
        #expect(page.contains("media-src 'self' quickmd: file:;"))
        #expect(!page.contains("media-src 'self' quickmd: file: https:"))
    }

    @Test func plainTextLimitIsStable() {
        #expect(EditorViewController.plainTextLimit == 2_500_000)
    }

    @Test func allowRemoteImagesDefaultsOff() {
        let defaults = UserDefaults.standard
        let key = "AllowRemoteImages"
        let previous = defaults.object(forKey: key)
        defer {
            if let previous {
                defaults.set(previous, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }
        defaults.removeObject(forKey: key)
        #expect(Settings.allowRemoteImages == false)
        Settings.allowRemoteImages = true
        #expect(Settings.allowRemoteImages == true)
        Settings.allowRemoteImages = false
        #expect(Settings.allowRemoteImages == false)
    }

    @Test func legacyDefaultsMigratesMissingKeysOnce() {
        let intoSuite = "quickmd.test.legacy.into.\(UUID().uuidString)"
        let into = UserDefaults(suiteName: intoSuite)!
        let prevSuite = "quickmd.test.legacy.prev.\(UUID().uuidString)"
        let previous = UserDefaults(suiteName: prevSuite)!
        defer {
            into.removePersistentDomain(forName: intoSuite)
            previous.removePersistentDomain(forName: prevSuite)
        }
        previous.set(18.0, forKey: "TextSize")
        previous.set(true, forKey: "FocusMode")
        previous.set(["bookmark"], forKey: "FolderBookmarks")
        into.set(22.0, forKey: "TextSize")  // already present: keep
        LegacyDefaults.migrateIfNeeded(into: into, previous: previous)
        #expect(into.double(forKey: "TextSize") == 22.0)
        #expect(into.bool(forKey: "FocusMode") == true)
        #expect((into.array(forKey: "FolderBookmarks") as? [String]) == ["bookmark"])
        #expect(into.bool(forKey: LegacyDefaults.migratedFlag) == true)
        previous.set(false, forKey: "FocusMode")
        LegacyDefaults.migrateIfNeeded(into: into, previous: previous)
        #expect(into.bool(forKey: "FocusMode") == true)  // second run is a no-op
    }
}
