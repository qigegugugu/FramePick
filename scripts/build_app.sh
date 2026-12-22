#!/bin/bash
# Build the release binary and wrap it in a minimal .app bundle.
# Requires: Xcode command line tools + Homebrew libraw (0.22.x).
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${FRAMEPICK_BUILD_CONFIG:-release}"
EXTRA_FLAGS=""
APP="build/FramePick.app"
if [ "${FRAMEPICK_INTERNAL_TESTING:-0}" = "1" ]; then
    EXTRA_FLAGS="-Xswiftc -DFRAMEPICK_INTERNAL_TESTING"
    APP="build/FramePick-InternalTest.app"
fi
swift build -c "$CONFIG" $EXTRA_FLAGS
BIN_DIR="$(swift build -c "$CONFIG" $EXTRA_FLAGS --show-bin-path)"

LIBRAW_PREFIX="${LIBRAW_PREFIX:-/opt/homebrew/opt/libraw}"
LIBOMP_PREFIX="${LIBOMP_PREFIX:-/opt/homebrew/opt/libomp}"
JPEGTURBO_PREFIX="${JPEGTURBO_PREFIX:-/opt/homebrew/opt/jpeg-turbo}"
LCMS2_PREFIX="${LCMS2_PREFIX:-/opt/homebrew/opt/little-cms2}"
CODESIGN_IDENTITY="${FRAMEPICK_CODESIGN_IDENTITY:--}"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks" "$APP/Contents/Resources/LICENSES"
cp "$BIN_DIR/FramePick" "$APP/Contents/MacOS/FramePick"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [ "${FRAMEPICK_INTERNAL_TESTING:-0}" = "1" ]; then
    # Internal-only test build: distinct bundle id/name + watermark so it can never
    # be mistaken for or packaged as the Release app.
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier local.yuze.culler.internaltest" "$APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName FramePick InternalTest" "$APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleName FramePick InternalTest" "$APP/Contents/Info.plist"
    printf 'INTERNAL TEST BUILD — includes YUZE_* test hooks. DO NOT DISTRIBUTE.\n' > "$APP/Contents/Resources/INTERNAL_TEST_BUILD.txt"
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp LICENSE THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/"
cp -R LICENSES/. "$APP/Contents/Resources/LICENSES/"

# Bundle non-system dylibs so the .app is self-contained when dragged to /Applications
# on a Mac without Homebrew. LibRaw 0.22 depends on libomp, libjpeg-turbo and lcms2.
bundle_dylib() {
    local src="$1" base
    base="$(basename "$src")"
    if [ ! -f "$src" ]; then echo "missing native library: $src (brew install libraw)"; exit 1; fi
    cp -L "$src" "$APP/Contents/Frameworks/$base"
    chmod u+w "$APP/Contents/Frameworks/$base"
}
bundle_dylib "$LIBRAW_PREFIX/lib/libraw.25.dylib"
bundle_dylib "$LIBOMP_PREFIX/lib/libomp.dylib"
bundle_dylib "$JPEGTURBO_PREFIX/lib/libjpeg.8.dylib"
bundle_dylib "$LCMS2_PREFIX/lib/liblcms2.2.dylib"
FRAMEWORKS="$APP/Contents/Frameworks"

# Rewrite install names and cross-library references to @rpath (no /opt/homebrew dependency).
for lib in "$FRAMEWORKS"/*.dylib; do
    base="$(basename "$lib")"
    install_name_tool -id "@rpath/$base" "$lib"
done
for lib in "$FRAMEWORKS"/*.dylib "$APP/Contents/MacOS/FramePick"; do
    for old in \
        "$LIBRAW_PREFIX/lib/libraw.25.dylib:$FRAMEWORKS/libraw.25.dylib" \
        "$LIBOMP_PREFIX/lib/libomp.dylib:$FRAMEWORKS/libomp.dylib" \
        "$JPEGTURBO_PREFIX/lib/libjpeg.8.dylib:$FRAMEWORKS/libjpeg.8.dylib" \
        "$LCMS2_PREFIX/lib/liblcms2.2.dylib:$FRAMEWORKS/liblcms2.2.dylib"; do
        from="${old%%:*}"; to="${old##*:}"; new="@rpath/$(basename "$to")"
        install_name_tool -change "$from" "$new" "$lib" 2>/dev/null || true
    done
done
# Also rewrite any remaining absolute Homebrew references (versioned symlink paths).
for lib in "$FRAMEWORKS"/*.dylib "$APP/Contents/MacOS/FramePick"; do
    refs="$(otool -L "$lib" | tail -n +2 | awk '{print $1}' | grep '^/opt/homebrew/' || true)"
    while IFS= read -r ref; do
        [ -z "$ref" ] && continue
        install_name_tool -change "$ref" "@rpath/$(basename "$ref")" "$lib" 2>/dev/null || true
    done <<< "$refs"
done
# Remove Homebrew rpaths inherited from SwiftPM linker flags; only the bundle's own
# Frameworks directory / loader directory may be used at runtime.
install_name_tool -delete_rpath "/opt/homebrew/lib" "$APP/Contents/MacOS/FramePick" 2>/dev/null || true
for lib in "$FRAMEWORKS"/*.dylib; do
    rpaths="$(otool -l "$lib" | awk '/LC_RPATH/{f=1} f && /path /{print $2; f=0}' | grep '^/opt/homebrew' || true)"
    while IFS= read -r rp; do
        [ -z "$rp" ] && continue
        install_name_tool -delete_rpath "$rp" "$lib" 2>/dev/null || true
    done <<< "$rpaths"
done
install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/FramePick" 2>/dev/null || true
for lib in "$FRAMEWORKS"/*.dylib; do
    install_name_tool -add_rpath "@loader_path" "$lib" 2>/dev/null || true
done

if otool -L "$APP/Contents/MacOS/FramePick" | grep -q '/opt/homebrew/'; then
    echo "error: app still references Homebrew libraries"; otool -L "$APP/Contents/MacOS/FramePick"; exit 1
fi
# Bundle the Perl ExifTool distribution (≈20 MB) so AF metadata still works
# without Homebrew exiftool. FocusService invokes it via /usr/bin/perl first,
# then falls back to system exiftool binaries.
if [ -d Resources/ExifTool ]; then
    rm -rf "$APP/Contents/Resources/ExifTool"
    cp -R Resources/ExifTool "$APP/Contents/Resources/ExifTool"
    # Gate 5C: these optional ExifTool XS codecs (LZMA/Brotli) were built against
    # /opt/homebrew dylibs; removing them keeps the Release app self-contained.
    rm -rf "$APP/Contents/Resources/ExifTool/lib/darwin-thread-multi-2level/auto/Compress/Raw/Lzma/Lzma.bundle"
    rm -rf "$APP/Contents/Resources/ExifTool/lib/darwin-thread-multi-2level/auto/IO/Compress/Brotli/Brotli.bundle"
fi

# Sign bundled dylibs first, then the app. Default is ad-hoc (local testing).
# For GitHub Releases set FRAMEPICK_CODESIGN_IDENTITY="Developer ID Application: ...".
if [ "$CODESIGN_IDENTITY" = "-" ]; then
    for lib in "$FRAMEWORKS"/*.dylib; do codesign --force --sign - "$lib" >/dev/null 2>&1 || true; done
    codesign --force --sign - "$APP" >/dev/null 2>&1 || true
    echo "Signed: ad-hoc (development build; Gatekeeper will require manual approval on other Macs)"
else
    for lib in "$FRAMEWORKS"/*.dylib; do
        codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$lib"
    done
    codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$APP"
    echo "Signed: $CODESIGN_IDENTITY (Developer ID)"
fi
echo "Built: $(pwd)/$APP"
