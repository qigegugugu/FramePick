#!/bin/bash
# Create a drag-to-Applications DMG for GitHub Releases.
# Usage:
#   FRAMEPICK_CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
#   FRAMEPICK_NOTARY_PROFILE="framepick-notary" ./scripts/package_release.sh
# Without FRAMEPICK_NOTARY_PROFILE the DMG is only signed (or ad-hoc development build)
# and will trigger Gatekeeper on other Macs; that is expected for local test builds.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
ARCH="$(uname -m)"
DIST_DIR="${FRAMEPICK_DIST_DIR:-dist}"
DMG="$DIST_DIR/FramePick-${VERSION}-${ARCH}.dmg"
./scripts/build_app.sh
APP="build/FramePick.app"
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/framepick-dmg.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/FramePick.app"
ln -s /Applications "$STAGE/Applications"
mkdir -p "$DIST_DIR"
hdiutil create -volname "FramePick ${VERSION}" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
if [ -n "${FRAMEPICK_NOTARY_PROFILE:-}" ]; then
    if [ "${FRAMEPICK_CODESIGN_IDENTITY:--}" = "-" ]; then
        echo "error: FRAMEPICK_NOTARY_PROFILE requires FRAMEPICK_CODESIGN_IDENTITY (Developer ID Application)"; exit 1
    fi
    xcrun notarytool submit "$DMG" --keychain-profile "$FRAMEPICK_NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
fi
shasum -a 256 "$DMG" > "$DMG.sha256"
echo "DMG: $DMG"
echo "SHA256: $(cat "$DMG.sha256")"
