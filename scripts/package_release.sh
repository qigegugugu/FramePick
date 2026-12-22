#!/bin/bash
# Create a drag-to-Applications DMG for GitHub Releases.
# Usage:
#   FRAMEPICK_CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
#   FRAMEPICK_NOTARY_PROFILE="framepick-notary" ./scripts/package_release.sh
# Without FRAMEPICK_NOTARY_PROFILE the DMG is only signed (or ad-hoc development build)
# and will trigger Gatekeeper on other Macs; that is expected for local test builds.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ "${FRAMEPICK_INTERNAL_TESTING:-0}" = "1" ]; then
    echo "error: refusing to package an InternalTest build (FRAMEPICK_INTERNAL_TESTING=1)"; exit 1
fi
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
ARCH="$(uname -m)"
DIST_DIR="${FRAMEPICK_DIST_DIR:-dist}"
DMG="$DIST_DIR/FramePick-${VERSION}-${ARCH}.dmg"
./scripts/build_app.sh
APP="build/FramePick.app"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")"
if [ "$BUNDLE_ID" != "local.yuze.culler" ] || [ -f "$APP/Contents/Resources/INTERNAL_TEST_BUILD.txt" ]; then
    echo "error: refusing to package a non-release/internal app (bundle id: $BUNDLE_ID)"; exit 1
fi
# Gate 5C: a Release DMG may only contain arm64 Mach-O and self-contained @rpath deps.
while IFS= read -r f; do
    if file -b "$f" 2>/dev/null | grep -q 'Mach-O'; then
        archs="$(lipo -archs "$f" 2>/dev/null || true)"
        if ! echo "$archs" | grep -qw arm64 || echo "$archs" | grep -Eq 'x86_64|i386'; then
            echo "error: Mach-O is not arm64-only: $f ($archs)"; exit 1
        fi
        if otool -L "$f" 2>/dev/null | grep -Eq '/opt/homebrew|/usr/local'; then
            echo "error: hard-coded Homebrew/local dependency in $f"; otool -L "$f" | grep -E '/opt/homebrew|/usr/local' | head -3; exit 1
        fi
    fi
done < <(find "$APP" -type f -print)
# Release must contain no YUZE test hooks (Gate5A scanner, read-only).
if ! ./scripts/check_release_no_test_hooks.sh "$APP/Contents/MacOS/FramePick" >/tmp/framepick-package-hookscan.log 2>&1; then
    echo "error: release hook scan failed"; tail -10 /tmp/framepick-package-hookscan.log; exit 1
fi
SIGN_ID="${FRAMEPICK_CODESIGN_IDENTITY:--}"
if [ "$SIGN_ID" = "-" ]; then
    echo "SIGNING: ad-hoc (not Developer ID) — not notarized; users may need right-click Open"
else
    echo "SIGNING: $SIGN_ID"
fi
if [ -z "${FRAMEPICK_NOTARY_PROFILE:-}" ] || [ "$SIGN_ID" = "-" ]; then
    echo "NOTARIZATION: NOT notarized (no Developer ID identity + notarytool profile) — DMG is ad-hoc signed"
fi
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/framepick-dmg.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/FramePick.app"
ln -s /Applications "$STAGE/Applications"
mkdir -p "$DIST_DIR"
hdiutil create -volname "FramePick ${VERSION}" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
# Verify the DMG actually has the drag-to-Applications link and the app bundle.
MOUNT="$(mktemp -d "${TMPDIR:-/tmp}/framepick-dmg-mount.XXXXXX")"
trap 'hdiutil detach "$MOUNT" >/dev/null 2>&1 || true; rm -rf "$MOUNT" "$STAGE"' EXIT
hdiutil attach "$DMG" -nobrowse -readonly -mountpoint "$MOUNT" >/dev/null
[ -L "$MOUNT/Applications" ] || { echo "error: DMG has no Applications symlink"; exit 1; }
[ -d "$MOUNT/FramePick.app" ] || { echo "error: DMG has no FramePick.app"; exit 1; }
[ ! -f "$MOUNT/FramePick.app/Contents/Resources/INTERNAL_TEST_BUILD.txt" ] || { echo "error: DMG contains InternalTest build"; exit 1; }
hdiutil detach "$MOUNT" >/dev/null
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
