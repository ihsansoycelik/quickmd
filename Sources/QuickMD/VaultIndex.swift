import Foundation

/// Filter applied to the Bear-style vault sidebar.
enum VaultFilter: Equatable, Hashable {
    case all
    case tasks
    case untagged
    case tag(String)
}

/// Indexed metadata for a single plain `.md` file inside a vault folder.
/// The file on disk remains the sole source of truth.
struct VaultNote: Equatable, Hashable {
    let url: URL
    let relativePath: String
    let stem: String
    let title: String
    let snippet: String
    let modifiedAt: Date
    let tags: Set<String>
    let outgoingLinks: [String]
    let openTaskCount: Int
    /// Lowercased searchable text (title + path + tags + body excerpt).
    let searchBlob: String
}

/// Pure-Swift local vault index for folder mode: scans `.md` files, extracts
/// Bear-style `#tags` (including nested `#a/b`), Obsidian `[[wikilinks]]`,
/// backlinks, open tasks, and fast in-memory search without external dependencies.
final class VaultIndex {
    let rootURL: URL
    private(set) var notes: [VaultNote] = []

    private static let ignoredDirs: Set<String> = [
        ".git", ".obsidian", ".trash", ".Trash", "node_modules", ".build", "build", ".svn",
    ]
    private static let tagRegex = try! NSRegularExpression(
        pattern: #"(?<![\w/#])#([\p{L}][\p{L}\p{N}_/-]{0,48})(?![\w/-])"#
    )
    private static let wikilinkRegex = try! NSRegularExpression(
        pattern: #"\[\[([^\]\n\r\u2029|#]+)(?:#[^\]\n\r\u2029|]*)?(?:\|[^\]\n\r\u2029]+)?\]\]"#
    )
    private static let openTaskRegex = try! NSRegularExpression(
        pattern: #"^[ \t]*(?:[-*+]|\d+[.)])[ \t]+\[ \]"#,
        options: .anchorsMatchLines
    )

    init(rootURL: URL) {
        self.rootURL = rootURL.standardizedFileURL
    }

    /// Full rescan of the vault directory.
    func reload() {
        var found: [VaultNote] = []
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey, .isRegularFileKey],
            options: [.skipsPackageDescendants]
        ) else {
            notes = []
            return
        }
        for case let url as URL in enumerator {
            let name = url.lastPathComponent
            if name.hasPrefix(".") || Self.ignoredDirs.contains(name) {
                if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    enumerator.skipDescendants()
                }
                continue
            }
            let ext = url.pathExtension.lowercased()
            guard ext == "md" || ext == "markdown" else { continue }
            if let note = parseNote(at: url) {
                found.append(note)
            }
        }
        notes = found.sorted { $0.modifiedAt > $1.modifiedAt }
    }

    /// Re-index a single file after save or creation.
    @discardableResult
    func upsert(url: URL) -> VaultNote? {
        let std = url.standardizedFileURL
        notes.removeAll { $0.url.standardizedFileURL == std }
        guard let note = parseNote(at: std) else { return nil }
        notes.append(note)
        notes.sort { $0.modifiedAt > $1.modifiedAt }
        return note
    }

    /// Remove a deleted note from the index.
    func remove(url: URL) {
        let std = url.standardizedFileURL
        notes.removeAll { $0.url.standardizedFileURL == std }
    }

    /// All tags across the vault, sorted alphabetically with note counts.
    /// Nested tags like `project/quickmd` also surface their parent `project`
    /// only if explicitly present, keeping Bear's crisp list clean.
    var allTags: [(tag: String, count: Int)] {
        var counts: [String: Int] = [:]
        for note in notes {
            for tag in note.tags {
                counts[tag, default: 0] += 1
            }
        }
        return counts
            .map { (tag: $0.key, count: $0.value) }
            .sorted { $0.tag.localizedCaseInsensitiveCompare($1.tag) == .orderedAscending }
    }

    /// Filter notes by sidebar selection and optional search query.
    func notes(for filter: VaultFilter, query: String = "") -> [VaultNote] {
        let filtered: [VaultNote]
        switch filter {
        case .all:
            filtered = notes
        case .tasks:
            filtered = notes.filter { $0.openTaskCount > 0 }
        case .untagged:
            filtered = notes.filter { $0.tags.isEmpty }
        case .tag(let wanted):
            let prefix = wanted + "/"
            filtered = notes.filter { note in
                note.tags.contains(where: { $0 == wanted || $0.hasPrefix(prefix) })
            }
        }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return filtered }
        return rankSearch(filtered, query: trimmed)
    }

    /// Global search across all notes (used by Quick Open).
    func search(_ query: String) -> [VaultNote] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return notes }
        return rankSearch(notes, query: trimmed)
    }

    /// Resolve a `[[wikilink]]` target to a note in the vault.
    func resolveWikilink(_ rawTarget: String) -> VaultNote? {
        let cleaned = rawTarget
            .components(separatedBy: "#").first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !cleaned.isEmpty else { return nil }
        let lower = cleaned.lowercased()
        let lowerMD = lower.hasSuffix(".md") ? lower : lower + ".md"
        if let exactPath = notes.first(where: { $0.relativePath.lowercased() == lowerMD }) {
            return exactPath
        }
        if let exactStem = notes.first(where: { $0.stem.lowercased() == lower }) {
            return exactStem
        }
        return notes.first(where: { $0.title.lowercased() == lower })
    }

    /// Every note in the vault that links to `target` via `[[wikilink]]`.
    func backlinks(for target: VaultNote) -> [VaultNote] {
        let stemLower = target.stem.lowercased()
        let titleLower = target.title.lowercased()
        let relWithoutExt = (target.relativePath as NSString).deletingPathExtension.lowercased()
        return notes.filter { note in
            guard note.url != target.url else { return false }
            return note.outgoingLinks.contains { raw in
                let link = raw.lowercased()
                return link == stemLower || link == titleLower || link == relWithoutExt
            }
        }
    }

    /// Create a new `.md` file in the vault root with a `# Title` heading.
    func createNote(named rawTitle: String) throws -> VaultNote {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeBase = Self.sanitizeFilename(title.isEmpty ? "Untitled" : title)
        var candidate = rootURL.appendingPathComponent("\(safeBase).md")
        var suffix = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = rootURL.appendingPathComponent("\(safeBase) \(suffix).md")
            suffix += 1
        }
        let body = title.isEmpty ? "# Untitled\n\n" : "# \(title)\n\n"
        try body.write(to: candidate, atomically: true, encoding: .utf8)
        return upsert(url: candidate) ?? parseNote(at: candidate)!
    }

    // MARK: Parsing

    private func parseNote(at url: URL) -> VaultNote? {
        guard let data = try? Data(contentsOf: url),
              let content = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else {
            return nil
        }
        let std = url.standardizedFileURL
        let rootPath = rootURL.path.hasSuffix("/") ? rootURL.path : rootURL.path + "/"
        let rel = std.path.hasPrefix(rootPath) ? String(std.path.dropFirst(rootPath.count)) : std.lastPathComponent
        let stem = std.deletingPathExtension().lastPathComponent
        let modDate = (try? std.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast

        let (title, snippet) = Self.extractTitleAndSnippet(content, fallback: stem)
        let tags = Self.extractTags(content)
        let links = Self.extractWikilinks(content)
        let ns = content as NSString
        let tasks = Self.openTaskRegex.numberOfMatches(in: content, range: NSRange(location: 0, length: ns.length))
        let blob = [title, stem, rel, tags.joined(separator: " "), String(content.prefix(4000))]
            .joined(separator: "\n")
            .lowercased()

        return VaultNote(
            url: std,
            relativePath: rel,
            stem: stem,
            title: title,
            snippet: snippet,
            modifiedAt: modDate,
            tags: tags,
            outgoingLinks: links,
            openTaskCount: tasks,
            searchBlob: blob
        )
    }

    private func rankSearch(_ pool: [VaultNote], query: String) -> [VaultNote] {
        let terms = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !terms.isEmpty else { return pool }
        let scored: [(VaultNote, Int)] = pool.compactMap { note in
            for term in terms where !note.searchBlob.contains(term) { return nil }
            var score = 0
            let titleLower = note.title.lowercased()
            let stemLower = note.stem.lowercased()
            for term in terms {
                if titleLower == term || stemLower == term { score += 100 }
                else if titleLower.hasPrefix(term) || stemLower.hasPrefix(term) { score += 40 }
                else if titleLower.contains(term) { score += 20 }
                else if note.tags.contains(where: { $0.lowercased().contains(term) }) { score += 15 }
                else { score += 5 }
            }
            return (note, score)
        }
        return scored.sorted { a, b in
            if a.1 != b.1 { return a.1 > b.1 }
            return a.0.modifiedAt > b.0.modifiedAt
        }.map(\.0)
    }

    static func extractTags(_ content: String) -> Set<String> {
        var result: Set<String> = []
        // Strip fenced code blocks so `#define` or `#comment` in code aren't tags.
        let cleaned = stripFences(content)
        let ns = cleaned as NSString
        tagRegex.enumerateMatches(in: cleaned, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
            guard let match else { return }
            let r = match.range(at: 1)
            let tag = ns.substring(with: r).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if !tag.isEmpty { result.insert(tag) }
        }
        return result
    }

    static func extractWikilinks(_ content: String) -> [String] {
        let cleaned = stripFences(content)
        let ns = cleaned as NSString
        var links: [String] = []
        var seen: Set<String> = []
        wikilinkRegex.enumerateMatches(in: cleaned, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
            guard let match else { return }
            let target = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !target.isEmpty, seen.insert(target.lowercased()).inserted {
                links.append(target)
            }
        }
        return links
    }

    private static func stripFences(_ content: String) -> String {
        var out: [String] = []
        var inFence = false
        for line in content.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                inFence.toggle()
                continue
            }
            if !inFence { out.append(String(line)) }
        }
        return out.joined(separator: "\n")
    }

    private static func extractTitleAndSnippet(_ content: String, fallback: String) -> (String, String) {
        let lines = content.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var i = 0
        // Skip YAML front matter if present.
        if lines.first?.trimmingCharacters(in: .whitespaces) == "---" {
            i = 1
            while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces) != "---" { i += 1 }
            i += 1
        }
        var title = fallback
        var foundTitle = false
        var snippetLines: [String] = []
        while i < lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            i += 1
            if trimmed.isEmpty { continue }
            if !foundTitle, trimmed.hasPrefix("#") {
                let heading = trimmed.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                if !heading.isEmpty {
                    title = heading
                    foundTitle = true
                    continue
                }
            }
            let plain = trimmed
                .replacingOccurrences(of: "**", with: "")
                .replacingOccurrences(of: "__", with: "")
                .replacingOccurrences(of: "`", with: "")
            snippetLines.append(plain)
            if snippetLines.count >= 2 { break }
        }
        return (title, snippetLines.joined(separator: " ").prefix(140).description)
    }

    private static func sanitizeFilename(_ name: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = name.components(separatedBy: forbidden).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Untitled" : cleaned
    }
}
