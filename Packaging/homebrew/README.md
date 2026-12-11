# Homebrew packaging for QuickMD

Draft cask: [`Casks/quickmd.rb`](Casks/quickmd.rb).

## Personal tap (before homebrew/cask)

Homebrew’s main cask repo expects a notarized app and ~75 stars / 30 days of age. Until then, ship from a personal tap:

1. Create a public repo `ihsansoycelik/homebrew-tap` (owner step).
2. Copy `Casks/quickmd.rb` there under `Casks/`.
3. After each GitHub Release, set `version` and `sha256` from `scripts/release.sh` output.
4. Users install with:

   ```sh
   brew tap ihsansoycelik/tap
   brew install --cask quickmd
   ```

## Local smoke-test (no tap)

From this repo, after `./scripts/release.sh` (or a zip from Releases):

```sh
# edit Casks/quickmd.rb version + sha256 first
brew install --cask --no-quarantine ./Packaging/homebrew/Casks/quickmd.rb
```

`--no-quarantine` is only for ad-hoc signed builds while notarization is skipped.

## Upstream homebrew/cask

When the project meets [cask acceptance](https://docs.brew.sh/Acceptable-Casks) (notarized zip, stars/age), open a PR with this file under `Casks/quickmd.rb` or run `brew bump-cask-pr quickmd --version X.Y.Z`.
