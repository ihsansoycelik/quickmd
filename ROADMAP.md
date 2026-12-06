# Roadmap

What's planned, roughly in order. Each step can ship on its own. Open issues have the details; ideas outside this list are welcome as issues.

## Next

- Run a notarized GitHub Release with Developer ID credentials (`DEVELOPER_ID_APPLICATION` + `NOTARYTOOL_PROFILE`).
- Submit the draft Homebrew cask in `Packaging/homebrew/Casks/quickmd.rb` after that release.
- Draw tables as a grid polish if gaps remain beyond the current layout manager.

## Later

- Quick Look extension.
- "What's New" sheet on update (first-launch default-app offer already ships).
- App Intents (Shortcuts).
- Front matter shown as a properties box.
- Folder mode: file tree, folder search, `[[wiki links]]` and backlinks.
- More interface languages.

## Shipped recently (MVP track)

- Copy as Rich Text; remote images off by default; dirty-disk conflict sheet.
- Plain-text mode for large files with Style Large File; visible-first progressive restyle.
- Typewriter, Focus, Go to Heading, empty starters, title word count.
- macOS CI for `swift test`; optional notarization env in `release.sh`.

## Not planned

A separate preview pane, sidebars or themes. QuickMD keeps one view on purpose.
