#!/usr/bin/env bash
# Generates the Homebrew cask for LibreRambox and pushes it to LibreRambox/homebrew-tap.
#
# Usage: ./publish-homebrew.sh [version]     (default: version from package.json)
# Env:   DRY_RUN=1   generate the cask and commit locally, but do not push
#
# Requires the GitHub release v<version> to already contain
# LibreRambox-<version>-mac-arm64.dmg (created by the publish workflow).
set -euo pipefail

REPO="LibreRambox/LibreRambox"
TAP="LibreRambox/homebrew-tap"
CASK="librerambox"

cd "$(dirname "$0")"
VERSION="${1:-$(node -p "require('./package.json').version")}"
VERSION="${VERSION#v}"
DMG="LibreRambox-${VERSION}-mac-arm64.dmg"
URL="https://github.com/${REPO}/releases/download/v${VERSION}/${DMG}"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "==> Downloading ${DMG}"
curl -fsSL -o "$WORK/$DMG" "$URL"
SHA="$(shasum -a 256 "$WORK/$DMG" | awk '{print $1}')"
echo "    sha256: $SHA"

echo "==> Cloning ${TAP}"
git clone --depth 1 "https://github.com/${TAP}.git" "$WORK/tap"
mkdir -p "$WORK/tap/Casks"
CASK_FILE="$WORK/tap/Casks/${CASK}.rb"

cat > "$CASK_FILE" <<EOF
cask "${CASK}" do
  version "${VERSION}"
  sha256 "${SHA}"

  url "https://github.com/${REPO}/releases/download/v#{version}/LibreRambox-#{version}-mac-arm64.dmg"
  name "LibreRambox"
  desc "Free and open source messaging and emailing app combining common web applications"
  homepage "https://github.com/${REPO}"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on arch: :arm64
  depends_on macos: ">= :monterey"

  app "LibreRambox.app"

  # The app is not notarized: strip the quarantine flag and ad-hoc sign it so
  # Gatekeeper does not block the first launch.
  postflight_steps do
    run "/usr/bin/xattr",
        args: ["-dr", "com.apple.quarantine", "{{appdir}}/LibreRambox.app"],
        must_succeed: false
    run "/usr/bin/codesign",
        args: ["--force", "--deep", "--sign", "-", "{{appdir}}/LibreRambox.app"],
        must_succeed: false
  end

  zap trash: [
    "~/Library/Application Support/LibreRambox",
    "~/Library/Caches/LibreRambox",
    "~/Library/Preferences/io.github.librerambox.plist",
    "~/Library/Saved Application State/io.github.librerambox.savedState",
  ]
end
EOF

cd "$WORK/tap"
git add "Casks/${CASK}.rb"
if git diff --cached --quiet; then
  echo "==> Cask already up to date, nothing to do."
  exit 0
fi
git commit -m "${CASK} ${VERSION}"

if [[ "${DRY_RUN:-0}" == "1" ]]; then
  echo "==> DRY_RUN: not pushing. Generated cask:"
  cat "Casks/${CASK}.rb"
  exit 0
fi

git push origin HEAD
echo "==> Published. Install with: brew install --cask ${TAP%%/*}/tap/${CASK}"
