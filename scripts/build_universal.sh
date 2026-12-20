#!/bin/bash
# Template only — UNIVERSAL BINARY NOT VERIFIED on this machine.
# SwiftPM can cross-compile arch slices, but FramePick links Homebrew libraw/lib paths
# hard-coded in Package.swift (/opt/homebrew = arm64). A real universal build needs
# an x86_64 + arm64 LibRaw (or replacing the dynamic link with a vendored XCFramework).
set -euo pipefail
cd "$(dirname "$0")/.."
echo "This script is a documented template; see docs/分发工程化.md before running."
echo "arm64:   swift build -c release --arch arm64"
echo "x86_64:  swift build -c release --arch x86_64   # requires x86_64 LibRaw + Rosetta SDK support"
echo "lipo:    lipo -create .build/arm64-apple-macosx/release/FramePick .build/x86_64-apple-macosx/release/FramePick -output build/FramePick-universal"
echo "Refusing to overwrite build/FramePick.app from this template."
exit 1
