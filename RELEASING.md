# Releasing and updating QuickMD

The repository is public, so `main` is what people see and clone. Day-to-day work and releases both happen on a Mac.

## Everyday changes

```sh
git checkout -b fix/short-name     # or work on main for small changes
# edit
swift test
./scripts/build-app.sh --install   # try it in the real app
```

Add a line under `## [Unreleased]` in `CHANGELOG.md` for anything users will notice, commit, and push. For a branch, open a pull request and merge it on GitHub.

Merged pull requests from other people: pull them before you start new work (`git pull`).

## Publishing a version

1. Pick the number: `X.Y.Z` with Semantic Versioning (fix: Z+1, feature: Y+1, breaking change: X+1).
2. In `CHANGELOG.md`, rename `## [Unreleased]` to `## [X.Y.Z] - YYYY-MM-DD` and add a fresh empty `## [Unreleased]` above it. Commit and push.
3. Run:

   ```sh
   ./scripts/release.sh X.Y.Z            # add --draft to check the release page before it goes public
   ```

   It runs the tests, writes the version into `Packaging/version`, builds `build/QuickMD.app`, zips it, tags `vX.Y.Z`, pushes, and creates the GitHub release with the changelog section as notes.

By default downloads are ad-hoc signed, not notarized, and the release notes say how to open them. For a notarized build, store credentials under a named profile once, then export that same name:

```sh
xcrun notarytool store-credentials quickmd-notary \
  --apple-id YOUR_APPLE_ID \
  --team-id YOUR_TEAM_ID
# notarytool prompts for the app-specific password (omit --password so it stays out of history)

export DEVELOPER_ID_APPLICATION="Developer ID Application: Your Name (TEAMID)"
export NOTARYTOOL_PROFILE="quickmd-notary"
./scripts/release.sh X.Y.Z
```

`release.sh` then codesigns with the runtime option, submits the zip, staples the app, and re-zips. Notarization must be set for that run before the tag is created; an already-published ad-hoc version needs a new version number (or delete the tag and GitHub release first).

After a release, update `Packaging/homebrew/Casks/quickmd.rb` with the version and SHA-256 from the script output. See [`Packaging/homebrew/README.md`](Packaging/homebrew/README.md) for a personal tap (works before notarization) and later `homebrew/cask` submission.

Credit external contributors by name in the GitHub release notes for that tag.

## Sparkle (later)

Auto-update needs an EdDSA key **on the build Mac**, not in git:

```sh
# once, keep the private key offline
./bin/generate_keys   # from Sparkle’s tools after you add the dependency
```

Plan when wiring it: SPM dependency on Sparkle, `SUFeedURL` / public key in `Info.plist`, and an `appcast.xml` attached to GitHub Releases. Skip until monthly releases are routine.

## Mac App Store

The App Store build is separate: `./scripts/build-app.sh --appstore` (see the README). It bumps `BUILD_NUMBER` in `Packaging/version` and commits it, so push after each upload.

## Repository settings

- Issues and private vulnerability reporting are on. Security and conduct reports arrive under Security › Advisories.
- Enable **Discussions** in Settings › General (ideas there; Issues for bugs). The integration token cannot flip that switch.
- The `docs/` folder is served by GitHub Pages at https://ihsansoycelik.github.io/quickmd/ (the app's Help menu links to its support and privacy pages).
- Labels used for triage: `bug`, `enhancement`, `good first issue`, `help wanted`, `translation`, `question`, `accessibility`, `documentation`.
- Outreach copy lives in [`docs/outreach.md`](docs/outreach.md); awesome-list blurb in [`docs/listings.md`](docs/listings.md).
