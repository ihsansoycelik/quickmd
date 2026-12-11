import AppKit
import Foundation
import Testing
@testable import QuickMD

/// Pure helpers for agent-era features (no AppKit UI required).
struct AgentEraTests {
    @Test func unifiedDiffShowsInsertAndDelete() {
        let diff = TextDiff.unified(
            from: "alpha\nbeta\ngamma\n",
            to: "alpha\nBETA\ngamma\ndelta\n"
        )
        #expect(diff.contains("--- opened"))
        #expect(diff.contains("+++ current"))
        #expect(diff.contains("-beta"))
        #expect(diff.contains("+BETA"))
        #expect(diff.contains("+delta"))
        #expect(diff.contains(" alpha") || diff.contains(" gamma"))
    }

    @Test func identicalTextsHaveEmptyDiff() {
        #expect(TextDiff.unified(from: "same\n", to: "same\n").isEmpty)
        #expect(!TextDiff.differs("a", "a"))
        #expect(TextDiff.differs("a", "b"))
    }

    @Test func frontMatterFieldsParseSimpleYAML() {
        let text = """
        ---
        title: Plan
        status: draft
        tags: [a, b]
        ---

        # Body
        """
        let fields = FrontMatter.fields(in: text)
        #expect(fields.contains(where: { $0.key == "title" && $0.value == "Plan" }))
        #expect(fields.contains(where: { $0.key == "status" && $0.value == "draft" }))
        #expect(fields.contains(where: { $0.key == "tags" }))
        #expect(FrontMatter.fields(in: "# No fence\n").isEmpty)
    }

    @Test func launchArgsParseWaitAndFiles() {
        LaunchArgs.parse(["QuickMD", "--wait", "~/notes/plan.md", "other.md"])
        #expect(LaunchArgs.waitForClose)
        #expect(LaunchArgs.files.count == 2)
        #expect(LaunchArgs.opensFromCLI)
        LaunchArgs.parse(["QuickMD", "--render", "x.md"])
        #expect(!LaunchArgs.waitForClose)
        #expect(LaunchArgs.files.isEmpty)
        // Reset so later tests don't inherit --wait.
        LaunchArgs.parse(["QuickMD"])
    }
}

@MainActor
struct AgentEraUITests {
    @Test func highlightExternalChangesDefaultsOn() {
        let defaults = UserDefaults.standard
        let key = "HighlightExternalChanges"
        let previous = defaults.object(forKey: key)
        defaults.removeObject(forKey: key)
        #expect(Settings.highlightExternalChanges)
        Settings.highlightExternalChanges = false
        #expect(!Settings.highlightExternalChanges)
        if let previous {
            defaults.set(previous, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    @Test func frontMatterBannerRefreshForYAMLNotes() {
        let controller = EditorViewController()
        _ = controller.view
        controller.load("""
        ---
        title: Demo
        ---

        Hello
        """)
        let fields = FrontMatter.fields(in: controller.currentText)
        #expect(fields.count == 1)
        controller.refreshFrontMatterBanner()
        controller.load("# No matter\n")
        #expect(FrontMatter.fields(in: controller.currentText).isEmpty)
    }

    @Test func openBaselineSurvivesLaterEdits() {
        let document = MarkdownDocument()
        document.text = "opened\n"
        document.captureOpenBaselineIfNeeded()
        #expect(document.textAtOpen == "opened\n")
        document.text = "changed by agent\n"
        document.captureOpenBaselineIfNeeded()
        #expect(document.textAtOpen == "opened\n")
    }

    @Test func whatsNewTracksSeenVersion() {
        let defaults = UserDefaults.standard
        let key = "LastSeenWhatsNewVersion"
        let previous = defaults.string(forKey: key)
        defaults.removeObject(forKey: key)
        #expect(WhatsNew.shouldOffer)
        WhatsNew.markSeen()
        #expect(!WhatsNew.shouldOffer)
        #expect(defaults.string(forKey: key) == WhatsNew.marketingVersion)
        if let previous {
            defaults.set(previous, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}

/// Keystroke restyle budget on a mid-size note with a fence index.
/// Product target on a developer Mac is < 16 ms for large files (plain-text
/// mode past the limit). CI uses a looser ceiling so the gate stays useful.
@MainActor
struct LargeFilePerfTests {
    @Test func editedParagraphRestyleStaysInteractive() {
        let text = PerfProbeTests.sample(blocks: 40)
        let storage = NSTextStorage(string: text)
        let index = FenceIndex()
        MarkdownStyler.restyle(storage, size: 15, theme: .dark, fenceIndex: index)
        let ns = text as NSString
        let mid = ns.length / 2
        let paragraph = ns.paragraphRange(for: NSRange(location: mid, length: 0))
        storage.beginEditing()
        storage.replaceCharacters(in: NSRange(location: paragraph.location, length: 1), with: "X")
        storage.endEditing()
        let start = DispatchTime.now().uptimeNanoseconds
        MarkdownStyler.restyle(storage, size: 15, theme: .dark, edited: paragraph, fenceIndex: index)
        let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        #expect(ms < 250, "edited restyle took \(ms) ms")
        #expect(EditorViewController.plainTextLimit == 2_500_000)
    }
}
