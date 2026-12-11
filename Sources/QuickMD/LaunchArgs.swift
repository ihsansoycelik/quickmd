import Foundation

/// Command-line flags the app understands when launched outside the
/// App Store sandbox (`QuickMD file.md`, `QuickMD --wait file.md`).
enum LaunchArgs {
    /// Exit when every document opened for `--wait` has closed.
    static var waitForClose = false
    /// Paths requested on the command line (after flags).
    static var files: [URL] = []
    /// True when argv asked for files or `--wait` (so we skip the blank untitled).
    static var opensFromCLI: Bool { waitForClose || !files.isEmpty }

    /// Reads `CommandLine.arguments` once at launch. Known flags are
    /// stripped; remaining non-flag tokens that look like paths become `files`.
    static func parse(_ arguments: [String] = CommandLine.arguments) {
        waitForClose = false
        files = []
        var i = 1  // skip argv[0]
        while i < arguments.count {
            let arg = arguments[i]
            if arg == "--wait" {
                waitForClose = true
                i += 1
                continue
            }
            // Developer / install helpers handled elsewhere.
            if arg == "--render" || arg == "--make-default" || arg == "--page" || arg == "--dark" {
                i += 1
                if arg == "--render", i < arguments.count, !arguments[i].hasPrefix("-") { i += 1 }
                continue
            }
            // Cocoa / system noise: -NSDocumentRevisionsDebugMode, -AppleLanguages, …
            if arg.hasPrefix("-") {
                i += 1
                // Pair with a following value when it doesn't look like a flag.
                if i < arguments.count, !arguments[i].hasPrefix("-"),
                   arg == "-AppleLanguages" || arg.hasPrefix("-NS") || arg.hasPrefix("-psn") {
                    i += 1
                }
                continue
            }
            files.append(URL(fileURLWithPath: (arg as NSString).expandingTildeInPath).standardizedFileURL)
            i += 1
        }
    }
}
