# Contributing to QuickMD

Thanks for helping. Bug reports, fixes, translations, docs and small features are all welcome.

## Before you start

- For a bug, open an issue with the bug report form. A small `.md` file that shows the problem helps most.
- For a feature, open an issue first so we can agree it fits. QuickMD keeps one quiet view on purpose (no sidebar, toolbar or preview pane), so some ideas will be a no; asking first saves you work.
- Issues labelled `good first issue` are small and well scoped. Comment on one to take it. Ideas and design talk belong in [Discussions](https://github.com/ihsansoycelik/quickmd/discussions) once that is enabled; keep Issues for bugs and concrete tasks.

## Set up (no Xcode project)

You need macOS 13+ and the Swift toolchain. **Xcode.app is optional** — the Command Line Tools are enough:

```sh
xcode-select --install          # once
git clone https://github.com/<you>/quickmd.git
cd quickmd
swift --version                 # Swift 6 / Xcode 16 toolchain
swift test                      # all unit tests
swift build -c release          # CLI binary under .build/
./scripts/build-app.sh          # build/QuickMD.app (universal, ad-hoc signed)
./scripts/build-app.sh --install  # also copy to /Applications and claim .md
```

There is no `.xcodeproj`. `Package.swift` is the source of truth. Open the folder in Xcode or another editor if you like; building stays SPM.

Useful developer commands:

```sh
# HTML renderer dump (handy for renderer bugs)
.build/release/QuickMD --render path/to/file.md
.build/release/QuickMD --render path/to/file.md --page --dark
```

## Making a change

1. Branch from `main`.
2. Keep the change focused: one fix or feature per pull request.
3. Add or update a test in `Tests/QuickMDTests/` when you fix a bug or change editor behaviour.
4. Put every new user-facing string through `L("…")`. The English text is the key; add a line for it to every `Resources/Localization/*.lproj/Localizable.strings` (`swift test` fails if one is missing or if a `%@`/`%d` placeholder differs). If you don't speak the language, use the English text as the value and say so in the pull request.
5. Run `swift test` and try the change in the built app.
6. Add a line under "Unreleased" in `CHANGELOG.md` if users will notice the change.
7. Open the pull request and fill in the template. Screenshots or a short screen recording help for anything visual.

The rules the code follows are in [AGENTS.md](AGENTS.md). The most important one: the file on disk stays exactly what the user wrote, plain Markdown.

## Translations

The interface strings are in `Resources/Localization/<language>.lproj/`. English is the source language, so every key is its English text. To add a language:

1. Copy `de.lproj` to a new folder named with the language code (`fr.lproj`, `es.lproj`, `ja.lproj`, …).
2. Replace the right-hand side of each line; keep the English keys. `LocalizationTests` checks that no string is missing.
3. Add the language code to `CFBundleLocalizations` in `Packaging/Info.plist`.
4. Build, then `open build/QuickMD.app --args -AppleLanguages "(fr)"` (or `es`, `ja`, …).

Open one pull request per language. See issues labelled `translation`.

## Using AI tools

Pull requests written with AI help are fine. You are responsible for the change: read it, test it, and make sure you can explain it.

## Code of Conduct

Everyone taking part follows the [Code of Conduct](CODE_OF_CONDUCT.md).

## License

By contributing you agree that your work is released under the [MIT License](LICENSE).
