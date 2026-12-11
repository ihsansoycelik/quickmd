import Foundation

/// YAML-ish front matter at the top of a note (`---` … `---`).
///
/// The file on disk stays plain Markdown; this only parses key/value
/// rows for the properties strip in the editor.
enum FrontMatter {
    struct Field: Equatable {
        let key: String
        let value: String
    }

    /// Parsed `key: value` rows between the fences, skipping blanks and comments.
    static func fields(in text: String) -> [Field] {
        let parts = text.components(separatedBy: "\n")
        guard let end = MarkdownHTML.frontMatterEnd(parts), end > 1 else { return [] }
        var rows: [Field] = []
        for line in parts[1..<end] {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            guard let colon = trimmed.firstIndex(of: ":") else { continue }
            let key = String(trimmed[..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(trimmed[trimmed.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { continue }
            // Nested / list items under a parent stay out of the strip;
            // the HTML properties panel still shows them on export.
            if line.first == " " || line.first == "\t" { continue }
            rows.append(Field(key: key, value: unquote(value)))
        }
        return rows
    }

    private static func unquote(_ value: String) -> String {
        guard value.count >= 2, let first = value.first, first == "\"" || first == "'", value.last == first else {
            return value
        }
        return String(value.dropFirst().dropLast())
    }
}
