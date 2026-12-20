#!/bin/bash
# Generate/reuse a temporary 10,000-file folder (empty .JPG placeholders, 20 dirs)
# and measure FolderScanner.scan via the app's YUZE_AUTOTEST_SCAN_BENCH hook.
# It does NOT decode 10k RAW/images (only scan/list performance). Temp folder is
# removed afterwards unless KEEP=1.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="${FRAMEPICK_SCAN_PERF_DIR:-/tmp/yuze_10k}"
APP="build/FramePick.app/Contents/MacOS/FramePick"
[ -x "$APP" ] || { echo "missing $APP; run ./scripts/build_app.sh"; exit 1; }
if [ ! -d "$ROOT" ] || [ "${REGENERATE:-0}" = "1" ]; then
  rm -rf "$ROOT"; mkdir -p "$ROOT"
  for i in $(seq -w 0 19); do mkdir -p "$ROOT/sub$i"; done
  for i in $(seq 0 9999); do : > "$ROOT/DSC$(printf '%05d' "$i").JPG"; done
fi
echo "folder=$ROOT files=$(find "$ROOT" -maxdepth 1 -type f | wc -l | tr -d ' ') dirs=$(find "$ROOT" -maxdepth 1 -mindepth 1 -type d | wc -l | tr -d ' ')"
YUZE_AUTOTEST_SCAN_BENCH=1 YUZE_FOLDER="$ROOT" "$APP" 2>&1 | grep "SELFTEST scanbench" || true
[ "${KEEP:-0}" = "1" ] || rm -rf "$ROOT"
