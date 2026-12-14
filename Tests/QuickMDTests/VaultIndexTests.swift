import Foundation
import Testing
@testable import QuickMD

@Suite("VaultIndexTests")
struct VaultIndexTests {
    private func makeTempVault(_ files: [String: String]) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("quickmd-vault-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (rel, body) in files {
            let url = dir.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try body.write(to: url, atomically: true, encoding: .utf8)
        }
        return dir
    }

    @Test func indexesNotesNestedTagsTasksWikilinksAndBacklinks() throws {
        let dir = try makeTempVault([
            "Architecture.md": """
            # System Architecture

            Core notes on #design/systems and #swift.
            - [ ] Wire sidebar
            - [x] Ship 0.9.0

            Links to [[Daily Log]] and [[Missing Note|draft]].
            """,
            "Daily Log.md": """
            # Daily Log

            Reviewed [[Architecture#Overview]] today. #journal
            ```swift
            // #not-a-tag [[NotALink]]
            ```
            """,
            "Plain.md": "Just a quick untagged thought.\n",
            ".git/HEAD": "ref: refs/heads/main\n",
        ])
        defer { try? FileManager.default.removeItem(at: dir) }

        let index = VaultIndex(rootURL: dir)
        index.reload()

        #expect(index.notes.count == 3)
        let arch = try #require(index.resolveWikilink("Architecture"))
        #expect(arch.title == "System Architecture")
        #expect(arch.openTaskCount == 1)
        #expect(arch.tags.contains("design/systems"))
        #expect(arch.tags.contains("swift"))

        let daily = try #require(index.resolveWikilink("Daily Log"))
        #expect(!daily.tags.contains("not-a-tag"))
        #expect(!daily.outgoingLinks.contains("NotALink"))

        let backlinks = index.backlinks(for: arch)
        #expect(backlinks.count == 1)
        #expect(backlinks.first?.stem == "Daily Log")

        #expect(index.notes(for: .tasks).map(\.stem) == ["Architecture"])
        #expect(index.notes(for: .untagged).map(\.stem) == ["Plain"])
        #expect(index.notes(for: .tag("design")).map(\.stem) == ["Architecture"])
        #expect(index.search("System").first?.stem == "Architecture")
    }

    @Test func createsAndUpsertsNewNotesSafely() throws {
        let dir = try makeTempVault([:])
        defer { try? FileManager.default.removeItem(at: dir) }

        let index = VaultIndex(rootURL: dir)
        index.reload()
        let first = try index.createNote(named: "Bear / Notes?")
        let second = try index.createNote(named: "Bear / Notes?")
        #expect(first.url != second.url)
        #expect(index.notes.count == 2)
        #expect(FileManager.default.fileExists(atPath: first.url.path))
    }
}
