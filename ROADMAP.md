# Roadmap

What's planned, roughly in order. Each step can ship on its own. Open issues have the details; ideas outside this list are welcome as issues.

## Next

- Run a notarized GitHub Release with Developer ID credentials (`DEVELOPER_ID_APPLICATION` + `NOTARYTOOL_PROFILE`).
- Submit the draft Homebrew cask in `Packaging/homebrew/Casks/quickmd.rb` after that release.
- Sparkle auto-update once notarized builds ship (EdDSA key stays on the Mac, not in the repo).
- README screenshots / short GIF of an agent writing while QuickMD live-reloads.
- Draw tables as a grid polish if gaps remain beyond the current layout manager.

## Later

- Quick Look extension (leave to ilook if it already covers Markdown).
- "What's New" sheet on update (first-launch default-app offer already ships).
- App Intents (Shortcuts).
- Folder mode: file tree, folder search, `[[wiki links]]` and backlinks.
- More interface languages (DE, FR, ES, JA — one `good first issue` each).

## Shipped recently

- Agent-era: Changes Since Open, highlight toggle, front-matter properties strip, CLI `--wait`.
- Copy as Rich Text; remote images off by default; dirty-disk conflict sheet.
- Plain-text mode for large files with Style Large File; visible-first progressive restyle.
- Live agent writing with glow; task checkboxes; typewriter, Focus, Go to Heading.
- macOS CI for `swift test`; optional notarization env in `release.sh`; docs site refresh.

## Not planned

A separate preview pane, sidebars or themes. QuickMD keeps one view on purpose.
