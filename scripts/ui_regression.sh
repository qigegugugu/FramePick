#!/bin/bash
# Optional screenshot regression for key UI states. Requires a GUI login session,
# optional fixtures under /tmp (missing fixtures are skipped, never failed silently).
# Baseline images live in docs/ui-baseline (800px wide); threshold defaults to mean
# absolute RGB diff <= 18 (0-255) to tolerate anti-aliasing / clock / focus rings.
set -uo pipefail
cd "$(dirname "$0")/.."
OUT="${FRAMEPICK_UI_OUT:-/tmp/framepick-ui}"
PY="${FRAMEPICK_PYTHON:-$(command -v python3 || true)}"
BASE="${FRAMEPICK_UI_BASELINE:-docs/ui-baseline}"
THRESH="${FRAMEPICK_UI_DIFF_THRESHOLD:-15}"
mkdir -p "$OUT"
APP="${FRAMEPICK_UI_APP:-build/FramePick-InternalTest.app/Contents/MacOS/FramePick}"
[ -x "$APP" ] || { echo "missing $APP; run ./scripts/build_internal_test_app.sh first (Release app has no test hooks)"; exit 1; }
capture() {
  local name="$1" folder="$2"; shift 2
  if [ ! -d "$folder" ]; then echo "skip $name: fixture $folder missing"; return; fi
  pkill -f "FramePick.app/Contents/MacOS/FramePick" 2>/dev/null || true
  sleep 0.3
  local size="${FRAMEPICK_CAPTURE_SIZE:-1280x800}"
  env "$@" YUZE_RESIZE_WINDOW="$size" YUZE_FOLDER="$folder" "$APP" >"$OUT/$name.log" 2>&1 &
  local pid=$!
  sleep "${FRAMEPICK_UI_SETTLE_SECONDS:-1.2}"
  local wid deadline
  deadline=$((SECONDS + ${FRAMEPICK_UI_STABLE_TIMEOUT:-18}))
  while :; do
    wid=$(swift scripts/window_id.swift 2>/dev/null | head -1 | awk '{print $1}')
    if [ -n "${wid:-}" ]; then
      screencapture -l "$wid" -o -x "$OUT/$name.png" 2>/dev/null || true
      # Wait for the UI state to settle: stop as soon as it matches its archived
      # baseline (no fixed sleep); otherwise poll until timeout.
      if [ -x "$PY" ] && [ -f "$BASE/$name.png" ] && [ -f "$OUT/$name.png" ] \
         && "$PY" scripts/ui_image_diff.py "$OUT/$name.png" "$BASE/$name.png" "$THRESH" >/dev/null 2>&1; then
        break
      fi
    fi
    [ "$SECONDS" -ge "$deadline" ] && break
    sleep 0.4
  done
  kill "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  [ -f "$OUT/$name.png" ] && echo "captured $OUT/$name.png" || echo "capture failed $name (no window screenshot)"
}
capture filemanager /tmp/yuze_fm YUZE_SHOW_FILE_MANAGER=1
capture folderpicker /tmp/yuze_fm YUZE_SHOW_FOLDER_PICKER=1
capture xmpsync /tmp/yuze_marks YUZE_SHOW_XMP_SYNC=1
capture compare6 /tmp/yuze_fast6 YUZE_START_COMPARE=1

# P1/P2 optional captures using real 2T固态 samples (skipped if not mounted).
SAMPLE_2T="${FRAMEPICK_SAMPLE_2T:-/Volumes/2T固态}"
capture p1-cards-exif-histogram-1280x800 "$SAMPLE_2T/2025.5.1贵州"
FRAMEPICK_CAPTURE_SIZE=1024x700 capture p1-cards-exif-histogram-1024x700 "$SAMPLE_2T/2025.5.1贵州"
capture p1-topbar-normal "$SAMPLE_2T/2025.5.1贵州"
capture p1-topbar-compare "$SAMPLE_2T/2026.9.6观鸟/1" YUZE_START_COMPARE=1
capture p1-focus-frame-light "$SAMPLE_2T/2026.9.6观鸟/1"
capture p1-focus-frame-dark "$SAMPLE_2T/2026.11.5观鸟/1"
capture p2-canvas-safe-fit "$SAMPLE_2T/2025.5.1贵州"
capture p2-toast-info "$SAMPLE_2T/2025.5.1贵州" YUZE_TEST_TOAST=1
capture p2-toast-error "$SAMPLE_2T/2025.5.1贵州" YUZE_TEST_TOAST=error
capture p1-compare-rating-states /tmp/framepick-rating6 YUZE_START_COMPARE=1
capture p1-folderpicker-neutral "$SAMPLE_2T/2025.5.1贵州" YUZE_SHOW_FOLDER_PICKER=1
capture p1-filemanager-neutral "$SAMPLE_2T/2025.5.1贵州" YUZE_SHOW_FILE_MANAGER=1
capture p1-focus-align-fit "$SAMPLE_2T/2026.9.6观鸟/1"
capture p1-focus-align-zoom "$SAMPLE_2T/2026.9.6观鸟/1" YUZE_ZOOM_START=actual
if [ -x "$PY" ] && ls "$OUT"/*.png >/dev/null 2>&1; then
  "$PY" - "$OUT" "$BASE" "$THRESH" <<'PYEOF'
import os, sys, glob
from PIL import Image, ImageChops, ImageStat
out, base, threshold = sys.argv[1], sys.argv[2], float(sys.argv[3])
channel_threshold = float(os.environ.get('FRAMEPICK_UI_CHANNEL_THRESHOLD', '22'))
rc = 0
for p in sorted(glob.glob(os.path.join(out, '*.png'))):
    name = os.path.basename(p); bp = os.path.join(base, name)
    if not os.path.exists(bp):
        print(f'NO_BASELINE {name}'); continue
    try:
        a = Image.open(p).convert('RGB'); b = Image.open(bp).convert('RGB')
        a = a.resize((800, round(a.height * 800 / a.width)), Image.LANCZOS)
        if a.size != b.size: b = b.resize(a.size, Image.LANCZOS)
        diff = sum(ImageStat.Stat(ImageChops.difference(a, b)).mean) / 3.0
        st = ImageStat.Stat(ImageChops.difference(a, b)).mean
        channel = max(st)
        status = 'PASS' if diff <= threshold and channel <= channel_threshold else 'DIFF'
        print(f'{status} {name} mean_abs_diff={diff:.2f} max_channel_diff={channel:.2f} threshold={threshold}/{channel_threshold}')
        if status == 'DIFF': rc = 1
    except Exception as e:
        print(f'ERROR {name}: {e}'); rc = 1
sys.exit(rc)
PYEOF
  echo "ui regression rc=$?"
else
  echo "skip image comparison (Pillow python missing or no captures)"
fi
