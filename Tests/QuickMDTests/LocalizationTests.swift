import Foundation
import Testing

/// Every user-visible string passed to `L("…")` must exist in each shipped translation, with the same
/// format placeholders. Reads the source tree and the .strings files directly, so a missing translation
/// fails here instead of showing English in a translated menu.
struct LocalizationTests {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// Keys of a .strings file, with their values.
    static func strings(_ url: URL) -> [String: String] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
        var out: [String: String] = [:]
        let pattern = /"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;/
        for m in text.matches(of: pattern) { out[String(m.1)] = String(m.2) }
        return out
    }

    static var translations: [(code: String, table: [String: String])] {
        let dir = root.appendingPathComponent("Resources/Localization")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return names.filter { $0.hasSuffix(".lproj") && $0 != "en.lproj" }.sorted().map {
            (String($0.dropLast(6)), strings(dir.appendingPathComponent($0 + "/Localizable.strings")))
        }
    }

    /// English literals used with `L("…")` in Sources.
    static var usedKeys: Set<String> {
        let dir = root.appendingPathComponent("Sources/QuickMD")
        var keys = Set<String>()
        let pattern = /\bL\("((?:[^"\\]|\\.)*)"\)/
        for url in (FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil)?.allObjects as? [URL]) ?? []
        where url.pathExtension == "swift" {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            for m in text.matches(of: pattern) { keys.insert(String(m.1)) }
        }
        return keys
    }

    static func placeholders(_ s: String) -> [String] {
        s.matches(of: /%(?:\d+\$)?[@dfsu]|%lld|%ld/).map { String($0.0) }.sorted()
    }

    @Test func sourceHasStrings() {
        #expect(Self.usedKeys.count > 100, "found \(Self.usedKeys.count) L(…) literals")
        #expect(!Self.translations.isEmpty)
    }

    @Test func everyUsedStringIsTranslated() {
        for (code, table) in Self.translations {
            let missing = Self.usedKeys.filter { table[$0] == nil }.sorted()
            #expect(missing.isEmpty, "\(code) lacks \(missing.count) strings, e.g. \(missing.prefix(5))")
        }
    }

    @Test func placeholdersSurviveTranslation() {
        for (code, table) in Self.translations {
            for (key, value) in table where Self.placeholders(key) != Self.placeholders(value) {
                Issue.record("\(code): placeholders differ for \"\(key)\" → \"\(value)\"")
            }
        }
    }
}
