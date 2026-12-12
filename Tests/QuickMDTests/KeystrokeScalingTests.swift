import AppKit
import Testing
@testable import QuickMD

/// Typing must cost about the same in a big note as in a small one: the incremental restyle touches the
/// edited paragraph, not the document. Ratios and a loose ceiling instead of tight wall-clock numbers,
/// so the test holds on slow or busy machines. Measured on Apple silicon: ~1.3 ms at 20 KB, ~3.2 ms at 1 MB.
@MainActor
struct KeystrokeScalingTests {
    /// Fastest of several single-character edits in the middle of a note of `megabytes`.
    private func keystrokeMilliseconds(megabytes: Double) -> Double {
        let text = PerfProbeTests.sample(blocks: max(2, Int(megabytes * 1_000_000 / 2800)))
        let ns = text as NSString
        let middle = NSRange(location: ns.length / 2, length: ns.length / 2 - 10)
        let caret = ns.range(of: "Some **bold**", options: [], range: middle).location
        let paragraph = ns.paragraphRange(for: NSRange(location: caret, length: 0))
        let storage = NSTextStorage(string: text)
        let index = FenceIndex()
        MarkdownStyler.restyle(storage, size: 15, theme: .dark, fenceIndex: index)
        var fastest = Double.greatestFiniteMagnitude
        for _ in 0..<9 {
            storage.beginEditing()
            storage.replaceCharacters(in: NSRange(location: paragraph.location, length: 1), with: "X")
            storage.endEditing()
            let start = DispatchTime.now().uptimeNanoseconds
            MarkdownStyler.restyle(storage, size: 15, theme: .dark, edited: paragraph, fenceIndex: index)
            fastest = min(fastest, Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6)
        }
        return fastest
    }

    @Test func keystrokeCostBarelyGrowsWithNoteSize() {
        let small = keystrokeMilliseconds(megabytes: 0.02)
        let large = keystrokeMilliseconds(megabytes: 1.0)  // 50x the text
        #expect(large < max(small * 10, 5), "small \(small) ms, large \(large) ms")
        #expect(large < 50, "a keystroke in a 1 MB note took \(large) ms")
    }
}
