#!/bin/bash
# Optional screenshot regression for key UI states. Requires a GUI login session,
# optional fixtures under /tmp (missing fixtures are skipped, never failed silently).
# Baseline images live in docs/ui-baseline (800px wide); threshold defaults to mean
# absolute RGB diff <= 18 (0-255) to tolerate anti-aliasing / clock / focus rings.
set -uo pipefail
cd "$(dirname "$0")/.."
OUT="${FRAMEPICK_UI_OUT:-/tmp/framepick-ui}"
BASE="${FRAMEPICK_UI_BASELINE:-docs/ui-baseline}"
THRESH="${FRAMEPICK_UI_DIFF_THRESHOLD:-18}"
mkdir -p "$OUT"
APP="build/FramePick.app/Contents/MacOS/FramePick"
[ -x "$APP" ] || { echo "missing $APP; run ./scripts/build_app.sh first"; exit 1; }
capture() {
  local name="$1" folder="$2"; shift 2
  if [ ! -d "$folder" ]; then echo "skip $name: fixture $folder missing"; return; fi
  pkill -f "FramePick.app/Contents/MacOS/FramePick" 2>/dev/null || true
  sleep 0.3
  env "$@" YUZE_RESIZE_WINDOW=1280x800 YUZE_FOLDER="$folder" "$APP" >"$OUT/$name.log" 2>&1 &
  local pid=$!
  sleep 3.3
  local wid
  wid=$(swift scripts/window_id.swift 2>/dev/null | head -1 | awk '{print $1}')
  if [ -n "${wid:-}" ]; then
    screencapture -l "$wid" -o -x "$OUT/$name.png" 2>/dev/null || true
  fi
  kill "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  [ -f "$OUT/$name.png" ] && echo "captured $OUT/$name.png" || echo "capture failed $name (no window screenshot)"
}
capture filemanager /tmp/yuze_fm YUZE_SHOW_FILE_MANAGER=1
capture folderpicker /tmp/yuze_fm YUZE_SHOW_FOLDER_PICKER=1
capture xmpsync /tmp/yuze_marks YUZE_SHOW_XMP_SYNC=1
capture compare6 /tmp/yuze_fast6 YUZE_START_COMPARE=1
PY="${FRAMEPICK_PYTHON:-$(command -v python3 || true)}"
if [ -x "$PY" ] && ls "$OUT"/*.png >/dev/null 2>&1; then
  "$PY" - "$OUT" "$BASE" "$THRESH" <<'PYEOF'
import os, sys, glob
from PIL import Image, ImageChops, ImageStat
out, base, threshold = sys.argv[1], sys.argv[2], float(sys.argv[3])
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
        status = 'PASS' if diff <= threshold else 'DIFF'
        print(f'{status} {name} mean_abs_diff={diff:.2f} threshold={threshold}')
        if status == 'DIFF': rc = 1
    except Exception as e:
        print(f'ERROR {name}: {e}'); rc = 1
sys.exit(rc)
PYEOF
  echo "ui regression rc=$?"
else
  echo "skip image comparison (Pillow python missing or no captures)"
fi
