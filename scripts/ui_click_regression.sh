#!/bin/bash
# Functional action-level UI regression. Permanent approach (known limitation, not a
# TODO): physical mouse clicks via System Events are blocked in this environment
# ("osascript is not allowed assistive access" -1728), so
# this script executes the exact AppState/FileManager actions bound to the UI buttons
# through selftest hooks, records logs, and captures the in-app folder picker opened by
# the ⌘O path (YUZE_AUTOTEST_PICKER_REQUEST → ContentView sheet). It is NOT an XCUITest.
# Manual steps for real drag/click: scripts/ui_click_manual_checklist.md (docs §13/§14).
set -uo pipefail
cd "$(dirname "$0")/.."
OUT="${FRAMEPICK_UI_CLICK_OUT:-/tmp/framepick-ui-click}"
mkdir -p "$OUT"
APP="build/FramePick.app/Contents/MacOS/FramePick"
[ -x "$APP" ] || { echo "missing $APP; run build_app.sh"; exit 1; }
SRC=/tmp/yuze_fast6/DSC00080.ARW
if [ ! -f "$SRC" ]; then echo "skip ui_click_regression: /tmp/yuze_fast6 fixture missing"; exit 0; fi
run_hook() {
  local name="$1" envvar="$2"; shift 2
  local d="$OUT/fixture-$name"; rm -rf "$d"; mkdir -p "$d"; cp "$SRC" "$d/A.ARW"; cp "$SRC" "$d/B.ARW"
  pkill -f "FramePick.app/Contents/MacOS/FramePick" 2>/dev/null || true; sleep 0.25
  env "$envvar=1" YUZE_RAW=0 YUZE_FOLDER="$d" YUZE_AUTOTEST=0 "$@" "$APP" >"$OUT/$name.log" 2>&1
  echo "== $name =="; grep -E "SELFTEST (marks|undo|cancel|xmpConflict|filemanager|transfer)" "$OUT/$name.log" | head -3
}
run_hook marks YUZE_AUTOTEST_MARKS
run_hook undo YUZE_AUTOTEST_UNDO
run_hook cancel YUZE_AUTOTEST_CANCEL_TRANSFER
run_hook xmpConflict YUZE_AUTOTEST_XMP_CONFLICT
run_hook filemanager YUZE_AUTOTEST_FILEMANAGER
# ⌘O path: requestSourceFolderPicker() → ContentView presents FolderPickerView(opening:true)
d="$OUT/fixture-picker"; rm -rf "$d"; mkdir -p "$d"; cp "$SRC" "$d/A.ARW"
pkill -f "FramePick.app/Contents/MacOS/FramePick" 2>/dev/null || true; sleep 0.25
YUZE_AUTOTEST_PICKER_REQUEST=1 YUZE_RESIZE_WINDOW=1280x800 YUZE_FOLDER="$d" "$APP" >"$OUT/picker.log" 2>&1 &
ppid=$!; sleep 2.5
wid=$(swift scripts/window_id.swift 2>/dev/null | head -1 | awk '{print $1}')
if [ -n "${wid:-}" ]; then screencapture -l "$wid" -o -x "$OUT/picker-open.png" 2>/dev/null || true; fi
kill "$ppid" 2>/dev/null || true; wait "$ppid" 2>/dev/null || true
echo "== picker request (⌘O action path) =="; grep "SELFTEST pickerRequest" "$OUT/picker.log" | head -2
[ -f "$OUT/picker-open.png" ] && echo "captured $OUT/picker-open.png (in-app FolderPickerView opening mode)"
echo "logs: $OUT"
