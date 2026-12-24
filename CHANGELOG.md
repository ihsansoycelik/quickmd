# Changelog

Notable changes to QuickMD. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and versions follow [Semantic Versioning](https://semver.org/). The version number lives in `Packaging/version`.

## [Unreleased]

### Added

- French interface (Apple's macOS terms: Fichier, Enregistrer, Coller et adapter le style, Réglages).
- Bear-inspired editorial look: 3 typography profiles (`Sans`, `Serif`, `Mono` — code blocks and tables stay monospaced), 5 curated palettes (`Paper`, `Alabaster`, `Sepia`, `Graphite`, `Obsidian Ink`), and shared `shared/tokens.json`.
- Inline `#tag` / `#nested/tag` pills and `[[wikilink]]` / `[[Note|Alias]]` live styling (⌘-click to follow or filter).
- Minimal Obsidian folder mode (`File › Open Folder…`, `⌥⌘O`, or `QuickMD /path/to/folder`): Bear-style 3-column vault window with smart filters (`All Notes`, `Tasks`, `Untagged`), `#tags` sidebar, live search, quiet `Backlinks` strip, `Toggle Sidebar` (`⌘\`), and `Quick Open…` (`⌘P`).

## [0.9.0] - 2026-12-14

### Added

- German interface (Apple's macOS terms: Ablage, Sichern, Einsetzen). `LocalizationTests` now fails when a shipped translation misses a string or changes a placeholder.
- Help › What’s New: quiet sheet once per marketing version after an update.
- Empty-note **Daily Log** starter; VoiceOver announcement when live agent writing finishes.
- Community path: expanded CONTRIBUTING (SPM / no Xcode project), Homebrew tap notes, outreach and listing drafts under `docs/`.
- Help documents System Settings › App Shortcuts for rebinding Mark Task Done.
- View › Changes Since Open (⌥⌘D): unified diff against the text from when the note was opened; Copy Diff on the sheet.
- Settings › Highlight external changes (on by default) for the live-writing glow.
- Front-matter properties strip above the note when a YAML block is present.
- CLI: `QuickMD file.md` opens a note; `QuickMD --wait file.md` exits when the window closes (`$EDITOR`).
- Measurement test for incremental restyle on mid-size notes; docs site positioning for the agent era.
- First public release of the source.
- One live-styled view: the caret line shows its Markdown, the rest reads styled.
- Tables with Tab navigation, task checkboxes, GitHub callouts, KaTeX math and Mermaid diagrams in export and print.
- Live agent writing: changes another app writes into an open note type themselves in; `==text==` highlights.
- Autosave, versions (Browse All Versions…), tabs, find and replace, HTML and PDF export, print.
- English and Turkish interface, VoiceOver support.
- Typewriter scrolling (⇧⌘D) and Focus mode (⇧⌘F), matching MarkEdit / MarkText writing aids.
- Go to Heading… (⇧⌘O) for outline jumps without a sidebar.
- Empty-note starter chips (Note, To-Do, Meeting, Journal) and a first-launch default-app offer.
- Live word count under the window title; Settings groups Look / Writing / Files with short help.
- Edit › Copy as Rich Text for pasting into Mail, Pages and Notes.
- When a dirty note changes on disk, QuickMD asks before reloading.
- View › Style Large File and a plain-text subtitle for notes past the styling limit.
- Optional Developer ID notarization in `scripts/release.sh` via env vars.
- Draft Homebrew cask under `Packaging/homebrew/Casks/quickmd.rb` for after the first notarized release.

### Changed

- Slightly wider measure (66 characters), taller leading and heading scale, warmer paper palette.
- Progressive restyle covers the visible range in the first chunk.
- Print and PDF export show an error when WebKit fails or times out.
- Support page documents Settings › Files for the default-app control.
- Default bundle ID is `com.ihsansoycelik.quickmd` (was `com.ursula.quickmd`); settings and folder bookmarks migrate once on upgrade.
- Privacy page documents the remote-images export setting.
- Edit › Copy as Rich Text uses ⌘⌥R (avoids clashing with Format › Code Block).

### Fixed

- Builds with the stock Command Line Tools toolchain (Swift 6.1): no `NSButton.representedObject`, no `NSEdgeInsets` equality, no main-actor call in a deinit.
- Wiki links whose target looks like a URL scheme (`[[javascript:…]]`) render as a relative note link instead of a scheme-prefixed href.
- UTF-16 big-endian files are saved in their own byte order instead of the Mac's.
- Heading links (`#slug`) work in a note that starts with `---` and `key:` but never closes the front matter.
- Return at the start of a list line (or inside its number) no longer doubles the marker.
- Return on an empty nested item leaves the caret after the outdented marker.
- Tab on a line that starts with `|` but isn't in a table inserts a tab instead of reformatting the line.
- A wrapped line that starts with a number, like `2019. It rained.`, stays in its paragraph instead of starting a list.
- Live-writing playback stops when its window closes.

### Security

- HTML comments in notes are dropped, so a comment browsers close early (`<!-->`, `--!>`) can't carry unsanitised tags.
- Image alt and title text can't break out of their attributes; `<plaintext>` is dropped.
- Zero-padded character references and `[[wiki links]]` can't smuggle a `javascript:` URL.
- Raw HTML in notes is sanitised; the export's Content-Security-Policy no longer allows every scheme for images and media.
- Remote `https:` images in export and print are blocked by default; Settings › Allow remote images in export turns them back on.
