# Draft Homebrew cask for QuickMD (issue #5).
# Submit after the first notarized GitHub Release exists:
#   brew bump-cask-pr quickmd --version X.Y.Z
# or open a PR against homebrew-cask with this file under Casks/.
#
# Replace VERSION and the sha256 with the values printed by scripts/release.sh.
cask "quickmd" do
  version "0.9.0"
  sha256 "e77913e475d7a4d72551dc09480a0f37351ff70cdf0220be246335ddd552022b"

  url "https://github.com/ihsansoycelik/quickmd/releases/download/v#{version}/QuickMD-#{version}.zip"
  name "QuickMD"
  desc "Native Markdown editor for macOS"
  homepage "https://ihsansoycelik.github.io/quickmd/"

  depends_on macos: ">= :ventura"

  app "QuickMD.app"

  zap trash: [
    "~/Library/Preferences/com.ihsansoycelik.quickmd.plist",
    "~/Library/Saved Application State/com.ihsansoycelik.quickmd.savedState",
  ]
end
