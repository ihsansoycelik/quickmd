import Foundation

/// Line-oriented unified diffs for "changes since open".
///
/// Pure helpers for typical plan notes. Past a few thousand lines it
/// falls back to a prefix/suffix summary so the sheet stays usable.
enum TextDiff {
    /// Empty when `old` and `new` are identical.
    static func unified(from old: String, to new: String, context: Int = 3) -> String {
        let a = lines(old)
        let b = lines(new)
        if a == b { return "" }
        if a.count > 2_000 || b.count > 2_000 {
            return coarse(from: a, to: b)
        }
        return formatUnified(edits: editScript(a, b), context: max(0, context))
    }

    static func differs(_ old: String, _ new: String) -> Bool {
        lines(old) != lines(new)
    }

    // MARK: - Internals

    private static func lines(_ text: String) -> [String] {
        if text.isEmpty { return [] }
        return text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    private enum Edit {
        case keep(String)
        case delete(String)
        case insert(String)
    }

    private static func coarse(from a: [String], to b: [String]) -> String {
        let shorter = min(a.count, b.count)
        var prefix = 0
        while prefix < shorter, a[prefix] == b[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < shorter - prefix, a[a.count - 1 - suffix] == b[b.count - 1 - suffix] { suffix += 1 }
        let deleted = a.count - prefix - suffix
        let inserted = b.count - prefix - suffix
        var out = ["--- opened", "+++ current", "@@ large file @@"]
        if deleted > 0 {
            out.append("-\(deleted) line(s) removed after line \(prefix + 1)")
        }
        if inserted > 0 {
            let end = prefix + min(12, inserted)
            for line in b[prefix..<end] { out.append("+\(line)") }
            if inserted > 12 { out.append("+… \(inserted - 12) more line(s)") }
        }
        return out.joined(separator: "\n") + "\n"
    }

    /// LCS-based edit script (keep / delete / insert), left-to-right.
    private static func editScript(_ a: [String], _ b: [String]) -> [Edit] {
        let n = a.count, m = b.count
        if n == 0 { return b.map { .insert($0) } }
        if m == 0 { return a.map { .delete($0) } }

        var dp = [[UInt16]](repeating: [UInt16](repeating: 0, count: m + 1), count: n + 1)
        for i in 1...n {
            for j in 1...m {
                if a[i - 1] == b[j - 1] {
                    dp[i][j] = dp[i - 1][j - 1] + 1
                } else {
                    dp[i][j] = max(dp[i - 1][j], dp[i][j - 1])
                }
            }
        }

        var rev: [Edit] = []
        var i = n, j = m
        while i > 0 || j > 0 {
            if i > 0, j > 0, a[i - 1] == b[j - 1] {
                rev.append(.keep(a[i - 1]))
                i -= 1; j -= 1
            } else if j > 0, (i == 0 || dp[i][j - 1] >= dp[i - 1][j]) {
                rev.append(.insert(b[j - 1]))
                j -= 1
            } else {
                rev.append(.delete(a[i - 1]))
                i -= 1
            }
        }
        return rev.reversed()
    }

    private static func formatUnified(edits: [Edit], context: Int) -> String {
        // Annotate each edit with 1-based line numbers in a and b.
        struct Row {
            enum Kind { case keep, delete, insert }
            let kind: Kind
            let text: String
            let aLine: Int
            let bLine: Int
        }
        var rows: [Row] = []
        var ai = 1, bi = 1
        for edit in edits {
            switch edit {
            case .keep(let t):
                rows.append(.init(kind: .keep, text: t, aLine: ai, bLine: bi))
                ai += 1; bi += 1
            case .delete(let t):
                rows.append(.init(kind: .delete, text: t, aLine: ai, bLine: bi))
                ai += 1
            case .insert(let t):
                rows.append(.init(kind: .insert, text: t, aLine: ai, bLine: bi))
                bi += 1
            }
        }

        var include = [Bool](repeating: false, count: rows.count)
        for (idx, row) in rows.enumerated() where row.kind != .keep {
            for j in max(0, idx - context)...min(rows.count - 1, idx + context) {
                include[j] = true
            }
        }
        guard include.contains(true) else { return "" }

        var out = ["--- opened", "+++ current"]
        var i = 0
        while i < rows.count {
            guard include[i] else { i += 1; continue }
            var j = i
            while j + 1 < rows.count, include[j + 1] { j += 1 }

            var aStart = 0, aCount = 0, bStart = 0, bCount = 0
            var sawA = false, sawB = false
            for k in i...j {
                switch rows[k].kind {
                case .keep:
                    if !sawA { aStart = rows[k].aLine; sawA = true }
                    if !sawB { bStart = rows[k].bLine; sawB = true }
                    aCount += 1; bCount += 1
                case .delete:
                    if !sawA { aStart = rows[k].aLine; sawA = true }
                    aCount += 1
                case .insert:
                    if !sawB { bStart = rows[k].bLine; sawB = true }
                    bCount += 1
                }
            }
            if aStart == 0 { aStart = rows[i].aLine }
            if bStart == 0 { bStart = rows[i].bLine }
            let aPart = aCount == 1 ? "\(aStart)" : "\(aStart),\(aCount)"
            let bPart = bCount == 1 ? "\(bStart)" : "\(bStart),\(bCount)"
            out.append("@@ -\(aPart) +\(bPart) @@")
            for k in i...j {
                switch rows[k].kind {
                case .keep: out.append(" \(rows[k].text)")
                case .delete: out.append("-\(rows[k].text)")
                case .insert: out.append("+\(rows[k].text)")
                }
            }
            i = j + 1
        }
        return out.joined(separator: "\n") + "\n"
    }
}
