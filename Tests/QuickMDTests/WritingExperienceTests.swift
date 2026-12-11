import AppKit
import Testing
@testable import QuickMD

/// Writing aids that sit in menus and settings: focus dimming, typewriter
/// insets, empty-state starters, and the outline list.
@MainActor
struct WritingExperienceTests {
    @Test func designMeasureAndFocusTokens() {
        #expect(Design.measure == 66)
        #expect(Design.leading == 1.65)
        #expect(Design.focusDim > 0 && Design.focusDim < 1)
        #expect(Design.typewriterAnchor > 0 && Design.typewriterAnchor < 1)
        #expect(Design.columnWidth(size: 16) > Design.columnWidth(size: 12))
    }

    @Test func wordCountsIgnoreNewlines() {
        let counts = DocumentWindowController.counts("one two\nthree\n")
        #expect(counts.words == 3)
        #expect(counts.characters == 12) // "one two" + "three"; newlines are not counted
    }

    @Test func emptyStarterShowsOnlyWhenAskedAndBlank() {
        let controller = EditorViewController()
        _ = controller.view
        controller.load("")
        controller.showsEmptyStarter = true
        #expect(controller.textView.string.isEmpty)
        // The overlay is a sibling of the scroll view; when shown it is not hidden.
        let overlay = controller.view.subviews.first { $0 is EmptyStarterView } as? EmptyStarterView
        #expect(overlay != nil)
        #expect(overlay?.isHidden == false)

        controller.load("# Hello\n")
        #expect(overlay?.isHidden == true)

        controller.load("")
        controller.showsEmptyStarter = false
        #expect(overlay?.isHidden == true)
    }

    @Test func focusModeDimsOtherParagraphs() {
        let previous = Settings.focusMode
        defer { Settings.focusMode = previous }
        Settings.focusMode = true

        let controller = EditorViewController()
        _ = controller.view
        controller.load("First paragraph.\n\nSecond paragraph here.\n")
        let view = controller.textView
        let storage = view.textStorage!
        let second = (view.string as NSString).range(of: "Second").location
        view.setSelectedRange(NSRange(location: second, length: 0))
        // Force the selection path that applies temporary dimming.
        NotificationCenter.default.post(name: NSTextView.didChangeSelectionNotification, object: view)
        controller.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: view))

        let layout = view.layoutManager!
        let firstColor = layout.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) as? NSColor
        let focusColor = layout.temporaryAttribute(.foregroundColor, atCharacterIndex: second, effectiveRange: nil) as? NSColor
        #expect(firstColor != nil, "paragraph away from the caret should be dimmed")
        #expect(focusColor == nil, "caret paragraph should keep its real colour")
    }

    @Test func outlineListsHeadingsInOrder() {
        let note = "# Title\n\nIntro\n\n## Section\n\n### Detail\n"
        let heads = Headings.find(in: note)
        #expect(heads.map(\.title) == ["Title", "Section", "Detail"])
        #expect(heads.map(\.level) == [1, 2, 3])
    }

    @Test func starterPicksHaveSymbolsAndText() {
        for starter in [Starter.note, .todo, .meeting, .dailyLog, .journal] {
            #expect(!starter.displayName.isEmpty)
            #expect(!starter.symbol.isEmpty)
            #expect(!starter.text.isEmpty)
        }
        #expect(Starter.blank.text.isEmpty)
        let log = Starter.dailyLog.text
        #expect(log.hasPrefix("# "))
        #expect(log.contains("\n- \n"))
    }
}
