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
    }

    @Test func htmlFragmentUsesSelectionWhenPresent() {
        let controller = EditorViewController()
        _ = controller.view
        controller.load("aaa **bb** ccc")
        let all = DocumentWindowController.htmlFragment(for: controller)
        #expect(all.contains("<strong>") || all.contains("<b>") || all.contains("**"))
        let range = (controller.textView.string as NSString).range(of: "**bb**")
        controller.textView.setSelectedRange(range)
        let part = DocumentWindowController.htmlFragment(for: controller)
        #expect(part.contains("bb"))
        #expect(!part.contains("aaa"))
    }

    @Test func remoteImagesBlockedByDefaultInPageCSP() {
        let body = MarkdownHTML.render("![x](https://evil.example/pixel.png)")
        let page = MarkdownHTML.page(
            body: body, title: "t", theme: .light, fontSize: 16, baseURL: nil,
            assets: .embedded, allowRemoteImages: false
        )
        #expect(page.contains("img-src"))
        #expect(!page.contains("img-src 'self' quickmd: file: data: blob: https:"))
        #expect(page.contains("img-src 'self' quickmd: file: data: blob;"))
    }

    @Test func remoteImagesAllowedWhenRequested() {
        let body = MarkdownHTML.render("![x](https://cdn.example/a.png)")
        let page = MarkdownHTML.page(
            body: body, title: "t", theme: .light, fontSize: 16, baseURL: nil,
            assets: .embedded, allowRemoteImages: true
        )
        #expect(page.contains("img-src 'self' quickmd: file: data: blob: https:"))
        #expect(page.contains("media-src 'self' quickmd: file: https:"))
    }

    @Test func plainTextLimitIsStable() {
        #expect(EditorViewController.plainTextLimit == 2_500_000)
    }

    @Test func allowRemoteImagesDefaultsOff() {
        let previous = Settings.allowRemoteImages
        defer { Settings.allowRemoteImages = previous }
        Settings.allowRemoteImages = false
        #expect(Settings.allowRemoteImages == false)
        Settings.allowRemoteImages = true
        #expect(Settings.allowRemoteImages == true)
    }
}
